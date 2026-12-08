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

    public init(catalog: PublicCatalog = .bundled, cacheURL: URL? = nil, now: @escaping @Sendable () -> Date = { Date() }) {
        self.cacheURL = cacheURL
        self.now = now
        if let cacheURL, let data = try? Data(contentsOf: cacheURL),
           let saved = try? PropertyListDecoder().decode(Entry.self, from: data),
           let verified = try? PublicCatalog.decode(saved.payload), verified.generatedAt >= catalog.generatedAt {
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
        guard remote.generatedAt >= catalog.generatedAt else {
            throw .stale(remote: remote.generatedAt, current: catalog.generatedAt)
        }
        if remote.generatedAt == catalog.generatedAt, sequence < lastApplied { return catalog }
        lastApplied = max(lastApplied, sequence)
        catalog = remote
        save(Entry(source: url, payload: data, etag: responseTag, fetchedAt: now()))
        return remote
    }

    private func save(_ entry: Entry) {
        self.entry = entry
        guard let cacheURL else { return }
        do {
            try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListEncoder().encode(entry).write(to: cacheURL, options: .atomic)
        } catch {
            // Caches can be unavailable while the verified in-memory catalog is still usable.
        }
    }
}
