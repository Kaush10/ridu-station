import Foundation

public enum CatalogError: Error, Hashable, Sendable {
    case offline
    case transport(URLError.Code)
    case httpStatus(Int)
    case malformed
    case unsupportedSchema(Int)
    case invalid(CatalogViolation)
    case stale(remote: Date, current: Date)
}

public enum CatalogViolation: Hashable, Sendable {
    case invalidBuildOverride(AgentID)
    case duplicateAgent(AgentID)
    case duplicateWEngine(Int)
    case duplicateBangboo(String)
    case duplicateDiscSet(Int)
    case unpairedCleanupDomain(DiscSet.CleanupDomain)
    case unknownComingAgent(AgentID)
    case duplicateCode(String)
    case unknownCombatAgent(AgentID)
    case duplicateCombatBoss(String)
    case duplicateEndgameBoss(String)
}

public enum CatalogOrigin: Hashable, Sendable {
    case live(fetchedAt: Date)
    case bundled(fallbackFrom: CatalogError?)
}

public struct CatalogFeed<Content: Sendable>: Sendable {
    public let content: Content
    public let origin: CatalogOrigin

    public init(content: Content, origin: CatalogOrigin) {
        self.content = content
        self.origin = origin
    }
}

extension CatalogFeed: Equatable where Content: Equatable {}

enum CatalogOTA {
    private static let baseURL = PublicCatalog.defaultOTAURL.deletingLastPathComponent()

    static func url(_ fileName: String) -> URL {
        baseURL.appending(path: fileName)
    }

    static func deduplicated(_ urls: [URL?]) -> [URL] {
        var seen: Set<URL> = []
        var result: [URL] = []
        for case let url? in urls where seen.insert(url).inserted {
            result.append(url)
        }
        return result
    }
}

/// A feed's last live bytes on disk, dated by sidecar metadata or the file's modification time,
/// written atomically and excluded from iCloud/iTunes backup (App Store Guideline 2.23).
enum CatalogCache {
    struct Metadata: Codable, Hashable, Sendable {
        var source: URL
        var etag: String?
        var fetchedAt: Date
        var generatedAt: Date?
    }

    static func metadataURL(for url: URL) -> URL {
        url.appendingPathExtension("meta")
    }

    static func excludeFromBackup(_ url: URL) {
        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? target.setResourceValues(values)
    }

    static func writeAtomically(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        excludeFromBackup(url)
    }

    static func keep(_ data: Data, at url: URL) {
        try? writeAtomically(data, to: url)
    }

    static func keep(_ data: Data, at url: URL, source: URL, etag: String?, fetchedAt: Date,
                     generatedAt: Date? = nil) {
        do {
            try writeAtomically(data, to: url)
            let metadata = Metadata(source: source, etag: etag, fetchedAt: fetchedAt, generatedAt: generatedAt)
            try writeAtomically(PropertyListEncoder().encode(metadata), to: metadataURL(for: url))
        } catch {
            // Disk caches are best-effort; the verified in-memory snapshot remains usable.
        }
    }

    static func updateMetadata(at url: URL, source: URL, etag: String?, fetchedAt: Date,
                               generatedAt: Date? = nil) {
        excludeFromBackup(url)
        let metadata = Metadata(source: source, etag: etag, fetchedAt: fetchedAt, generatedAt: generatedAt)
        if let encoded = try? PropertyListEncoder().encode(metadata) {
            try? writeAtomically(encoded, to: metadataURL(for: url))
        }
    }

    static func readMetadata(for url: URL) -> Metadata? {
        guard let data = try? Data(contentsOf: metadataURL(for: url)) else { return nil }
        return try? PropertyListDecoder().decode(Metadata.self, from: data)
    }

    static func readEntry(_ url: URL) -> (data: Data, fetchedAt: Date, metadata: Metadata?)? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let metadata = readMetadata(for: url)
        let fetchedAt: Date
        if let recorded = metadata?.fetchedAt {
            fetchedAt = recorded
        } else if let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
            fetchedAt = modified
        } else {
            return nil
        }
        return (data, fetchedAt, metadata)
    }

    static func read(_ url: URL) -> (Data, Date)? {
        guard let entry = readEntry(url) else { return nil }
        return (entry.data, entry.fetchedAt)
    }
}

enum CatalogHTTP {
    static func get(_ request: URLRequest, session: URLSession) async throws(CatalogError) -> Data {
        try await response(for: request, session: session).0
    }

    static func response(for request: URLRequest, session: URLSession, allowNotModified: Bool = false)
        async throws(CatalogError) -> (Data, HTTPURLResponse) {
        let data: Data
        let response: HTTPURLResponse
        do {
            try Task.checkCancellation()
            (data, response) = try await session.httpData(for: request)
            try Task.checkCancellation()
        } catch is CancellationError {
            throw .transport(.cancelled)
        } catch {
            let urlError = error as? URLError
            if Task.isCancelled || urlError?.code == .cancelled { throw .transport(.cancelled) }
            StationLog.record(.network(.catalogRequestFailed))
            guard let urlError else { throw .transport(.unknown) }
            throw urlError.meansOffline ? .offline : .transport(urlError.code)
        }
        guard (200..<300).contains(response.statusCode) || (allowNotModified && response.statusCode == 304) else {
            StationLog.record(.network(.catalogRequestFailed))
            throw .httpStatus(response.statusCode)
        }
        return (data, response)
    }
}

enum CatalogResource {
    static func data(_ name: String) -> Data {
        guard let url = Bundle.module.resourceURL?.appending(path: "Bundled/Catalog/\(name)"),
              let data = try? Data(contentsOf: url)
        else { preconditionFailure("Missing bundled resource Catalog/\(name)") }
        return data
    }
}
