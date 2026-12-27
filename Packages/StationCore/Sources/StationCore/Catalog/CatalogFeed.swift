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
    private static let feedLock = NSLock()

    struct Entry<Value: Sendable>: Sendable {
        let content: Value
        let fetchedAt: Date
        let generatedAt: Date?
        let metadata: Metadata?
    }

    typealias Parser<Value> = @Sendable (Data) throws(CatalogError) -> (Value, Date?)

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

    static func keep(_ data: Data, at url: URL, source: URL, etag: String?, fetchedAt: Date,
                     generatedAt: Date? = nil) {
        let metadata = Metadata(source: source, etag: etag, fetchedAt: fetchedAt, generatedAt: generatedAt)
        feedLock.withLock { write(data, metadata: metadata, to: url) }
    }

    private static func write(_ data: Data?, metadata: Metadata, to url: URL) {
        do {
            if let data {
                try writeAtomically(data, to: url)
            } else {
                excludeFromBackup(url)
            }
            try writeAtomically(PropertyListEncoder().encode(metadata), to: metadataURL(for: url))
        } catch {
            // Disk caches are best-effort. The verified in-memory snapshot remains usable.
        }
    }

    static func fetch<Value>(from source: URL, session: URLSession, cache: URL?, cached: Entry<Value>?,
                             now: @Sendable () -> Date, maxFutureSkew: TimeInterval, parse: Parser<Value>)
        async throws(CatalogError) -> Entry<Value> {
        let etag = cached?.metadata?.source == source ? cached?.metadata?.etag : nil
        var request = URLRequest(url: source, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        let (data, response) = try await CatalogHTTP.response(for: request, session: session, allowNotModified: etag != nil)
        let unchanged = response.statusCode == 304
        let content: Value
        let generatedAt: Date?
        if unchanged, let cached {
            content = cached.content
            generatedAt = cached.generatedAt
        } else {
            (content, generatedAt) = try parse(data)
        }
        let fetchedAt = now()
        if !unchanged, let generatedAt {
            try CatalogFreshness.validate(remote: generatedAt, current: cached?.generatedAt,
                                          now: fetchedAt, maxFutureSkew: maxFutureSkew)
        }
        let tag = response.value(forHTTPHeaderField: "ETag") ?? (unchanged ? etag : nil)
        let metadata = Metadata(source: source, etag: tag, fetchedAt: fetchedAt, generatedAt: generatedAt)
        let result = Entry(content: content, fetchedAt: fetchedAt, generatedAt: generatedAt, metadata: metadata)
        guard let cache else { return result }
        return feedLock.withLock {
            // A 304 validates only the payload we requested. A late download must be newer to win.
            if readMetadata(for: cache) != cached?.metadata,
               let latest = readEntry(cache, now: fetchedAt, maxFutureSkew: maxFutureSkew, parse: parse) {
                guard !unchanged, let generatedAt, let saved = latest.generatedAt, generatedAt > saved else { return latest }
            }
            write(unchanged ? nil : data, metadata: metadata, to: cache)
            return result
        }
    }

    static func readMetadata(for url: URL) -> Metadata? {
        guard let data = try? Data(contentsOf: metadataURL(for: url)) else { return nil }
        return try? PropertyListDecoder().decode(Metadata.self, from: data)
    }

    static func read<Value>(_ url: URL, now: Date, maxFutureSkew: TimeInterval, parse: Parser<Value>) -> Entry<Value>? {
        feedLock.withLock { readEntry(url, now: now, maxFutureSkew: maxFutureSkew, parse: parse) }
    }

    private static func readEntry<Value>(_ url: URL, now: Date, maxFutureSkew: TimeInterval,
                                         parse: Parser<Value>) -> Entry<Value>? {
        guard let data = try? Data(contentsOf: url), let (content, generatedAt) = try? parse(data) else { return nil }
        let metadata = readMetadata(for: url)
        for case let date? in [generatedAt, metadata?.generatedAt] {
            guard (try? CatalogFreshness.validate(remote: date, current: nil, now: now, maxFutureSkew: maxFutureSkew)) != nil
            else { return nil }
        }
        // An interrupted write may leave a validator from a different generation.
        let matching = metadata?.generatedAt == generatedAt ? metadata : nil
        guard let fetchedAt = matching?.fetchedAt
            ?? (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        else { return nil }
        return Entry(content: content, fetchedAt: fetchedAt, generatedAt: generatedAt, metadata: matching)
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
