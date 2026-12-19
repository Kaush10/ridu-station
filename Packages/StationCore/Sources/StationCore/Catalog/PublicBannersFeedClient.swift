import Foundation

public struct PublicBannersFeedClient: Sendable {
    public static let schemaVersion = 1
    public static let defaultOTAURL = CatalogOTA.url("banners-v1.json")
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
    private let otaURL: URL?
    private let api: URL
    private let maxFutureSkew: TimeInterval

    public init(session: URLSession, now: @escaping @Sendable () -> Date = { Date() },
                otaURL: URL? = defaultOTAURL, api: URL = apiURL,
                maxFutureSkew: TimeInterval = CatalogFreshness.defaultMaxFutureSkew) {
        self.session = session
        self.now = now
        self.otaURL = otaURL
        self.api = api
        self.maxFutureSkew = maxFutureSkew
    }

    /// Fetches banners using ordered failover:
    /// OTA primary -> direct upstream -> last-known-good disk cache -> bundled snapshot.
    /// Live reads use conditional ETag/304 caching and are saved atomically (excluded from backup) at `cache`.
    public func banners(on region: ServerRegion, caching cache: URL? = nil) async -> CatalogFeed<[SignalBanner]> {
        let cachedEntry = cache.flatMap { Self.readCachedEntry(at: $0, now: now(), maxFutureSkew: maxFutureSkew) }
        var directError: CatalogError?
        let directURL: URL?
        do throws(CatalogError) {
            directURL = try makeRequest().url
        } catch {
            directURL = nil
            directError = error
        }
        let sources = CatalogOTA.deduplicated([otaURL, directURL])
        var lastError: CatalogError?

        for sourceURL in sources {
            do throws(CatalogError) {
                let etag = cachedEntry?.metadata?.source == sourceURL ? cachedEntry?.metadata?.etag : nil
                var req = URLRequest(url: sourceURL, cachePolicy: .reloadIgnoringLocalCacheData)
                req.setValue(etag, forHTTPHeaderField: "If-None-Match")
                let (data, response) = try await CatalogHTTP.response(for: req, session: session,
                                                                      allowNotModified: etag != nil)
                let responseTag = response.value(forHTTPHeaderField: "ETag")
                if response.statusCode == 304, let cachedEntry, let cache {
                    let fetchedAt = now()
                    CatalogCache.updateMetadata(at: cache, source: sourceURL, etag: responseTag ?? etag,
                                                fetchedAt: fetchedAt, generatedAt: cachedEntry.metadata?.generatedAt)
                    return CatalogFeed(content: Self.current(cachedEntry.banners, at: fetchedAt, on: region),
                                       origin: .live(fetchedAt: fetchedAt))
                }

                let parsed = try Self.parseWithMetadata(data)
                let fetchedAt = now()
                if let generatedAt = parsed.generatedAt {
                    try CatalogFreshness.validate(remote: generatedAt, current: cachedEntry?.metadata?.generatedAt,
                                                  now: fetchedAt, maxFutureSkew: maxFutureSkew)
                }
                if let cache {
                    CatalogCache.keep(data, at: cache, source: sourceURL, etag: responseTag,
                                      fetchedAt: fetchedAt, generatedAt: parsed.generatedAt)
                }
                return CatalogFeed(content: Self.current(parsed.banners, at: fetchedAt, on: region),
                                   origin: .live(fetchedAt: fetchedAt))
            } catch {
                lastError = error
            }
        }

        if let directError {
            lastError = directError
        }
        if let cachedEntry {
            return CatalogFeed(content: Self.current(cachedEntry.banners, at: now(), on: region),
                               origin: .live(fetchedAt: cachedEntry.fetchedAt))
        }
        return CatalogFeed(content: Self.current(Self.bundled, at: now(), on: region),
                           origin: .bundled(fallbackFrom: lastError))
    }

    /// The last live read kept at `cache`, current at `now`, dated when it was fetched. Nil when there is none, it
    /// no longer parses, or its timestamp exceeds the allowed future skew.
    public static func cached(at cache: URL, now: Date, on region: ServerRegion,
                              maxFutureSkew: TimeInterval = CatalogFreshness.defaultMaxFutureSkew)
        -> CatalogFeed<[SignalBanner]>? {
        guard let entry = readCachedEntry(at: cache, now: now, maxFutureSkew: maxFutureSkew) else { return nil }
        return CatalogFeed(content: current(entry.banners, at: now, on: region), origin: .live(fetchedAt: entry.fetchedAt))
    }

    private static func readCachedEntry(at cache: URL, now: Date = Date(),
                                        maxFutureSkew: TimeInterval = CatalogFreshness.defaultMaxFutureSkew)
        -> (banners: [SignalBanner], fetchedAt: Date, metadata: CatalogCache.Metadata?)? {
        guard let entry = CatalogCache.readEntry(cache),
              let parsed = try? parseWithMetadata(entry.data)
        else { return nil }
        if let generatedAt = parsed.generatedAt,
           (try? CatalogFreshness.validate(remote: generatedAt, current: nil,
                                           now: now, maxFutureSkew: maxFutureSkew)) == nil {
            return nil
        }
        if let recordedGeneratedAt = entry.metadata?.generatedAt,
           (try? CatalogFreshness.validate(remote: recordedGeneratedAt, current: nil,
                                           now: now, maxFutureSkew: maxFutureSkew)) == nil {
            return nil
        }
        return (parsed.banners, entry.fetchedAt, entry.metadata)
    }

    public static func current(_ banners: [SignalBanner], at now: Date, on region: ServerRegion) -> [SignalBanner] {
        banners.filter { $0.window.status(at: now, on: region) != .ended }
            .sorted { ($0.window.interval(on: region).start, $0.channel.rawValue, $0.name)
                < ($1.window.interval(on: region).start, $1.channel.rawValue, $1.name) }
    }

