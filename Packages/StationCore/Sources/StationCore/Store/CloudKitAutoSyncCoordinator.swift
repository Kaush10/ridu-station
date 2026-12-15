import Foundation

public struct CloudSyncStatus: Hashable, Sendable {
    public enum Phase: Hashable, Sendable {
        case unavailable(BackupUnavailableReason)
        case idle
        case syncing
        case synced
        case failed(BackupSyncError)
    }

    public var phase: Phase
    public var lastSyncedAt: Date?

    public init(phase: Phase, lastSyncedAt: Date?) {
        self.phase = phase
        self.lastSyncedAt = lastSyncedAt
    }
}

public enum CloudSyncOutcome: Hashable, Sendable {
    case unchanged
    case uploaded
    case downloaded
    /// Phone edits and a newer iCloud backup were merged, saved here, and uploaded.
    case merged
}

/// What the phone held when it last matched iCloud, and the digest of that iCloud version.
struct CloudSyncBaseline: Hashable, Codable, Sendable {
    let remoteDigest: CloudBackupDigest
    let archive: PublicArchive
}

/// Compares the archive with the last synced copy rather than by digest: the archive encodes sets, so equal archives
/// can encode to different bytes after a relaunch.
enum CloudSyncStep: Hashable, Sendable {
    case inSync
    case upload
    case adoptRemote
    case mergeWithRemote

    init(local: PublicArchive, baseline: CloudSyncBaseline?, remote: CloudBackupDigest?) {
        let localChanged = local != (baseline?.archive ?? PublicArchive())
        guard let remote else {
            self = localChanged || baseline != nil ? .upload : .inSync
            return
        }
        switch (localChanged, remote != baseline?.remoteDigest) {
        case (false, false): self = .inSync
        case (true, false): self = .upload
        case (false, true): self = .adoptRemote
        case (true, true): self = .mergeWithRemote
        }
    }
}

