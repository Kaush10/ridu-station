import Foundation

public struct CodexArtwork: Sendable {
    public struct Asset: Codable, Sendable {
        public enum Format: String, Codable, Sendable {
            case png, jpeg, gif, webP
        }

        public let url: URL
        public let bytes: Data
        public let format: Format
    }

    private struct Sources: Decodable {
        let attributes: [String: URL]
        let specialties: [String: URL]
        let factions: [String: URL]
        let bangboos: [String: URL]
        let bangbooIcons: [String: URL]
        let materials: [String: URL]
    }

    private static let sources: Sources? = {
        guard let directory = Bundle.module.resourceURL else { return nil }
        let url = directory.appending(path: "Bundled/Catalog/codex-art-sources.json")
        return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Sources.self, from: $0) }
    }()

    private let session: URLSession
    private let wiki: HoYoWikiArtwork
    private let media: CompanionCache<Asset>

    public init(cacheDirectory: URL = .cachesDirectory.appending(path: "StationCore", directoryHint: .isDirectory),
                session: URLSession = URLSession(configuration: .ephemeral)) {
        self.session = session
        wiki = HoYoWikiArtwork(session: session, directory: cacheDirectory)
        media = CompanionCache(directory: cacheDirectory, namespace: "codex-artwork", freshFor: 30 * 86_400,
                               maxMemoryEntries: 2, maxDiskBytes: 64 * 1024 * 1024, now: { Date() })
    }

    public static func icon(for attribute: Attribute, subAttribute: CatalogAgent.SubAttribute? = nil) -> URL? {
        subAttribute.flatMap { sources?.attributes[$0.rawValue] } ?? sources?.attributes[attribute.rawValue]
    }

    public static func icon(for specialty: Specialty) -> URL? {
        sources?.specialties[specialty.rawValue]
    }

    public static func icon(forFaction name: String) -> URL? {
        sources?.factions[name]
    }

    public static func bangbooPortrait(_ bangboo: CatalogBangboo) -> URL? {
        sources?.bangboos[bangboo.name]
    }

    /// The ZZZ Wiki's circular Bangboo icons are legible at inventory size.
    public static func bangbooIcon(_ bangboo: CatalogBangboo) -> URL? {
        sources?.bangbooIcons[bangboo.name]
    }

    /// HoYoWiki's ZZZ material index (menu 14). Only the URLs ship with the catalog.
    public static func materialIcon(named name: String) -> URL? {
        sources?.materials[name]
    }

    public static func discFace(for set: DiscSet, detail: DriveDiscCodexEntry? = nil,
                                tables: EnkaTables = .bundled) -> URL? {
        set.iconURL.flatMap(CompanionURL.https)
            ?? detail.flatMap { $0.id == set.id ? $0.iconURL.flatMap(CompanionURL.https) : nil }
            ?? tables.discSetIconURL(id: set.id)
    }

    public func wEngineDiscURL(for engine: CatalogWEngine) async throws -> URL? {
        try await wiki.interfaceAnimation(named: engine.name)
    }

    public func wEngineDisc(for engine: CatalogWEngine) async throws -> Asset? {
        guard let url = try await wEngineDiscURL(for: engine) else { return nil }
        try Task.checkCancellation()
        let asset = try await load(url)
        return asset.format == .gif || asset.format == .webP ? asset : nil
    }

    public func wEngineArt(for engine: CatalogWEngine, animated: Bool) async throws -> Asset {
        if animated, let asset = try? await wEngineDisc(for: engine) { return asset }
        try Task.checkCancellation()
        return try await load(engine.icon)
    }

    public func load(_ url: URL) async throws -> Asset {
        guard Self.allowed(url) else { throw URLError(.unsupportedURL) }
        let asset = try await media.value(for: url.absoluteString, staleWhileRevalidate: true) {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
            request.httpShouldHandleCookies = false
            let (bytes, response) = try await session.httpData(for: request)
            guard (200..<300).contains(response.statusCode), response.url.map(Self.allowed) == true,
                  bytes.count <= 12 * 1024 * 1024, let format = Self.format(of: bytes)
            else { throw URLError(.cannotDecodeContentData) }
            return Asset(url: url, bytes: bytes, format: format)
        }
        try Task.checkCancellation()
        return asset
    }

    private static func allowed(_ url: URL) -> Bool {
        guard CompanionURL.https(url) != nil else { return false }
        return HoYoWikiArtwork.isCDN(url) || ["enka.network", "static.wikia.nocookie.net"].contains(url.host())
    }

    private static func format(of bytes: Data) -> Asset.Format? {
        if bytes.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) { return .png }
        if bytes.starts(with: [255, 216, 255]) { return .jpeg }
        if bytes.starts(with: "GIF87a".utf8) || bytes.starts(with: "GIF89a".utf8) { return .gif }
        if bytes.starts(with: "RIFF".utf8), bytes.dropFirst(8).starts(with: "WEBP".utf8) { return .webP }
        return nil
    }
}
