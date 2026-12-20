import Foundation

public actor PublicCatalogStore {
    private struct Entry: Codable {
        let source: URL
        let payload: Data
        var etag: String?
        var fetchedAt: Date
    }

    public private(set) var catalog: PublicCatalog
    public var origin: CatalogOrigin {
        entry.map { .live(fetchedAt: $0.fetchedAt) } ?? .bundled(fallbackFrom: nil)
    }

    private var entry: Entry?
    private var requestNumber: UInt64 = 0
    private var lastApplied: UInt64 = 0
    private let cacheURL: URL?
    private let now: @Sendable () -> Date
    private let maxFutureSkew: TimeInterval

    public init(catalog: PublicCatalog = .bundled, cacheURL: URL? = nil,
                now: @escaping @Sendable () -> Date = { Date() },
                maxFutureSkew: TimeInterval = CatalogFreshness.defaultMaxFutureSkew) {
        self.cacheURL = cacheURL
        self.now = now
        self.maxFutureSkew = maxFutureSkew
        if let cacheURL, let data = try? Data(contentsOf: cacheURL),
           let saved = try? PropertyListDecoder().decode(Entry.self, from: data),
           let verified = try? PublicCatalog.decode(saved.payload),
           (try? CatalogFreshness.validate(remote: verified.generatedAt, current: catalog.generatedAt,
                                           now: now(), maxFutureSkew: maxFutureSkew)) != nil {
            self.catalog = verified
            entry = saved
        } else {
            self.catalog = catalog
        }
    }

    @discardableResult
    public func refresh(session: URLSession, from url: URL) async throws(CatalogError) -> PublicCatalog {
        requestNumber += 1
        let sequence = requestNumber
        let etag = entry?.source == url ? entry?.etag : nil
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        let (data, response) = try await CatalogHTTP.response(for: request, session: session, allowNotModified: etag != nil)
        let responseTag = response.value(forHTTPHeaderField: "ETag")
        if response.statusCode == 304 {
            guard sequence > lastApplied, var saved = entry, saved.source == url, saved.etag == etag else { return catalog }
            saved.fetchedAt = now()
            saved.etag = responseTag ?? etag
            lastApplied = sequence
            save(saved)
            return catalog
        }

        let remote = try PublicCatalog.decode(data)
        try CatalogFreshness.validate(remote: remote.generatedAt, current: catalog.generatedAt,
                                      now: now(), maxFutureSkew: maxFutureSkew)
        if Task.isCancelled { throw .transport(.cancelled) }
        if remote.generatedAt == catalog.generatedAt, sequence < lastApplied { return catalog }
        lastApplied = max(lastApplied, sequence)
        catalog = remote
        save(Entry(source: url, payload: data, etag: responseTag, fetchedAt: now()))
        return remote
    }

    /// Tries each source URL in order (for example, OTA primary followed by fallback mirrors),
    /// returning the first valid catalog update or throwing the last failure while keeping the current catalog.
    @discardableResult
    public func refresh(session: URLSession, from urls: [URL] = [PublicCatalog.defaultOTAURL])
        async throws(CatalogError) -> PublicCatalog {
        let candidates = CatalogOTA.deduplicated(urls)
        guard !candidates.isEmpty else { throw .malformed }
        var lastError: CatalogError = .malformed
        for url in candidates {
            if Task.isCancelled { throw .transport(.cancelled) }
            do throws(CatalogError) {
                return try await refresh(session: session, from: url)
            } catch {
                if Task.isCancelled || error == .transport(.cancelled) { throw .transport(.cancelled) }
                lastError = error
            }
        }
        throw lastError
    }

    private func save(_ entry: Entry) {
        self.entry = entry
        guard let cacheURL else { return }
        do {
            try CatalogCache.writeAtomically(PropertyListEncoder().encode(entry), to: cacheURL)
        } catch {
            // Caches can be unavailable while the verified in-memory catalog is still usable.
        }
    }
}
