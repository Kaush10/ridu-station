import Foundation

public struct PublicBackupFile: Hashable, Sendable {
    public let data: Data
    public let fileName: String
    public let contentTypeIdentifier: String
    public let exportedAt: Date
}

public struct PublicBackup: Hashable, Sendable {
    public let exportedAt: Date
    public let archive: PublicArchive
}

public enum PublicBackupError: Error, Hashable, Sendable {
    case notAStationPublicBackup
    case newerSchema(found: Int, supported: Int)
    case unreadable
    case unencodable
}

public enum PublicBackupCodec {
    public enum ImportMode: Hashable, Sendable {
        case replace
        case merge
    }

    public static let contentTypeIdentifier = "com.kaush.stationpublic.archive"
    public static let conformsToTypeIdentifier = "public.json"
    public static let fileExtension = "stationpublic.json"
    static let fileNamePrefix = "StationPublic-"

    public static func export(_ archive: PublicArchive, exportedAt: Date,
                              timeZone: TimeZone) throws(PublicBackupError) -> PublicBackupFile {
        try export(archive, exportedAt: exportedAt, fileName: fileName(exportedAt: exportedAt, timeZone: timeZone))
    }

    static func export(_ archive: PublicArchive, exportedAt: Date,
                       fileName: String) throws(PublicBackupError) -> PublicBackupFile {
        let envelope = StoreBackupEnvelope(format: contentTypeIdentifier, schemaVersion: PublicArchive.schemaVersion,
                                           exportedAt: exportedAt, archive: archive)
        let data: Data
        do {
            data = try StoreFiles.encodeBackup(envelope, archive: archive) { copy in
                copy.archive.pulls.setDecodedHistories([:])
                copy.archive.builds.clearTracksForSkeleton()
                copy.archive.roster.clearBuildsForSkeleton()
            }
        } catch {
            throw .unencodable
        }
        return PublicBackupFile(data: data, fileName: fileName, contentTypeIdentifier: contentTypeIdentifier,
                                exportedAt: exportedAt)
    }

    public static func fileName(exportedAt: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: exportedAt)
        return fileNamePrefix + String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
            + "." + fileExtension
    }

    public static func decode(_ data: Data) throws(PublicBackupError) -> PublicBackup {
        if let fast = StoreFiles.decodeBackupFastPath(data, as: StoreBackupEnvelope.self, attaching: { envelope, sections in
            guard envelope.format == contentTypeIdentifier, envelope.schemaVersion == PublicArchive.schemaVersion else {
                return false
            }
            if let histories = sections.histories { envelope.archive.pulls.setDecodedHistories(histories) }
            if let tracks = sections.tracks { envelope.archive.builds.setDecodedTracks(tracks) }
            if let rosterBuilds = sections.rosterBuilds { envelope.archive.roster.setDecodedBuilds(rosterBuilds) }
            return true
        }) {
            return PublicBackup(exportedAt: fast.exportedAt, archive: fast.archive)
        }
        let decoder = StoreFiles.decoder()
        guard let header = try? decoder.decode(StoreBackupHeader.self, from: data) else {
            throw .unreadable
        }
        guard header.format == contentTypeIdentifier else { throw .notAStationPublicBackup }
        guard let version = header.schemaVersion else { throw .unreadable }
        guard version <= PublicArchive.schemaVersion else {
            throw .newerSchema(found: version, supported: PublicArchive.schemaVersion)
        }
        guard version == PublicArchive.schemaVersion else {
            throw .unreadable
        }
        if let envelope = try? decoder.decode(StoreBackupEnvelope.self, from: data) {
            return PublicBackup(exportedAt: envelope.exportedAt, archive: envelope.archive)
        }
        if let nestedVersion = try? decoder.decode(StoreBackupNestedVersionProbe.self, from: data).archive?.schemaVersion,
           nestedVersion > PublicArchive.schemaVersion {
            throw .newerSchema(found: nestedVersion, supported: PublicArchive.schemaVersion)
        }
        throw .unreadable
    }

    public static func applying(_ backup: PublicBackup, to archive: PublicArchive, mode: ImportMode) -> PublicArchive {
        switch mode {
        case .replace: backup.archive
        case .merge: archive.merging(backup.archive)
        }
    }
}

private struct StoreBackupHeader: Decodable {
    let format: String?
    let schemaVersion: Int?
}

private struct StoreBackupNestedVersionProbe: Decodable {
    struct NestedVersion: Decodable {
        let schemaVersion: Int?
    }

    let archive: NestedVersion?
}

private struct StoreBackupEnvelope: Codable {
    let format: String
    let schemaVersion: Int
    let exportedAt: Date
    var archive: PublicArchive
}
