import Foundation

public enum BackupDestination: String, Hashable, Codable, Sendable {
    case localFolder
    case documentExport
    case cloudKit

    public var label: String {
        switch self {
        case .localFolder: "Local"
        case .documentExport: "iCloud Drive"
        case .cloudKit: "iCloud sync"
        }
    }
}

public enum BackupUnavailableReason: String, Hashable, Sendable {
    case entitlementMissing
    case notBuilt
}

public enum BackupAvailability: Hashable, Sendable {
    case available
    case unavailable(BackupUnavailableReason)
}

/// Why an iCloud private-database call failed, in the terms the Account screen shows.
public enum CloudSyncFailure: Hashable, Sendable {
    /// No iCloud account on the device, or it is restricted or needs to sign in again.
    case notAuthenticated
    /// Offline. The next sync retries.
    case networkUnavailable
    /// iCloud is busy or rate limiting. The next sync retries.
    case serviceUnavailable
    case quotaExceeded
    /// Another device saved first. The coordinator refetches and merges.
    case serverConflict
    case rejected(code: Int)
}

public enum BackupSyncError: Error, Hashable, Sendable {
    case unavailable(BackupUnavailableReason)
    case fileSystem(StoreFileError)
    case unreadableBackup(PublicBackupError)
    case unreadableExportLedger
    case unencodable
    case cloud(CloudSyncFailure)
    case localStore(StationPublicStoreError)
    /// This iPhone last synced with another iCloud account. Answer with `confirmAccount(_:_:)`; until then nothing is
    /// uploaded to the new account and no record here changes.
    case accountChanged(to: CloudAccountID)
}

public struct BackupRecord: Hashable, Codable, Sendable {
    public enum Place: Hashable, Codable, Sendable {
        case storeBackups
        case iCloudDrive(folder: String)
        case files(folder: String)

        public static let onMyPhone = "On My iPhone"
    }

    public let destination: BackupDestination
    public let fileName: String
    public let at: Date
    public let place: Place
}

public enum BackupDelivery: Hashable, Sendable {
    case stored(BackupRecord)
    case handOffToDocumentPicker(PublicBackupFile)
}

public protocol BackupSyncAdapter: Sendable {
    var destination: BackupDestination { get }
    var availability: BackupAvailability { get }
    func deliver(_ file: PublicBackupFile) async throws(BackupSyncError) -> BackupDelivery
    func lastBackup() async throws(BackupSyncError) -> BackupRecord?
}

extension BackupSyncError {
    static func fileStep<T>(_ step: () throws(StoreFileError) -> T) throws(BackupSyncError) -> T {
        do {
            return try step()
        } catch {
            throw .fileSystem(error)
        }
    }
}
