import Foundation

public struct CloudSyncStatus: Hashable, Sendable {
    public enum Phase: Hashable, Sendable {
        case unavailable(BackupUnavailableReason)
        case idle
        case syncing
        case synced
        case failed(BackupSyncError)
        /// Someone switched Apple IDs. Sync waits for `confirmAccount(_:_:)`, or for the old account to come back.
        case accountChanged(to: CloudAccountID)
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

/// What happens to this iPhone's records when someone confirms a new Apple ID.
public enum CloudAccountChoice: Hashable, Sendable {
    /// Keep them, add the new account's backup, and upload the result to the new account.
    case merge
    /// Replace them with the new account's backup. None of them are uploaded.
    case replaceWithBackup
}

/// What the phone held when it last matched iCloud, the digest of that iCloud version, and the account that held it.
struct CloudSyncBaseline: Hashable, Codable, Sendable {
    /// Nil when the file predates account tracking or could not be read.
    let accountID: CloudAccountID?
    /// Nil until the phone first matches this account's backup, so the next sync merges instead of overwriting.
    let remoteDigest: CloudBackupDigest?
    let archive: PublicArchive

    static func unsynced(with account: CloudAccountID?) -> CloudSyncBaseline {
        CloudSyncBaseline(accountID: account, remoteDigest: nil, archive: PublicArchive())
    }

    /// Without a recorded account, only holding the exact backup the baseline names proves the account is the same.
    func belongs(to account: CloudAccountID, holding remote: CloudBackupDigest?) -> Bool {
        guard let accountID else { return remoteDigest != nil && remoteDigest == remote }
        return accountID == account
    }
}

private struct CloudSyncBaselineOwner: Decodable {
    let accountID: CloudAccountID?
}

/// Compares the archive with the last synced copy rather than by digest: the archive encodes sets, so equal archives
/// can encode to different bytes after a relaunch.
enum CloudSyncStep: Hashable, Sendable {
    case inSync
    case upload
    case adoptRemote
    case mergeWithRemote
    /// Another account is signed in. Any other step would mix two people's records.
    case awaitConfirmation
    /// Someone confirmed that the new account's backup takes over.
    case replaceLocal

