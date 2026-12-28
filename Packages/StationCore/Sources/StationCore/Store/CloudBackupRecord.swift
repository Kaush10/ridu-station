import Compression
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

    // NSData accepts trailing bytes. A backup must consume exactly one complete LZFSE stream.
    private func decompressedPayload() -> Data? {
        payload.withUnsafeBytes { bytes in
            guard let source = bytes.bindMemory(to: UInt8.self).baseAddress, !bytes.isEmpty else { return nil }
            return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 64 * 1024) { buffer in
                guard let destination = buffer.baseAddress else { return nil }
                var stream = compression_stream(dst_ptr: destination, dst_size: 0, src_ptr: source, src_size: 0, state: nil)
                guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_LZFSE) == COMPRESSION_STATUS_OK
                else { return nil }
                defer { compression_stream_destroy(&stream) }
                stream.src_ptr = source
                // The decoder may buffer past the end marker. Hold back the last byte so an
                // early end is distinguishable even when the decoder consumes its entire input.
                stream.src_size = bytes.count - 1
                var final = false
                var data = Data()
                while true {
                    stream.dst_ptr = destination
                    stream.dst_size = buffer.count
                    let status = compression_stream_process(&stream, final ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0)
                    let written = buffer.count - stream.dst_size
                    data.append(destination, count: written)
                    if status == COMPRESSION_STATUS_END { return final && stream.src_size == 0 ? data : nil }
                    guard status == COMPRESSION_STATUS_OK else { return nil }
                    if !final && written < buffer.count {
                        stream.src_size += 1
                        final = true
                    } else if written == 0 {
                        return nil
                    }
                }
            }
        }
    }

    /// Decompresses the payload and checks it against the digest before decoding it.
    public func backup() throws(BackupSyncError) -> PublicBackup {
        guard let data = decompressedPayload(),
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
