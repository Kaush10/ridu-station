#if canImport(CloudKit)
import CloudKit
import Foundation

/// The backup record in the default zone of the user's private database. Only the user's iCloud account can read it.
struct CloudKitPrivateDatabase: CloudKitPrivateRecordStore {
    let containerIdentifier: String

    static let recordType = "StationBackup"
    static let recordID = CKRecord.ID(recordName: "station-public-archive")
    /// CloudKit caps a record's own fields at 1 MB; larger payloads go in a `CKAsset`.
    static let inlinePayloadLimit = 512 * 1024

    private enum Field {
        static let fileName = "fileName"
        static let exportedAt = "exportedAt"
        static let digest = "digest"
        static let payload = "payload"
        static let payloadAsset = "payloadAsset"
        static let header = [fileName, exportedAt, digest]
    }

    private var container: CKContainer { CKContainer(identifier: containerIdentifier) }
    private var database: CKDatabase { container.privateCloudDatabase }

    func accountID() async throws(BackupSyncError) -> CloudAccountID {
        do {
            if let failure = BackupSyncError(accountStatus: try await container.accountStatus()) { throw failure }
            return CloudAccountID(rawValue: try await container.userRecordID().recordName)
        } catch let error as BackupSyncError {
            throw error
        } catch {
            throw BackupSyncError(cloudKit: error)
        }
    }

    func accountChanges() -> AsyncStream<Void> {
        Self.accountChanges(in: .default, holding: container)
    }

    /// CloudKit posts `CKAccountChanged` only while the app holds a container, so the stream keeps one.
    static func accountChanges(in center: NotificationCenter, holding container: CKContainer?) -> AsyncStream<Void> {
        let (changes, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        nonisolated(unsafe) let observer = center.addObserver(forName: .CKAccountChanged, object: nil, queue: nil) { _ in
            continuation.yield()
        }
        continuation.onTermination = { _ in
            withExtendedLifetime(container) { center.removeObserver(observer) }
        }
        return changes
    }

    func header() async throws(BackupSyncError) -> CloudVersioned<CloudBackupHeader>? {
        guard let record = try await fetch(keys: Field.header) else { return nil }
        return CloudVersioned(value: try Self.header(of: record), version: Self.version(of: record))
    }

    func record() async throws(BackupSyncError) -> CloudVersioned<CloudBackupRecord>? {
        guard let record = try await fetch(keys: nil) else { return nil }
        return CloudVersioned(value: try Self.backupRecord(of: record), version: Self.version(of: record))
    }

    func save(_ backup: CloudBackupRecord,
              replacing version: CloudRecordVersion?) async throws(BackupSyncError) -> CloudVersioned<CloudBackupHeader> {
        let record = try version.map { version throws(BackupSyncError) in try Self.record(at: version) }
            ?? CKRecord(recordType: Self.recordType, recordID: Self.recordID)
        let staged = try Self.write(backup, into: record, staging: FileManager.default.temporaryDirectory)
        defer { staged.map { try? FileManager.default.removeItem(at: $0) } }
        do {
            let (saved, _) = try await database.modifyRecords(saving: [record], deleting: [],
                                                              savePolicy: .ifServerRecordUnchanged, atomically: true)
            guard let result = saved[Self.recordID] else { throw CKError(.internalError) }
            let stored = try result.get()
            return CloudVersioned(value: backup.header, version: Self.version(of: stored))
        } catch {
            throw BackupSyncError(cloudKit: error)
        }
    }

    private func fetch(keys: [CKRecord.FieldKey]?) async throws(BackupSyncError) -> CKRecord? {
        do {
            let results = try await database.records(for: [Self.recordID], desiredKeys: keys)
            return try results[Self.recordID]?.get()
        } catch let error as CKError where Self.isUnknownItem(error) {
            return nil
        } catch {
            throw BackupSyncError(cloudKit: error)
        }
    }

    static func isUnknownItem(_ error: CKError) -> Bool {
        if error.code == .unknownItem { return true }
        guard error.code == .partialFailure,
              let nested = error.partialErrorsByItemID?[Self.recordID] as? CKError else { return false }
        return nested.code == .unknownItem
    }

    /// Writes the backup's fields and returns the staged asset file the caller deletes after saving.
    static func write(_ backup: CloudBackupRecord, into record: CKRecord,
                      staging folder: URL) throws(BackupSyncError) -> URL? {
        record[Field.fileName] = backup.header.fileName
        record[Field.exportedAt] = backup.header.exportedAt
        record[Field.digest] = backup.header.digest.rawValue
        guard backup.payload.count > inlinePayloadLimit else {
            record[Field.payload] = backup.payload
            record[Field.payloadAsset] = nil
            return nil
        }
        let staged = folder.appending(path: "station-backup-\(UUID().uuidString).lzfse")
        try BackupSyncError.fileStep { () throws(StoreFileError) in
            try StoreFiles.write(backup.payload, to: staged, excludeFromBackup: true)
        }
        record[Field.payload] = nil
        record[Field.payloadAsset] = CKAsset(fileURL: staged)
        return staged
    }

    static func header(of record: CKRecord) throws(BackupSyncError) -> CloudBackupHeader {
        guard let fileName = record[Field.fileName] as? String, let exportedAt = record[Field.exportedAt] as? Date,
              let digest = record[Field.digest] as? String else { throw .unreadableBackup(.unreadable) }
        return CloudBackupHeader(fileName: fileName, exportedAt: exportedAt, digest: CloudBackupDigest(rawValue: digest))
    }

    static func backupRecord(of record: CKRecord) throws(BackupSyncError) -> CloudBackupRecord {
        let header = try header(of: record)
        if let payload = record[Field.payload] as? Data {
            return CloudBackupRecord(header: header, payload: payload)
        }
        guard let url = (record[Field.payloadAsset] as? CKAsset)?.fileURL,
              let payload = try? Data(contentsOf: url) else { throw .unreadableBackup(.unreadable) }
        return CloudBackupRecord(header: header, payload: payload)
    }

    static func version(of record: CKRecord) -> CloudRecordVersion {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return CloudRecordVersion(token: coder.encodedData)
    }

    /// A record carrying only the server's system fields, so a save names the change tag it read.
    static func record(at version: CloudRecordVersion) throws(BackupSyncError) -> CKRecord {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: version.token) else {
            throw .cloud(.serverConflict)
        }
        defer { coder.finishDecoding() }
        guard let record = CKRecord(coder: coder), record.recordType == recordType, record.recordID == recordID else {
            throw .cloud(.serverConflict)
        }
        return record
    }
}