    init(local: PublicArchive, baseline: CloudSyncBaseline?, remote: CloudBackupDigest?, account: CloudAccountID) {
        if let baseline, !baseline.belongs(to: account, holding: remote) {
            self = .awaitConfirmation
            return
        }
        let localChanged = local != (baseline?.archive ?? PublicArchive())
        guard let remote else {
            self = localChanged || baseline?.remoteDigest != nil ? .upload : .inSync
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
/// the app returns to the foreground; store commits sync after `debounce`. After an Apple ID switch it stops at
/// `.accountChanged(to:)` until `confirmAccount(_:_:)`, or resumes by itself once the old account is back.
public actor CloudKitAutoSyncCoordinator {
    private typealias Answer = (account: CloudAccountID, choice: CloudAccountChoice)

    public static let baselineFileName = "cloudkit-sync.json"
    static let conflictAttempts = 3

    private let store: StationPublicStore
    private let cloud: CloudKitBackupAdapter
    private let baselineURL: URL
    private var canUseBaseline: Bool
    private let debounce: Duration
    private let retryBaseDelay: Duration
    private let retryMaxDelay: Duration
    private let maxRetryAttempts: Int
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    public private(set) var status: CloudSyncStatus
    private var nextRunID: UInt64 = 0
    private var running: (id: UInt64, task: Task<Result<CloudSyncOutcome, BackupSyncError>, Never>)?
    private var pending: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var consecutiveTransientFailures = 0
    private var ignoredArchiveChange: PublicArchive?
    private var observers: [Task<Void, Never>] = []

    public init(store: StationPublicStore, cloud: CloudKitBackupAdapter, debounce: Duration = .seconds(3),
                retryBaseDelay: Duration = .seconds(5), retryMaxDelay: Duration = .seconds(300),
                maxRetryAttempts: Int = 5,
                now: @escaping @Sendable () -> Date = { Date() },
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.store = store
        self.cloud = cloud
        baselineURL = store.folder.appending(path: Self.baselineFileName)
        // A missing or quarantined archive is not a local deletion to upload over the last good backup.
        canUseBaseline = store.opening == .loaded
        self.debounce = debounce
        self.retryBaseDelay = retryBaseDelay
        self.retryMaxDelay = retryMaxDelay
        self.maxRetryAttempts = max(0, maxRetryAttempts)
        self.now = now
        self.sleep = sleep
        status = switch cloud.availability {
        case .available: CloudSyncStatus(phase: .idle, lastSyncedAt: nil)
        case .unavailable(let reason): CloudSyncStatus(phase: .unavailable(reason), lastSyncedAt: nil)
        }
    }

    deinit {
        observers.forEach { $0.cancel() }
        pending?.cancel()
        retryTask?.cancel()
    }

    /// Syncs now, after every later store commit, and whenever the iCloud account changes. Does nothing without the
    /// iCloud entitlement.
    public func start() {
        guard observers.isEmpty, let records = try? cloud.records() else { return }
        let accountChanges = records.accountChanges()
        observers = [
            Task { [weak self, store] in
                for await _ in await store.changes() {
                    let current = await store.archive
                    await self?.observeStoreChange(current)
                }
            },
            Task { [weak self] in
                for await _ in accountChanges {
                    _ = try? await self?.sync()
                }
            },
        ]
        pending = Task { _ = try? await self.sync() }
    }

    public func stop() {
        observers.forEach { $0.cancel() }
        observers = []
        pending?.cancel()
        pending = nil
        retryTask?.cancel()
        retryTask = nil
        consecutiveTransientFailures = 0
    }

    private func observeStoreChange(_ current: PublicArchive) {
        if ignoredArchiveChange == current {
            ignoredArchiveChange = nil
            return
        }
        ignoredArchiveChange = nil
        localArchiveChanged()
    }

    /// Schedules one sync for a burst of edits.
    public func localArchiveChanged() {
        retryTask?.cancel()
        retryTask = nil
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
        while true {
            if let task = pending {
                await task.value
                if pending == task { pending = nil }
                continue
            }
            if let task = retryTask {
                await task.value
                if retryTask == task { retryTask = nil }
                continue
            }
            break
        }
    }

    static func retryDelay(forAttempt attempt: Int, base: Duration, maxDelay: Duration) -> Duration {
        guard attempt > 0, base > .zero, maxDelay > .zero else { return .zero }
        var delay = base
        if delay >= maxDelay { return maxDelay }
        for _ in 1..<attempt {
            if delay >= maxDelay / 2 { return maxDelay }
            delay += delay
        }
        return min(delay, maxDelay)
    }

    /// Runs after any sync already in flight. Cancelling the caller does not abandon a half-finished upload.
    @discardableResult
    public func sync() async throws(BackupSyncError) -> CloudSyncOutcome {
        try await enqueue(nil)
    }

    /// Answers `.accountChanged(to:)` and syncs. The answer covers only `account`: if another one has signed in since,
    /// or `.replaceWithBackup` finds no backup there, nothing changes and sync keeps waiting.
    @discardableResult
    public func confirmAccount(_ account: CloudAccountID,
                               _ choice: CloudAccountChoice) async throws(BackupSyncError) -> CloudSyncOutcome {
        try await enqueue((account, choice))
    }

    var hasInFlightSync: Bool { running != nil }

    private func enqueue(_ answer: Answer?) async throws(BackupSyncError) -> CloudSyncOutcome {
        let previous = running?.task
        nextRunID &+= 1
        let runID = nextRunID
        let task = Task {
            _ = await previous?.value
            let result = await self.runCycle(answer)
            self.finishRun(runID)
            return result
        }
        running = (runID, task)
        return try await task.value.get()
    }

    private func finishRun(_ id: UInt64) {
        if running?.id == id { running = nil }
    }

    private func runCycle(_ answer: Answer?) async -> Result<CloudSyncOutcome, BackupSyncError> {
        status.phase = .syncing
        do throws(BackupSyncError) {
            let outcome = try await cycle(answer)
            consecutiveTransientFailures = 0
            retryTask?.cancel()
            retryTask = nil
            status = CloudSyncStatus(phase: .synced, lastSyncedAt: now())
            return .success(outcome)
        } catch {
            status.phase = switch error {
            case .unavailable(let reason): .unavailable(reason)
            case .accountChanged(let account): .accountChanged(to: account)
            default: .failed(error)
            }
            scheduleRetryIfNeeded(after: error)
            return .failure(error)
        }
    }

    private func scheduleRetryIfNeeded(after error: BackupSyncError) {
        guard !observers.isEmpty, error.isTransientCloudFailure else {
            consecutiveTransientFailures = 0
            retryTask?.cancel()
            retryTask = nil
            return
        }
        consecutiveTransientFailures += 1
        guard consecutiveTransientFailures <= maxRetryAttempts else {
            retryTask?.cancel()
            retryTask = nil
            return
        }
        let delay = Self.retryDelay(forAttempt: consecutiveTransientFailures,
                                    base: retryBaseDelay, maxDelay: retryMaxDelay)
        retryTask?.cancel()
        retryTask = Task { [sleep] in
            do {
                try await sleep(delay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            _ = try? await self.sync()
        }
    }

    private func cycle(_ answer: Answer?) async throws(BackupSyncError) -> CloudSyncOutcome {
        let records = try cloud.records()
        for _ in 1..<Self.conflictAttempts {
            do throws(BackupSyncError) {
                return try await attempt(with: records, answer)
            } catch .cloud(.serverConflict) {
                continue
            }
        }
        return try await attempt(with: records, answer)
    }

    private func attempt(with records: any CloudKitPrivateRecordStore,
                         _ answer: Answer?) async throws(BackupSyncError) -> CloudSyncOutcome {
        let local = await store.archive
        // Read first: an orphaned baseline must be set aside even when iCloud can't be reached.
        let baseline = try readBaseline()
        let account = try await records.accountID()
        // Bind the first sync before a conflict retry can replay local records under a different Apple ID.
        if baseline == nil, local != PublicArchive() {
            try writeBaseline(.unsynced(with: account))
        }
        let remote = try await records.header()
        try await requireSameAccount(account, in: records)
        let digest = remote?.value.digest
        var step = CloudSyncStep(local: local, baseline: baseline, remote: digest, account: account)
        if step == .awaitConfirmation, let answer, answer.account == account {
            switch answer.choice {
            case .merge:
                let confirmed = CloudSyncBaseline.unsynced(with: account)
                try writeBaseline(confirmed)
                step = CloudSyncStep(local: local, baseline: confirmed, remote: digest, account: account)
            case .replaceWithBackup:
                if remote != nil { step = .replaceLocal }
            }
        }
        switch step {
        case .awaitConfirmation:
            throw .accountChanged(to: account)
        case .inSync:
            if let baseline, baseline.accountID == nil {
                try writeBaseline(CloudSyncBaseline(accountID: account, remoteDigest: digest, archive: local))
            }
            return .unchanged
        case .upload:
            try await upload(local, replacing: remote?.version, to: records, as: account)
            return .uploaded
        case .adoptRemote, .mergeWithRemote, .replaceLocal:
            guard let fetched = try await records.record() else { throw .cloud(.serverConflict) }
            try await requireSameAccount(account, in: records)
            let incoming = try fetched.value.backup().archive
            if step == .replaceLocal {
                // If the app quits between these writes, neither account may claim the records without asking.
                try writeBaseline(.unsynced(with: nil))
            }
            let updatedArchive: PublicArchive
            do throws(StationPublicStoreError) {
                updatedArchive = try await store.update { [step] archive -> PublicArchive in
                    let replaces = step == .replaceLocal || (step == .adoptRemote && archive == local)
                    archive = replaces ? incoming : archive.merging(incoming)
                    return archive
                }
            } catch {
                throw .localStore(error)
            }
            ignoredArchiveChange = updatedArchive
            try writeBaseline(CloudSyncBaseline(accountID: account, remoteDigest: fetched.value.header.digest,
                                                archive: incoming))
            let applied = await store.archive
            guard applied != incoming else { return .downloaded }
            try await upload(applied, replacing: fetched.version, to: records, as: account)
            return .merged
        }
    }

    /// CloudKit answers for whoever is signed in at that moment. If that changed mid-attempt, start over.
    private func requireSameAccount(_ account: CloudAccountID,
                                    in records: any CloudKitPrivateRecordStore) async throws(BackupSyncError) {
        guard try await records.accountID() == account else { throw .cloud(.serverConflict) }
    }

    private func upload(_ archive: PublicArchive, replacing version: CloudRecordVersion?,
                        to records: any CloudKitPrivateRecordStore,
                        as account: CloudAccountID) async throws(BackupSyncError) {
        let file: PublicBackupFile
        do {
            file = try PublicBackupCodec.export(archive, exportedAt: now(), timeZone: .gmt)
        } catch {
            throw .unencodable
        }
        let record = try CloudBackupRecord(file: file)
        try await requireSameAccount(account, in: records)
        let saved = try await records.save(record, replacing: version)
        try await requireSameAccount(account, in: records)
        try writeBaseline(CloudSyncBaseline(accountID: account, remoteDigest: saved.value.digest, archive: archive))
    }

    /// A baseline with unreadable records still identifies its owner. Missing ownership requires confirmation.
    private func readBaseline() throws(BackupSyncError) -> CloudSyncBaseline? {
        guard let data = try BackupSyncError.fileStep({ () throws(StoreFileError) in try StoreFiles.read(baselineURL) })
        else {
            // Recovery may have moved the last baseline aside just before the app exited.
            let files = try BackupSyncError.fileStep { () throws(StoreFileError) in
                try StoreFiles.contents(of: store.folder)
            }
            let interrupted = files.contains { file in
                let name = file.lastPathComponent
                return name.hasSuffix(".json")
                    && (name.hasPrefix("cloudkit-sync.corrupt-") || name.hasPrefix("cloudkit-sync.orphaned-"))
            }
            return interrupted ? .unsynced(with: nil) : nil
        }
        guard let baseline = try? StoreFiles.decoder().decode(CloudSyncBaseline.self, from: data) else {
            let owner = try? StoreFiles.decoder().decode(CloudSyncBaselineOwner.self, from: data)
            let safeNow = Date(timeIntervalSince1970: Double(Self.safeTimestamp(for: now())))
            _ = try? StoreFiles.quarantineCorruptFile(baselineURL, at: safeNow)
            let unsynced = CloudSyncBaseline.unsynced(with: owner?.accountID)
            try writeBaseline(unsynced)
            return unsynced
        }
        if canUseBaseline || baseline.archive == PublicArchive() { return baseline }

        // Keep the old copy, but don't let a relaunch after offline edits mistake it for this archive's baseline.
        let stamp = Self.safeTimestamp(for: now())
        let aside = store.folder.appending(path: "cloudkit-sync.orphaned-\(stamp)-\(UUID().uuidString).json")
        try BackupSyncError.fileStep { () throws(StoreFileError) in
            try StoreFiles.write(data, to: aside, excludeFromBackup: true)
        }
        StoreFiles.pruneFiles(in: store.folder, matchingPrefix: "cloudkit-sync.orphaned-", suffix: ".json",
                              keep: StoreFiles.maxQuarantineBackups)
        let unsynced = CloudSyncBaseline.unsynced(with: baseline.accountID)
        try writeBaseline(unsynced)
        return unsynced
    }

    private func writeBaseline(_ baseline: CloudSyncBaseline) throws(BackupSyncError) {
        guard let data = try? StoreFiles.encoder().encode(baseline) else { throw .unencodable }
        try BackupSyncError.fileStep { () throws(StoreFileError) in
            try StoreFiles.write(data, to: baselineURL, excludeFromBackup: true)
        }
        canUseBaseline = true
    }

    static func safeTimestamp(for date: Date) -> Int {
        let seconds = date.timeIntervalSince1970
        guard !seconds.isNaN else { return 0 }
        let lower = Double(Int.min)
        let upper = Double(Int.max).nextDown
        if seconds <= lower { return Int.min }
        if seconds >= upper { return Int(upper) }
        return Int(seconds)
    }
}

private extension BackupSyncError {
    var isTransientCloudFailure: Bool {
        switch self {
        case .cloud(.networkUnavailable), .cloud(.serviceUnavailable): true
        default: false
        }
    }
}
