import Foundation
@testable import StationCore

/// The private database as one record slot. Saves enforce the change tag like `.ifServerRecordUnchanged`.
actor MemoryCloudRecords: CloudKitPrivateRecordStore {
    private(set) var stored: CloudVersioned<CloudBackupRecord>?
    private(set) var saves = 0
    private(set) var downloads = 0
    private(set) var headerReads = 0
    private var revision = 0
    private var failures: [BackupSyncError] = []
    private var beforeNextSave: (@Sendable () async -> Void)?

    func failNext(_ error: BackupSyncError) {
        failures.append(error)
    }

    func beforeNextSave(_ work: @escaping @Sendable () async -> Void) {
        beforeNextSave = work
    }

    func replacePayload(with payload: Data) {
        guard let stored else { return }
        let record = CloudBackupRecord(header: stored.value.header, payload: payload)
        self.stored = CloudVersioned(value: record, version: stored.version)
    }

    func header() async throws(BackupSyncError) -> CloudVersioned<CloudBackupHeader>? {
        try failIfScripted()
        headerReads += 1
        return stored.map { CloudVersioned(value: $0.value.header, version: $0.version) }
    }

    func record() async throws(BackupSyncError) -> CloudVersioned<CloudBackupRecord>? {
        try failIfScripted()
        downloads += 1
        return stored
    }

    func save(_ record: CloudBackupRecord,
              replacing version: CloudRecordVersion?) async throws(BackupSyncError) -> CloudVersioned<CloudBackupHeader> {
        if let work = beforeNextSave {
            beforeNextSave = nil
            await work()
        }
        try failIfScripted()
        guard version == stored?.version else { throw .cloud(.serverConflict) }
        revision += 1
        let saved = CloudVersioned(value: record, version: CloudRecordVersion(token: Data("v\(revision)".utf8)))
        stored = saved
        saves += 1
        return CloudVersioned(value: record.header, version: saved.version)
    }

    private func failIfScripted() throws(BackupSyncError) {
        guard !failures.isEmpty else { return }
        throw failures.removeFirst()
    }
}
