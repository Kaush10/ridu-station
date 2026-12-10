import Foundation

public struct CloudKitBackupAdapter: BackupSyncAdapter {
    public enum Capability: Hashable, Sendable {
        case noEntitlement
        case entitledBuild

        public static var current: Capability {
            let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
            return Capability(provisioningProfile: profile.flatMap { try? Data(contentsOf: $0) })
        }

        public init(provisioningProfile: Data?) {
            guard let profile = provisioningProfile,
                  let start = profile.range(of: Data("<?xml".utf8)),
                  let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
                  let plist = try? PropertyListSerialization.propertyList(from: profile[start.lowerBound..<end.upperBound],
                                                                          format: nil) as? [String: Any],
                  let entitlements = plist["Entitlements"] as? [String: Any]
            else {
                self = .noEntitlement
                return
            }
            switch entitlements["com.apple.developer.icloud-services"] {
            case let services as [String] where services.contains("CloudKit"): self = .entitledBuild
            case let service as String where service == "*": self = .entitledBuild
            default: self = .noEntitlement
            }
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
        case .entitledBuild:
            #if canImport(CloudKit)
            backend = .records(CloudKitPrivateDatabase())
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
        for _ in 1..<CloudKitAutoSyncCoordinator.conflictAttempts {
            do throws(BackupSyncError) {
                return try await save(file, merging: archive, into: records)
            } catch .cloud(.serverConflict) {
                continue
            }
        }
        return try await save(file, merging: archive, into: records)
    }

    public func lastBackup() async throws(BackupSyncError) -> BackupRecord? {
        try await records().header().map { Self.backupRecord($0.value) }
    }

    /// The newest backup in iCloud, checksum-verified. Apply it with `PublicBackupCodec.applying(_:to:mode:)`.
    public func fetchLatestBackup() async throws(BackupSyncError) -> PublicBackup? {
        try await records().record()?.value.backup()
    }

    func records() throws(BackupSyncError) -> any CloudKitPrivateRecordStore {
        switch backend {
        case .unavailable(let reason): throw .unavailable(reason)
        case .records(let records): records
        }
    }

    private func save(_ file: PublicBackupFile, merging archive: PublicArchive,
                      into records: any CloudKitPrivateRecordStore) async throws(BackupSyncError) -> BackupDelivery {
        let remote = try await records.record()
        var upload = file
        if let remote {
            let merged = archive.merging(try remote.value.backup().archive)
            do {
                upload = try PublicBackupCodec.export(merged, exportedAt: file.exportedAt, fileName: file.fileName)
            } catch {
                throw .unencodable
            }
        }
        let saved = try await records.save(CloudBackupRecord(file: upload), replacing: remote?.version)
        return .stored(Self.backupRecord(saved.value))
    }

    private static func backupRecord(_ header: CloudBackupHeader) -> BackupRecord {
        BackupRecord(destination: .cloudKit, fileName: header.fileName, at: header.exportedAt,
                     place: .iCloudDrive(folder: ""))
    }
}