extension BackupSyncError {
    /// Nil when the account is ready to sync.
    init?(accountStatus: CKAccountStatus) {
        switch accountStatus {
        case .available: return nil
        case .couldNotDetermine: self = .cloud(.serviceUnavailable)
        case .noAccount, .restricted, .temporarilyUnavailable: self = .cloud(.notAuthenticated)
        @unknown default: self = .cloud(.notAuthenticated)
        }
    }

    init(cloudKit error: any Error) {
        guard let error = error as? CKError else {
            self = (error as NSError).domain == NSURLErrorDomain ? .cloud(.networkUnavailable)
                : .cloud(.rejected(code: (error as NSError).code))
            return
        }
        switch error.code {
        case .notAuthenticated, .accountTemporarilyUnavailable, .managedAccountRestricted:
            self = .cloud(.notAuthenticated)
        case .networkUnavailable, .networkFailure:
            self = .cloud(.networkUnavailable)
        case .serviceUnavailable, .requestRateLimited, .zoneBusy:
            self = .cloud(.serviceUnavailable)
        case .quotaExceeded:
            self = .cloud(.quotaExceeded)
        case .serverRecordChanged:
            self = .cloud(.serverConflict)
        case .missingEntitlement, .badContainer:
            self = .unavailable(.entitlementMissing)
        case .partialFailure:
            guard let partial = error.partialErrorsByItemID,
                  let preferred = partial[CloudKitPrivateDatabase.recordID]
                    ?? partial.values.first(where: { ($0 as? CKError)?.code != .batchRequestFailed })
                    ?? partial.values.first else {
                self = .cloud(.rejected(code: error.errorCode))
                return
            }
            self = BackupSyncError(cloudKit: preferred)
        default:
            self = .cloud(.rejected(code: error.errorCode))
        }
    }
}
#endif
