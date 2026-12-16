import CryptoKit
import Foundation

/// SHA-256 of an uncompressed backup file. It names one uploaded version of the archive.
public struct CloudBackupDigest: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(of data: Data) {
        rawValue = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// The record fields read without downloading the payload.
public struct CloudBackupHeader: Hashable, Sendable {
    public let fileName: String
    public let exportedAt: Date
    public let digest: CloudBackupDigest

    public init(fileName: String, exportedAt: Date, digest: CloudBackupDigest) {
        self.fileName = fileName
        self.exportedAt = exportedAt
        self.digest = digest
    }
}

/// One backup file as the private database holds it. `payload` is the LZFSE-compressed `PublicBackupFile` data.
public struct CloudBackupRecord: Hashable, Sendable {
    public let header: CloudBackupHeader
    public let payload: Data

    public init(header: CloudBackupHeader, payload: Data) {
        self.header = header
        self.payload = payload
    }

    public init(file: PublicBackupFile) throws(BackupSyncError) {
        guard let payload = try? (file.data as NSData).compressed(using: .lzfse) as Data else { throw .unencodable }
        self.init(header: CloudBackupHeader(fileName: file.fileName, exportedAt: file.exportedAt,
                                            digest: CloudBackupDigest(of: file.data)),
                  payload: payload)
    }

    /// Decompresses the payload and checks it against the digest before decoding it.
    public func backup() throws(BackupSyncError) -> PublicBackup {
        guard let data = try? (payload as NSData).decompressed(using: .lzfse) as Data,
              CloudBackupDigest(of: data) == header.digest else { throw .unreadableBackup(.unreadable) }
        do {
            return try PublicBackupCodec.decode(data)
        } catch {
            throw .unreadableBackup(error)
        }
    }
}

/// The server's change tag for the record. A save that names an older version fails with `.serverConflict`.
public struct CloudRecordVersion: Hashable, Sendable {
    public let token: Data

    public init(token: Data) {
        self.token = token
    }
}

public struct CloudVersioned<Value: Hashable & Sendable>: Hashable, Sendable {
    public let value: Value
    public let version: CloudRecordVersion

    public init(value: Value, version: CloudRecordVersion) {
        self.value = value
        self.version = version
    }
}

/// CloudKit's opaque user record name. It differs per Apple ID and says nothing else about who is signed in.
public struct CloudAccountID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

/// The one backup record in the user's iCloud private database. Implementations map their transport errors to
/// `BackupSyncError` and return nil when no backup exists yet. Every call answers for whoever is signed in right then.
public protocol CloudKitPrivateRecordStore: Sendable {
    /// Throws `.cloud(.notAuthenticated)` when no iCloud account is signed in and usable.
    func accountID() async throws(BackupSyncError) -> CloudAccountID
    /// Yields when an account signs in, signs out, or changes status. Watching starts before this returns.
    func accountChanges() -> AsyncStream<Void>
    func header() async throws(BackupSyncError) -> CloudVersioned<CloudBackupHeader>?
    func record() async throws(BackupSyncError) -> CloudVersioned<CloudBackupRecord>?
    /// Saves only if the server still holds `version`; nil means no record may exist yet.
    func save(_ record: CloudBackupRecord,
              replacing version: CloudRecordVersion?) async throws(BackupSyncError) -> CloudVersioned<CloudBackupHeader>
}