    func makeRequest() throws(CatalogError) -> URLRequest {
        guard var components = URLComponents(url: api, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = components.host, !host.isEmpty
        else {
            throw .malformed
        }
        components.queryItems = [
            ("action", "query"), ("format", "json"), ("formatversion", "2"), ("generator", "categorymembers"),
            ("gcmtitle", Self.category), ("gcmlimit", String(Self.newestPageCount)), ("prop", "revisions"),
            ("rvprop", "content"), ("rvslots", "main"),
        ].map { URLQueryItem(name: $0.0, value: $0.1) }
        guard let url = components.url else { throw .malformed }
        return URLRequest(url: url)
    }

    static func parse(_ data: Data) throws(CatalogError) -> [SignalBanner] {
        try parseWithMetadata(data).banners
    }

    static func parseWithMetadata(_ data: Data) throws(CatalogError) -> (banners: [SignalBanner], generatedAt: Date?) {
        let envelope: WireBannersEnvelope
        do {
            envelope = try CatalogJSON.decoder.decode(WireBannersEnvelope.self, from: data)
        } catch let error as CatalogError {
            throw error
        } catch {
            throw .malformed
        }
        if let directBanners = envelope.banners {
            guard !directBanners.isEmpty else { throw .malformed }
            return (directBanners, envelope.generatedAt)
        }
        guard let query = envelope.query else { throw .malformed }
        let drafts = query.pages.compactMap { page in
            page.revisions?.first.flatMap { BannerDraft(title: page.title, wikitext: $0.slots.main.content) }
        }
        guard !drafts.isEmpty else { throw .malformed }
        let startDaysByVersion = Dictionary(grouping: drafts, by: \.version)
            .mapValues { Array(Set($0.map(\.startDay))).sorted() }
        let banners = drafts.map { draft in
            let phase = (startDaysByVersion[draft.version]?.firstIndex(of: draft.startDay) ?? 0) + 1
            return SignalBanner(id: draft.title, name: draft.name, channel: draft.channel, featuredS: draft.featuredS,
                                featuredA: draft.featuredA, version: draft.version, phase: phase, window: draft.window)
        }
        return (banners, envelope.generatedAt)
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

    static func time(_ wall: EventTime.WallClock, offset: String?) -> EventTime {
        guard let offset, let match = offset.range(of: #"^(GMT|UTC)[+-][0-9]{1,2}$"#, options: .regularExpression),
              let hours = Int(offset[match].dropFirst(3))
        else { return .serverLocal(wall) }
        return .instant(wall.instant(atUTCOffset: hours * 3600))
    }
}

private struct WireOTABanner: Decodable {
    let banner: SignalBanner

    private enum CodingKeys: String, CodingKey {
        case id, name, channel, featuredS, featuredA, version, phase, window
        case startTime, startTimeOffset, endTime, endTimeOffset
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(String.self, forKey: .id)
        let name = try c.decode(String.self, forKey: .name)
        let channel = try c.decode(SignalBanner.Channel.self, forKey: .channel)
        let featuredS = try c.decode([String].self, forKey: .featuredS)
        guard !featuredS.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .featuredS, in: c, debugDescription: "Empty featuredS")
        }
        let featuredA = try c.decodeIfPresent([String].self, forKey: .featuredA) ?? []
        let version = try c.decode(String.self, forKey: .version)
        let phase = try c.decode(Int.self, forKey: .phase)

        let window: EventWindow
        if c.contains(.window), try !c.decodeNil(forKey: .window) {
            window = try c.decode(EventWindow.self, forKey: .window)
        } else {
            let startRaw = try c.decode(String.self, forKey: .startTime)
            let endRaw = try c.decode(String.self, forKey: .endTime)
            let startOffset = try c.decodeIfPresent(String.self, forKey: .startTimeOffset)
            let endOffset = try c.decodeIfPresent(String.self, forKey: .endTimeOffset)
            guard let startWall = EventTime.WallClock(startRaw),
                  let endWall = EventTime.WallClock(endRaw),
                  let resolved = EventWindow(start: BannerDraft.time(startWall, offset: startOffset),
                                             end: BannerDraft.time(endWall, offset: endOffset))
            else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                        debugDescription: "Invalid banner time window"))
            }
            window = resolved
        }

        banner = SignalBanner(id: id, name: name, channel: channel, featuredS: featuredS,
                              featuredA: featuredA, version: version, phase: phase, window: window)
    }
}

private struct WireBannersEnvelope: Decodable {
    let generatedAt: Date?
    let banners: [SignalBanner]?
    let query: WireAnswer.Query?

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, generatedAt, banners, query
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion),
           schemaVersion != PublicBannersFeedClient.schemaVersion {
            throw CatalogError.unsupportedSchema(schemaVersion)
        }
        generatedAt = try c.decodeIfPresent(Date.self, forKey: .generatedAt)
        banners = try c.lossyArrayIfPresent(WireOTABanner.self, forKey: .banners)?.map(\.banner)
        query = try c.decodeIfPresent(WireAnswer.Query.self, forKey: .query)
    }
}

private struct WireAnswer: Decodable {
    let query: Query

    struct Query: Decodable {
        let pages: [Page]

        private enum CodingKeys: String, CodingKey { case pages }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard c.contains(.pages) else {
                throw DecodingError.keyNotFound(CodingKeys.pages,
                                                .init(codingPath: decoder.codingPath, debugDescription: "Missing pages"))
            }
            pages = try c.lossyArray(Page.self, forKey: .pages)
        }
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
