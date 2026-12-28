import Foundation

public struct CloudKitBackupAdapter: BackupSyncAdapter {
    /// Whether this build is signed for CloudKit. `CKContainer` traps in a build that isn't, and iOS has no public call
    /// to ask. `scripts/generate-project.py` writes the Info.plist key only beside the iCloud entitlement, so the key
    /// answers for it. TestFlight and App Store installs hold no `embedded.mobileprovision` to read instead.
    public enum Capability: Hashable, Sendable {
        case noEntitlement
        case entitledBuild(container: String)

        static let containerInfoKey = "StationCloudKitContainer"

        public static var current: Capability {
            #if targetEnvironment(simulator)
            // A Simulator build can run unsigned, where the key proves nothing.
            .noEntitlement
            #else
            Capability(bundle: .main)
            #endif
        }

        init(bundle: Bundle) {
            guard let container = bundle.object(forInfoDictionaryKey: Self.containerInfoKey) as? String,
                  container.hasPrefix("iCloud.") else {
                self = .noEntitlement
                return
            }
            self = .entitledBuild(container: container)
        }
    }

    private enum Backend: Sendable {
        case unavailable(BackupUnavailableReason)
        case records(any CloudKitPrivateRecordStore)
    }

    private let backend: Backend

    /// Builds without the iCloud entitlement never touch CloudKit, so `CKContainer` cannot trap.
    public init(capability: Capability = .current) {
        switch capability {
        case .noEntitlement:
            backend = .unavailable(.entitlementMissing)
        case .entitledBuild(let container):
            #if canImport(CloudKit)
            backend = .records(CloudKitPrivateDatabase(containerIdentifier: container))
            #else
            backend = .unavailable(.notBuilt)
            #endif
        }
    }

    public init(records: any CloudKitPrivateRecordStore) {
        backend = .records(records)
    }

    public var destination: BackupDestination { .cloudKit }

    public var availability: BackupAvailability {
        switch backend {
        case .unavailable(let reason): .unavailable(reason)
        case .records: .available
        }
    }

    /// A manual backup merges with the archive the private database holds and saves over only the version it read,
    /// so another device's synced edits survive. An unreadable `file` never reaches iCloud.
    public func deliver(_ file: PublicBackupFile) async throws(BackupSyncError) -> BackupDelivery {
        let archive: PublicArchive
        do {
            archive = try PublicBackupCodec.decode(file.data).archive
        } catch {
            throw .unreadableBackup(error)
        }
        let records = try records()
        let account = try await records.accountID()
        for _ in 1..<CloudKitAutoSyncCoordinator.conflictAttempts {
            do throws(BackupSyncError) {
                return try await save(file, merging: archive, into: records, as: account)
            } catch .cloud(.serverConflict) {
                continue
            }
        }
        return try await save(file, merging: archive, into: records, as: account)
    }

    public func lastBackup() async throws(BackupSyncError) -> BackupRecord? {
        try await records().header().map { Self.backupRecord($0.value) }
    }

    /// The newest backup in iCloud, checksum-verified. Apply it with `PublicBackupCodec.applying(_:to:mode:)`.
    public func fetchLatestBackup() async throws(BackupSyncError) -> PublicBackup? {
        let records = try records()
        let account = try await records.accountID()
        let remote = try await records.record()
        try await requireAccount(account, in: records)
        return try remote?.value.backup()
    }

    func records() throws(BackupSyncError) -> any CloudKitPrivateRecordStore {
        switch backend {
        case .unavailable(let reason): throw .unavailable(reason)
        case .records(let records): records
        }
    }

    private func save(_ file: PublicBackupFile, merging archive: PublicArchive,
                      into records: any CloudKitPrivateRecordStore,
                      as account: CloudAccountID) async throws(BackupSyncError) -> BackupDelivery {
        let remote = try await records.record()
        try await requireAccount(account, in: records)
        var upload = file
        if let remote {
            let merged = archive.merging(try remote.value.backup().archive)
            do {
                upload = try PublicBackupCodec.export(merged, exportedAt: file.exportedAt, fileName: file.fileName)
            } catch {
                throw .unencodable
            }
        }
        let record = try CloudBackupRecord(file: upload)
        try await requireAccount(account, in: records)
        let saved = try await records.save(record, replacing: remote?.version)
        try await requireAccount(account, in: records)
        return .stored(Self.backupRecord(saved.value))
    }

    private func requireAccount(_ expected: CloudAccountID,
                                in records: any CloudKitPrivateRecordStore) async throws(BackupSyncError) {
        let current = try await records.accountID()
        guard current == expected else { throw .accountChanged(to: current) }
    }

    private static func backupRecord(_ header: CloudBackupHeader) -> BackupRecord {
        BackupRecord(destination: .cloudKit, fileName: header.fileName, at: header.exportedAt,
                     place: .iCloudDrive(folder: ""))
    }
}