/// Keeps the store's archive and the iCloud private-database backup in step. Call `start()` at launch and `sync()` when
/// the app returns to the foreground; store commits sync after `debounce`.
public actor CloudKitAutoSyncCoordinator {
    public static let baselineFileName = "cloudkit-sync.json"
    static let conflictAttempts = 3

    private let store: StationPublicStore
    private let cloud: CloudKitBackupAdapter
    private let baselineURL: URL
    private var canUseBaseline: Bool
    private let debounce: Duration
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    public private(set) var status: CloudSyncStatus
    private var running: Task<Result<CloudSyncOutcome, BackupSyncError>, Never>?
    private var pending: Task<Void, Never>?
    private var observer: Task<Void, Never>?

    public init(store: StationPublicStore, cloud: CloudKitBackupAdapter, debounce: Duration = .seconds(3),
                now: @escaping @Sendable () -> Date = { Date() },
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.store = store
        self.cloud = cloud
        baselineURL = store.folder.appending(path: Self.baselineFileName)
        // A missing or quarantined archive is not a local deletion to upload over the last good backup.
        canUseBaseline = store.opening == .loaded
        self.debounce = debounce
        self.now = now
        self.sleep = sleep
        status = switch cloud.availability {
        case .available: CloudSyncStatus(phase: .idle, lastSyncedAt: nil)
        case .unavailable(let reason): CloudSyncStatus(phase: .unavailable(reason), lastSyncedAt: nil)
        }
    }

    deinit {
        observer?.cancel()
        pending?.cancel()
    }

    /// Syncs now and after every later store commit. Does nothing without the iCloud entitlement.
    public func start() {
        guard observer == nil, cloud.availability == .available else { return }
        observer = Task { [weak self, store] in
            for await _ in await store.changes() {
                await self?.localArchiveChanged()
            }
        }
        pending = Task { _ = try? await self.sync() }
    }

    public func stop() {
        observer?.cancel()
        observer = nil
        pending?.cancel()
        pending = nil
    }

    /// Schedules one sync for a burst of edits.
    public func localArchiveChanged() {
        pending?.cancel()
        pending = Task { [debounce, sleep] in
            do {
                try await sleep(debounce)
            } catch {
                return
            }
            _ = try? await self.sync()
        }
    }

    func settle() async {
        while let task = pending {
            await task.value
            if pending == task { pending = nil }
        }
    }

    /// Runs after any sync already in flight. Cancelling the caller does not abandon a half-finished upload.
    @discardableResult
    public func sync() async throws(BackupSyncError) -> CloudSyncOutcome {
        let previous = running
        let task = Task {
            _ = await previous?.value
            return await self.runCycle()
        }
        running = task
        return try await task.value.get()
    }

    private func runCycle() async -> Result<CloudSyncOutcome, BackupSyncError> {
        status.phase = .syncing
        do throws(BackupSyncError) {
            let outcome = try await cycle()
            status = CloudSyncStatus(phase: .synced, lastSyncedAt: now())
            return .success(outcome)
        } catch {
            if case .unavailable(let reason) = error {
                status.phase = .unavailable(reason)
            } else {
                status.phase = .failed(error)
            }
            return .failure(error)
        }
    }

    private func cycle() async throws(BackupSyncError) -> CloudSyncOutcome {
        let records = try cloud.records()
        for _ in 1..<Self.conflictAttempts {
            do throws(BackupSyncError) {
                return try await attempt(with: records)
            } catch .cloud(.serverConflict) {
                continue
            }
        }
        return try await attempt(with: records)
    }

    private func attempt(with records: any CloudKitPrivateRecordStore) async throws(BackupSyncError) -> CloudSyncOutcome {
        let local = await store.archive
        let baseline = try readBaseline()
        let remote = try await records.header()
        let step = CloudSyncStep(local: local, baseline: baseline, remote: remote?.value.digest)
        switch step {
        case .inSync:
            return .unchanged
        case .upload:
            try await upload(local, replacing: remote?.version, to: records)
            return .uploaded
        case .adoptRemote, .mergeWithRemote:
            guard let fetched = try await records.record() else { throw .cloud(.serverConflict) }
            let incoming = try fetched.value.backup().archive
            let adopt = step == .adoptRemote
            do throws(StationPublicStoreError) {
                try await store.update { archive in
                    archive = adopt && archive == local ? incoming : archive.merging(incoming)
                }
            } catch {
                throw .localStore(error)
            }
            try writeBaseline(CloudSyncBaseline(remoteDigest: fetched.value.header.digest, archive: incoming))
            let applied = await store.archive
            guard applied != incoming else { return .downloaded }
            try await upload(applied, replacing: fetched.version, to: records)
            return .merged
        }
    }

    private func upload(_ archive: PublicArchive, replacing version: CloudRecordVersion?,
                        to records: any CloudKitPrivateRecordStore) async throws(BackupSyncError) {
        let file: PublicBackupFile
        do {
            file = try PublicBackupCodec.export(archive, exportedAt: now(), timeZone: .gmt)
        } catch {
            throw .unencodable
        }
        let saved = try await records.save(CloudBackupRecord(file: file), replacing: version)
        try writeBaseline(CloudSyncBaseline(remoteDigest: saved.value.digest, archive: archive))
    }

    /// A missing or unreadable baseline counts as never synced, which merges instead of overwriting.
    private func readBaseline() throws(BackupSyncError) -> CloudSyncBaseline? {
        guard let data = try BackupSyncError.fileStep({ () throws(StoreFileError) in try StoreFiles.read(baselineURL) }),
              let baseline = try? StoreFiles.decoder().decode(CloudSyncBaseline.self, from: data) else { return nil }
        if canUseBaseline || baseline.archive == PublicArchive() { return baseline }

        // Keep the old copy, but don't let a relaunch after offline edits mistake it for this archive's baseline.
        let aside = store.folder.appending(path: "cloudkit-sync.orphaned-\(UUID().uuidString).json")
        try BackupSyncError.fileStep { () throws(StoreFileError) in try StoreFiles.move(baselineURL, to: aside) }
        return nil
    }

    private func writeBaseline(_ baseline: CloudSyncBaseline) throws(BackupSyncError) {
        guard let data = try? StoreFiles.encoder().encode(baseline) else { throw .unencodable }
        try BackupSyncError.fileStep { () throws(StoreFileError) in try StoreFiles.write(data, to: baselineURL) }
        canUseBaseline = true
    }
}
