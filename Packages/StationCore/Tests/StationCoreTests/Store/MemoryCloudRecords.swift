import Foundation
import Synchronization
@testable import StationCore

extension CloudAccountID {
    static let first = CloudAccountID(rawValue: "_first-person")
    static let second = CloudAccountID(rawValue: "_second-person")
    static let third = CloudAccountID(rawValue: "_third-person")
}

/// The private database as one record slot per iCloud account. Every call answers for the account signed in at that
/// moment, and saves enforce the change tag like `.ifServerRecordUnchanged`.
actor MemoryCloudRecords: CloudKitPrivateRecordStore {
    enum Call: Hashable { case accountID, header, record, save }

    private(set) var account: CloudAccountID? = .first
    private var slots: [CloudAccountID: CloudVersioned<CloudBackupRecord>] = [:]
    private(set) var saves = 0
    private(set) var downloads = 0
    private(set) var headerReads = 0
    private var revision = 0
    private var failures: [BackupSyncError] = []
    private var hooks: [Call: @Sendable () async -> Void] = [:]
    private let watchers = Mutex<[AsyncStream<Void>.Continuation]>([])

    /// What the signed-in account holds.
    var stored: CloudVersioned<CloudBackupRecord>? { account.flatMap { slots[$0] } }

    func stored(for account: CloudAccountID) -> CloudVersioned<CloudBackupRecord>? { slots[account] }

    /// Nil signs out. Posts the change like `CKAccountChanged`.
    func signIn(as account: CloudAccountID?) {
        self.account = account
        watchers.withLock { $0.forEach { $0.yield() } }
    }

    func failNext(_ error: BackupSyncError) {
        failures.append(error)
    }

    func beforeNext(_ call: Call, _ work: @escaping @Sendable () async -> Void) {
        hooks[call] = work
    }

    func replacePayload(with payload: Data) {
        guard let account, let stored else { return }
        let record = CloudBackupRecord(header: stored.value.header, payload: payload)
        slots[account] = CloudVersioned(value: record, version: stored.version)
    }

    nonisolated func accountChanges() -> AsyncStream<Void> {
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self)
        watchers.withLock { $0.append(continuation) }
        return changes
    }

    func accountID() async throws(BackupSyncError) -> CloudAccountID {
        try await begin(.accountID)
    }

    func header() async throws(BackupSyncError) -> CloudVersioned<CloudBackupHeader>? {
        let account = try await begin(.header)
        headerReads += 1
        return slots[account].map { CloudVersioned(value: $0.value.header, version: $0.version) }
    }

    func record() async throws(BackupSyncError) -> CloudVersioned<CloudBackupRecord>? {
        let account = try await begin(.record)
        downloads += 1
        return slots[account]
    }

    func save(_ record: CloudBackupRecord,
              replacing version: CloudRecordVersion?) async throws(BackupSyncError) -> CloudVersioned<CloudBackupHeader> {
        let account = try await begin(.save)
        guard version == slots[account]?.version else { throw .cloud(.serverConflict) }
        revision += 1
        let saved = CloudVersioned(value: record, version: CloudRecordVersion(token: Data("v\(revision)".utf8)))
        slots[account] = saved
        saves += 1
        return CloudVersioned(value: record.header, version: saved.version)
    }

    private func begin(_ call: Call) async throws(BackupSyncError) -> CloudAccountID {
        await hooks.removeValue(forKey: call)?()
        guard failures.isEmpty else { throw failures.removeFirst() }
        guard let account else { throw .cloud(.notAuthenticated) }
        return account
    }
}

func eventually(_ condition: @Sendable () async -> Bool) async -> Bool {
    for _ in 0..<500 {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return false
}
