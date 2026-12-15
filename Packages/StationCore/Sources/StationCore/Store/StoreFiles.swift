import Foundation

enum StoreFiles {
    static func encoder(dates: JSONEncoder.DateEncodingStrategy = .custom(encodeGameDate)) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = dates
        return encoder
    }

    static func decoder(dates: JSONDecoder.DateDecodingStrategy = .custom(decodeGameDate)) -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = dates
        return decoder
    }

    private static func encodeGameDate(_ date: Date, to encoder: Encoder) throws {
        guard GameClock.supportedInstants.contains(date) else {
            throw EncodingError.invalidValue(date, .init(codingPath: encoder.codingPath, debugDescription: "Date outside game calendar"))
        }
        try date.encode(to: encoder)
    }

    private static func decodeGameDate(from decoder: Decoder) throws -> Date {
        let date = try Date(from: decoder)
        guard GameClock.supportedInstants.contains(date) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Date outside game calendar"))
        }
        return date
    }

    static func write(_ data: Data, to url: URL) throws(StoreFileError) {
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            StationLog.record(.store(.fileWriteFailed))
            throw StoreFileError(url, error)
        }
    }

    static func read(_ url: URL) throws(StoreFileError) -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        } catch {
            StationLog.record(.store(.fileReadFailed))
            throw StoreFileError(url, error)
        }
    }

    static func createFolder(_ url: URL) throws(StoreFileError) {
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            throw StoreFileError(url, error)
        }
    }

    static func move(_ source: URL, to destination: URL) throws(StoreFileError) {
        do {
            try FileManager.default.moveItem(at: source, to: destination)
        } catch {
            throw StoreFileError(source, error)
        }
    }

    static func rename(_ source: URL, to destination: URL) throws(StoreFileError) {
        guard Darwin.rename(source.path, destination.path) == 0 else {
            throw StoreFileError(destination, NSError(domain: NSPOSIXErrorDomain, code: Int(errno)))
        }
    }

    static func renameIfAbsent(_ source: URL, to destination: URL) throws(StoreFileError) -> Bool {
        if Darwin.renamex_np(source.path, destination.path, UInt32(RENAME_EXCL)) == 0 { return true }
        let code = errno
        if code == EEXIST { return false }
        throw StoreFileError(destination, NSError(domain: NSPOSIXErrorDomain, code: Int(code)))
    }

    /// Puts lost bytes back without replacing a file another writer saved first. Returns what `url` now holds.
    static func restoreIfMissing(_ data: Data, to url: URL) throws(StoreFileError) -> Data {
        let staging = url.deletingLastPathComponent().appending(path: ".restore-\(UUID().uuidString).tmp")
        try write(data, to: staging)
        defer { try? remove(staging) }
        if try renameIfAbsent(staging, to: url) { return data }
        return try read(url) ?? data
    }

    static func contents(of folder: URL) throws(StoreFileError) -> [URL] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        do {
            return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        } catch {
            throw StoreFileError(folder, error)
        }
    }

    static func remove(_ url: URL) throws(StoreFileError) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        } catch {
            throw StoreFileError(url, error)
        }
    }

    static func decodeArchive(_ data: Data) throws(StationPublicStoreError) -> PublicArchive? {
        let decoder = decoder()
        if let archive = try? decoder.decode(PublicArchive.self, from: data) {
            return archive
        }
        if let version = try? decoder.decode(StoreVersionProbe.self, from: data).schemaVersion,
           version > PublicArchive.schemaVersion {
            StationLog.record(.store(.incompatibleArchive))
            throw .newerSchema(found: version, supported: PublicArchive.schemaVersion)
        }
        StationLog.record(.store(.archiveDecodeFailed))
        return nil
    }
}

public struct StoreFileError: Error, Hashable, Sendable {
    public let path: String
    public let code: Int

    init(posix code: Int32, at url: URL) {
        path = url.path
        self.code = Int(code)
    }

    init(_ url: URL, _ error: any Error) {
        path = url.path
        code = (error as NSError).code
    }
}

private struct StoreVersionProbe: Decodable {
    let schemaVersion: Int
}
