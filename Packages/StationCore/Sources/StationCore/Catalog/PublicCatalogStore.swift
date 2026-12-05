import Foundation

public actor PublicCatalogStore {
    public private(set) var catalog: PublicCatalog
    public private(set) var origin: CatalogOrigin
    private let now: @Sendable () -> Date

    public init(catalog: PublicCatalog = .bundled, now: @escaping @Sendable () -> Date = { Date() }) {
        self.catalog = catalog
        self.now = now
        origin = .bundled(fallbackFrom: nil)
    }

    @discardableResult
    public func refresh(session: URLSession, from url: URL) async throws(CatalogError) -> PublicCatalog {
        let data = try await CatalogHTTP.get(URLRequest(url: url), session: session)
        let remote = try PublicCatalog.decode(data)
        guard remote.generatedAt >= catalog.generatedAt else {
            throw .stale(remote: remote.generatedAt, current: catalog.generatedAt)
        }
        catalog = remote
        origin = .live(fetchedAt: now())
        return remote
    }
}
