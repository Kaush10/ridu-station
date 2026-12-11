import Foundation

public struct PublicBannersFeedClient: Sendable {
    public static let apiURL = URL(string: "https://zenless-zone-zero.fandom.com/api.php")!
    static let category = "Category:Signal Searches by Date Descending"
    static let newestPageCount = 16

    public static let bundled: [SignalBanner] = {
        do {
            return try parse(CatalogResource.data("banners-fandom.json"))
        } catch {
            preconditionFailure("Bundled banners snapshot is unreadable: \(error)")
        }
    }()

    private let session: URLSession
    private let now: @Sendable () -> Date
    private let api: URL

    public init(session: URLSession, now: @escaping @Sendable () -> Date = { Date() }, api: URL = apiURL) {
        self.session = session
        self.now = now
        self.api = api
    }

    /// The live banners, or the bundled ones when they can't be read. A live read is also kept at `cache`, so the
    /// next launch can draw from it before the network answers.
    public func banners(on region: ServerRegion, caching cache: URL? = nil) async -> CatalogFeed<[SignalBanner]> {
        do throws(CatalogError) {
            let data = try await CatalogHTTP.get(request, session: session)
            let banners = try Self.parse(data)
            if let cache { CatalogCache.keep(data, at: cache) }
            return CatalogFeed(content: Self.current(banners, at: now(), on: region), origin: .live(fetchedAt: now()))
        } catch {
            return CatalogFeed(content: Self.current(Self.bundled, at: now(), on: region),
                               origin: .bundled(fallbackFrom: error))
        }
    }

    /// The last live read kept at `cache`, current at `now`, dated when it was fetched. Nil when there is none or it
    /// no longer parses.
    public static func cached(at cache: URL, now: Date, on region: ServerRegion) -> CatalogFeed<[SignalBanner]>? {
        guard let (data, fetchedAt) = CatalogCache.read(cache), let banners = try? parse(data) else { return nil }
        return CatalogFeed(content: current(banners, at: now, on: region), origin: .live(fetchedAt: fetchedAt))
    }

    public static func current(_ banners: [SignalBanner], at now: Date, on region: ServerRegion) -> [SignalBanner] {
        banners.filter { $0.window.status(at: now, on: region) != .ended }
            .sorted { ($0.window.interval(on: region).start, $0.channel.rawValue, $0.name)
                < ($1.window.interval(on: region).start, $1.channel.rawValue, $1.name) }
    }

    private var request: URLRequest {
        var components = URLComponents(url: api, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            ("action", "query"), ("format", "json"), ("formatversion", "2"), ("generator", "categorymembers"),
            ("gcmtitle", Self.category), ("gcmlimit", String(Self.newestPageCount)), ("prop", "revisions"),
            ("rvprop", "content"), ("rvslots", "main"),
        ].map { URLQueryItem(name: $0.0, value: $0.1) }
        return URLRequest(url: components.url!)
    }

    static func parse(_ data: Data) throws(CatalogError) -> [SignalBanner] {
        guard let answer = try? JSONDecoder().decode(WireAnswer.self, from: data) else { throw .malformed }
        let drafts = answer.query.pages.compactMap { page in
            page.revisions?.first.flatMap { BannerDraft(title: page.title, wikitext: $0.slots.main.content) }
        }
        guard !drafts.isEmpty else { throw .malformed }
        let startDaysByVersion = Dictionary(grouping: drafts, by: \.version)
            .mapValues { Array(Set($0.map(\.startDay))).sorted() }
        return drafts.map { draft in
            let phase = (startDaysByVersion[draft.version]?.firstIndex(of: draft.startDay) ?? 0) + 1
            return SignalBanner(id: draft.title, name: draft.name, channel: draft.channel, featuredS: draft.featuredS,
                                featuredA: draft.featuredA, version: draft.version, phase: phase, window: draft.window)
        }
    }
}

private struct BannerDraft {
    let title: String
    let name: String
    let channel: SignalBanner.Channel
    let featuredS: [String]
    let featuredA: [String]
    let version: String
    let startDay: GameDay
    let window: EventWindow

    init?(title: String, wikitext: String) {
        let infobox = Self.fields(of: "Signal Search Infobox", in: wikitext)
        let pool = Self.fields(of: "Signal Search Pool", in: wikitext)
        let channel: SignalBanner.Channel
        switch infobox["type"] {
        case "Exclusive Channel": channel = .exclusive
        case "W-Engine Channel": channel = .wEngine
        default: return nil
        }
        let prefix = channel == .exclusive ? "agent" : "w-engine"
        guard let startWall = infobox["time_start"].flatMap(EventTime.WallClock.init),
              let endWall = infobox["time_end"].flatMap(EventTime.WallClock.init),
              let window = EventWindow(start: Self.time(startWall, offset: infobox["time_start_offset"]),
                                       end: Self.time(endWall, offset: infobox["time_end_offset"])),
              let version = Self.version(in: wikitext),
              let featuredS = pool["\(prefix)_S_F"].map(Self.names), !featuredS.isEmpty
        else { return nil }
        self.title = title
        name = String(title.split(separator: "/").first ?? Substring(title))
        self.channel = channel
        self.featuredS = featuredS
        featuredA = pool["\(prefix)_A_F"].map(Self.names) ?? []
        self.version = version
        startDay = startWall.day
        self.window = window
    }

    private static func fields(of template: String, in wikitext: String) -> [String: String] {
        guard let open = wikitext.range(of: "{{\(template)"),
              let close = wikitext.range(of: "\n}}", range: open.upperBound..<wikitext.endIndex)
        else { return [:] }
        let body = wikitext[open.upperBound..<close.lowerBound]
            .replacingOccurrences(of: "<!--.*?-->", with: "", options: .regularExpression)
        var fields: [String: String] = [:]
        for line in body.split(separator: "\n") where line.hasPrefix("|") {
            let parts = line.dropFirst().split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            fields[parts[0].trimmingCharacters(in: .whitespaces)] = parts[1].trimmingCharacters(in: .whitespaces)
        }
        return fields
    }

    private static func names(_ list: String) -> [String] {
        list.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func version(in wikitext: String) -> String? {
        guard let history = wikitext.range(of: #"\{\{Change History\|[^}]*\}\}"#, options: .regularExpression),
              let number = wikitext[history].range(of: #"[0-9]+\.[0-9]+"#, options: .regularExpression)
        else { return nil }
        return String(wikitext[history][number])
    }

    private static func time(_ wall: EventTime.WallClock, offset: String?) -> EventTime {
        guard let offset, let match = offset.range(of: #"^(GMT|UTC)[+-][0-9]{1,2}$"#, options: .regularExpression),
              let hours = Int(offset[match].dropFirst(3))
        else { return .serverLocal(wall) }
        return .instant(wall.instant(atUTCOffset: hours * 3600))
    }
}

private struct WireAnswer: Decodable {
    let query: Query

    struct Query: Decodable {
        let pages: [Page]
    }

    struct Page: Decodable {
        let title: String
        let revisions: [Revision]?
    }

    struct Revision: Decodable {
        let slots: Slots
    }

    struct Slots: Decodable {
        let main: Main
    }

    struct Main: Decodable {
        let content: String
    }
}
