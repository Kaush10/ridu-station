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
    private let wiki: MediaWikiClient
    private let cache: CompanionCache<URL?>

    public init(cacheDirectory: URL, session: URLSession = .shared,
                apiURL: URL = URL(string: "https://zenless-zone-zero.fandom.com/api.php")!,
                now: @escaping @Sendable () -> Date = { Date() }) {
        wiki = MediaWikiClient(session: session, apiURL: apiURL)
        cache = CompanionCache(directory: cacheDirectory, namespace: "event-art-v1", freshFor: 21_600, now: now)
    }

    public func candidates(for event: GameEvent, officialCovers: [URL] = [], fallback: URL? = nil) async -> [URL] {
        let known = event.artworkCandidates(staticCovers: officialCovers)
        if known.contains(where: EventArtwork.isStatic) {
            return event.artworkCandidates(staticCovers: officialCovers, fallback: fallback)
        }
        let wikiCover = try? await cache.value(for: "\(wiki.apiURL.absoluteString)|\(event.id)") {
            guard let article = try await wiki.article(event.name),
                  let image = WikiTemplateParser.templates(in: article.markup, named: "Event Infobox").first?["image"],
                  let url = try await wiki.imageURL(image), EventArtwork.isStatic(url)
            else { return nil }
            return url
        }
        return event.artworkCandidates(staticCovers: officialCovers + [wikiCover].compactMap { $0 }, fallback: fallback)
    }
}
