import Foundation

extension GameEvent {
    public func artworkCandidates(staticCovers: [URL] = [], fallback: URL? = nil) -> [URL] {
        EventArtwork.candidates(feedCover: cover, staticCovers: staticCovers, fallback: fallback)
    }
}

public enum EventArtwork {
    public static func candidates(feedCover: URL?, staticCovers: [URL] = [], fallback: URL? = nil) -> [URL] {
        let raw = [feedCover].compactMap { $0 } + staticCovers
        var seen: Set<URL> = []
        let ordered = raw.compactMap(CompanionURL.https).filter { seen.insert($0).inserted }
            .enumerated().sorted {
                let left = priority(of: $0.element)
                let right = priority(of: $1.element)
                return left == right ? $0.offset < $1.offset : left < right
            }.map(\.element)
        guard let fallback = fallback.flatMap(CompanionURL.https), !seen.contains(fallback) else { return ordered }
        return ordered + [fallback]
    }

    public static func isStatic(_ url: URL) -> Bool {
        ["jpg", "jpeg", "png"].contains(imageExtension(of: url))
    }

    private static func imageExtension(of url: URL) -> String {
        let sourceName = url.pathComponents.prefix(while: { $0 != "revision" }).last
        return sourceName.map { ($0 as NSString).pathExtension.lowercased() } ?? ""
    }

    private static func priority(of url: URL) -> Int {
        if isStatic(url) { return 0 }
        return imageExtension(of: url) == "gif" ? 2 : 1
    }
}

public struct EventArtworkClient: Sendable {
    public static let defaultAPIURL: URL = MediaWikiClient.apiURL

    private let session: URLSession
    private let wiki: MediaWikiClient
    private let cache: CompanionCache<URL?>
    private let media: CompanionCache<CodexArtwork.Asset>
    private let retryPolicy: CompanionRetryPolicy

    public init(cacheDirectory: URL, session: URLSession = .shared,
                apiURL: URL = defaultAPIURL,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.init(
            cacheDirectory: cacheDirectory,
            session: session,
            apiURL: apiURL,
            retryPolicy: .default,
            negativeCacheTTL: CompanionCacheLimits.defaultNegativeCacheTTL,
            now: now
        )
    }

    init(cacheDirectory: URL, session: URLSession, apiURL: URL,
         retryPolicy: CompanionRetryPolicy, negativeCacheTTL: TimeInterval,
         now: @escaping @Sendable () -> Date) {
        self.session = session
        self.retryPolicy = retryPolicy
        wiki = MediaWikiClient(session: session, apiURL: apiURL, retryPolicy: retryPolicy)
        cache = CompanionCache(directory: cacheDirectory, namespace: "event-art-v1", freshFor: 21_600,
                               negativeCacheTTL: negativeCacheTTL, now: now)
        media = CompanionCache(directory: cacheDirectory, namespace: "event-art-media-v1", freshFor: 7 * 86_400,
                               maxMemoryEntries: 8, maxDiskBytes: CompanionCacheLimits.mediaMaxDiskBytes,
                               negativeCacheTTL: negativeCacheTTL, now: now)
    }

    public func candidates(for event: GameEvent, officialCovers: [URL] = [], fallback: URL? = nil) async -> [URL] {
        let known = event.artworkCandidates(staticCovers: officialCovers)
        if Task.isCancelled { return known }
        if known.contains(where: EventArtwork.isStatic) {
            return event.artworkCandidates(staticCovers: officialCovers, fallback: fallback)
        }
        let wikiCover: URL?
        do {
            wikiCover = try await cache.value(for: "\(wiki.apiURL.absoluteString)|\(event.id)") {
                guard let article = try await wiki.article(event.name),
                      let image = WikiTemplateParser.templates(in: article.markup, named: "Event Infobox").first?["image"],
                      let url = try await wiki.imageURL(image), EventArtwork.isStatic(url)
                else { return nil }
                return url
            }
        } catch is CancellationError {
            return known
        } catch {
            if Task.isCancelled { return known }
            wikiCover = nil
        }
        if Task.isCancelled { return known }
        return event.artworkCandidates(staticCovers: officialCovers + [wikiCover].compactMap { $0 }, fallback: fallback)
    }

    public func loadImage(_ url: URL) async throws -> CodexArtwork.Asset {
        guard let https = CompanionURL.https(url) else { throw URLError(.unsupportedURL) }
        let session = session
        let retryPolicy = retryPolicy
        let asset = try await media.value(for: https.absoluteString, staleWhileRevalidate: true) {
            var request = URLRequest(url: https, cachePolicy: .reloadIgnoringLocalCacheData)
            request.httpShouldHandleCookies = false
            let (bytes, response) = try await CompanionHTTP.data(for: request, session: session, retryPolicy: retryPolicy)
            guard response.url.flatMap(CompanionURL.https) != nil else {
                throw CompanionAssetError.unsupportedURL
            }
            let format = try CompanionMediaValidator.validateImage(
                bytes: bytes,
                response: response,
                maxBytes: CompanionMediaValidator.defaultMaxAssetBytes
            )
            return CodexArtwork.Asset(url: https, bytes: bytes, format: format)
        }
        try Task.checkCancellation()
        return asset
    }

    public func loadCover(for event: GameEvent, officialCovers: [URL] = [], fallback: URL? = nil) async throws -> CodexArtwork.Asset {
        try Task.checkCancellation()
        let urls = await candidates(for: event, officialCovers: officialCovers, fallback: fallback)
        try Task.checkCancellation()
        guard !urls.isEmpty else { throw CompanionAssetError.unsupportedURL }
        var lastError: any Error = CompanionAssetError.unsupportedURL
        for url in urls {
            try Task.checkCancellation()
            do {
                return try await loadImage(url)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    public func purgeMemoryCache() async {
        await cache.purgeMemoryCache()
        await media.purgeMemoryCache()
    }

    public func diskUsageBytes() async -> Int {
        await cache.diskUsageBytes() + media.diskUsageBytes()
    }
}
