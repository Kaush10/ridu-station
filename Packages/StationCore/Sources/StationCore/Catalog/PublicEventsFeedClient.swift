import Foundation

public struct PublicEventsFeedClient: Sendable {
    public struct Snapshot: Hashable, Sendable {
        public let version: String
        public let versionName: String
        public let versionWindow: EventWindow
        public let versionCover: URL?
        public let events: [GameEvent]

        public func current(at now: Date, on region: ServerRegion) -> [GameEvent] {
            events.filter { $0.window.status(at: now, on: region) != .ended }
        }
    }

    public static let schemaVersion = 1
    public static let defaultOTAURL = CatalogOTA.url("events-v1.json")
    public static let feedURL = URL(string: "https://starrailassistant.top/api/v1/activity/zzz-en-US.json")!

    public static let bundled: Snapshot = {
        do {
            return try parse(CatalogResource.data("events-zzz-en-US.json"))
        } catch {
            preconditionFailure("Bundled events snapshot is unreadable: \(error)")
        }
    }()

    private let session: URLSession
    private let now: @Sendable () -> Date
    private let otaURL: URL?
    private let url: URL
    private let maxFutureSkew: TimeInterval

    public init(session: URLSession, now: @escaping @Sendable () -> Date = { Date() },
                otaURL: URL? = defaultOTAURL, url: URL = feedURL,
                maxFutureSkew: TimeInterval = CatalogFreshness.defaultMaxFutureSkew) {
        self.session = session
        self.now = now
        self.otaURL = otaURL
        self.url = url
        self.maxFutureSkew = maxFutureSkew
    }

    /// Fetches the events feed using ordered failover:
    /// OTA primary -> direct upstream -> last-known-good disk cache -> bundled snapshot.
    /// Live reads use conditional ETag/304 caching and are saved atomically (excluded from backup) at `cache`.
    public func fetch(caching cache: URL? = nil) async -> CatalogFeed<Snapshot> {
        let cachedEntry = cache.flatMap { Self.readCachedEntry(at: $0, now: now(), maxFutureSkew: maxFutureSkew) }
        let sources = CatalogOTA.deduplicated([otaURL, url])
        var lastError: CatalogError?

        for sourceURL in sources {
            do throws(CatalogError) {
                let etag = cachedEntry?.metadata?.source == sourceURL ? cachedEntry?.metadata?.etag : nil
                var request = URLRequest(url: sourceURL, cachePolicy: .reloadIgnoringLocalCacheData)
                request.setValue(etag, forHTTPHeaderField: "If-None-Match")
                let (data, response) = try await CatalogHTTP.response(for: request, session: session,
                                                                      allowNotModified: etag != nil)
                let responseTag = response.value(forHTTPHeaderField: "ETag")
                if response.statusCode == 304, let cachedEntry, let cache {
                    let fetchedAt = now()
                    CatalogCache.updateMetadata(at: cache, source: sourceURL, etag: responseTag ?? etag,
                                                fetchedAt: fetchedAt, generatedAt: cachedEntry.metadata?.generatedAt)
                    return CatalogFeed(content: cachedEntry.snapshot, origin: .live(fetchedAt: fetchedAt))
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
                return CatalogFeed(content: parsed.snapshot, origin: .live(fetchedAt: fetchedAt))
            } catch {
                lastError = error
            }
        }

        if let cachedEntry {
            return CatalogFeed(content: cachedEntry.snapshot, origin: .live(fetchedAt: cachedEntry.fetchedAt))
        }
        return CatalogFeed(content: Self.bundled, origin: .bundled(fallbackFrom: lastError))
    }

    /// The last live read kept at `cache`, dated when it was fetched. Nil when there is none, it no longer parses,
    /// or its timestamp exceeds the allowed future skew.
    public static func cached(at cache: URL, now: Date = Date(),
                              maxFutureSkew: TimeInterval = CatalogFreshness.defaultMaxFutureSkew)
        -> CatalogFeed<Snapshot>? {
        guard let entry = readCachedEntry(at: cache, now: now, maxFutureSkew: maxFutureSkew) else { return nil }
        return CatalogFeed(content: entry.snapshot, origin: .live(fetchedAt: entry.fetchedAt))
    }

    private static func readCachedEntry(at cache: URL, now: Date = Date(),
                                        maxFutureSkew: TimeInterval = CatalogFreshness.defaultMaxFutureSkew)
        -> (snapshot: Snapshot, fetchedAt: Date, metadata: CatalogCache.Metadata?)? {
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
        return (parsed.snapshot, entry.fetchedAt, entry.metadata)
    }

    static func parse(_ data: Data) throws(CatalogError) -> Snapshot {
        try parseWithMetadata(data).snapshot
    }

    static func parseWithMetadata(_ data: Data) throws(CatalogError) -> (snapshot: Snapshot, generatedAt: Date?) {
        let envelope: WireEnvelope
        do {
            envelope = try CatalogJSON.decoder.decode(WireEnvelope.self, from: data)
        } catch let error as CatalogError {
            throw error
        } catch {
            throw .malformed
        }
        let feed = envelope.feed
        guard let versionStart = EventTime.WallClock(feed.startTime),
              let versionEnd = EventTime.WallClock(feed.endTime),
              let versionWindow = EventWindow(start: .instant(versionStart.instant(atUTCOffset: globalUTCOffset)),
                                              end: .instant(versionEnd.instant(atUTCOffset: globalUTCOffset)))
        else { throw .malformed }
        let events = feed.activities.compactMap { event(from: $0, versionStart: versionStart) }
        guard !events.isEmpty else { throw .malformed }
        let snapshot = Snapshot(version: feed.version, versionName: feed.versionName, versionWindow: versionWindow,
                                versionCover: feed.cover.flatMap(CompanionURL.https),
                                events: events)
        return (snapshot, envelope.generatedAt)
    }

    private static func event(from activity: WireActivity, versionStart: EventTime.WallClock) -> GameEvent? {
        guard let startWall = EventTime.WallClock(activity.startTime),
              let endWall = EventTime.WallClock(activity.endTime),
              let window = EventWindow(start: eventTime(startWall, isStart: true, versionStart: versionStart),
                                       end: eventTime(endWall, isStart: false, versionStart: versionStart))
        else { return nil }
        let summary = activity.description ?? ""
        let resolvedKind = activity.kind.flatMap(Self.explicitKind)
            ?? activity.category.flatMap(Self.explicitKind)
            ?? kind(name: activity.name, summary: summary)
        return GameEvent(id: "\(activity.name)@\(startWall)", name: activity.name,
                         kind: resolvedKind, window: window,
                         rewards: rewards(in: summary), summary: summary,
                         cover: activity.cover.flatMap(CompanionURL.https))
    }

    private static func explicitKind(_ raw: String) -> EventKind? {
        switch raw {
        case "login": .login
        case "combat": .combat
        case "minigame": .minigame
        case "shop": .shop
        case "story": .story
        case "other": .other
        case "areaPatrol": .doubleDrop(.areaPatrol)
        case "combatSimulation": .doubleDrop(.combatSimulation)
        case "routineCleanup": .doubleDrop(.routineCleanup)
        default: nil
        }
    }

    // HoYoverse times tied to a version update ("after the update", "before the next update") are UTC+8;
    // the rest of the calendar is in each server's own time.
    private static let globalUTCOffset = 8 * 3600

    private static func eventTime(_ wall: EventTime.WallClock, isStart: Bool, versionStart: EventTime.WallClock)
        -> EventTime {
        let updateEndSecond = (versionStart.secondOfDay - 1 + 86_400) % 86_400
        let tiedToUpdate = isStart ? wall.day == versionStart.day : wall.secondOfDay == updateEndSecond
        return tiedToUpdate ? .instant(wall.instant(atUTCOffset: globalUTCOffset)) : .serverLocal(wall)
    }

    private static let doubleDropTargets: [(EventKind.DoubleDrop, String)] = [
        (.areaPatrol, "area patrol"), (.combatSimulation, "combat simulation"), (.routineCleanup, "routine cleanup"),
    ]

    private static let kindKeywords: [(EventKind, [String])] = [
        (.login, ["log in"]),
        (.shop, ["shop", "store", "exchange", "purchase", "discount"]),
        (.combat, ["challenge", "combat", "battle", "leaderboard"]),
        (.minigame, ["minigame", "mini-game", "tycoon"]),
        (.story, ["missions", "commissions", "story"]),
    ]

    static func kind(name: String, summary: String) -> EventKind {
        let text = "\(name) \(summary)".lowercased()
        if text.contains("doubled") || name.lowercased().contains("bounty:") {
            return doubleDropTargets.first { text.contains($0.1) }.map { .doubleDrop($0.0) } ?? .other
        }
        return kindKeywords.first { $0.1.contains(where: text.contains) }?.0 ?? .other
    }

    private static let filler: Set<String> = ["more", "more rewards", "other rewards", "rewards"]

    static func rewards(in summary: String) -> [String] {
        guard let verb = summary.range(of: #"\b(obtain|earn|receive)\s+"#, options: .regularExpression) else { return [] }
        let clause = summary[verb.upperBound...].replacingOccurrences(of: ",\"", with: "\",")
            .replacingOccurrences(of: ",”", with: "”,")
        return clauseItems(clause).compactMap { item in
            var text = item.trimmingCharacters(in: .whitespaces)
            for prefix in ["and ", "the ", "a ", "an "] where text.hasPrefix(prefix) {
                text.removeFirst(prefix.count)
            }
            if text.hasSuffix(" as rewards") { text.removeLast(" as rewards".count) }
            return text.isEmpty || filler.contains(text) ? nil : text
        }
    }

    private static func clauseItems(_ clause: String) -> [String] {
        let characters = Array(clause)
        var items: [String] = []
        var current = ""
        var quoted = false
        for (index, character) in characters.enumerated() {
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            if "\"“”".contains(character) { quoted.toggle() }
            if !quoted, ".!".contains(character), next == nil || startsSentence(characters, at: index + 1) { break }
            if !quoted, character == ",", next?.isWhitespace == true {
                items.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        return items + [current]
    }

    private static func startsSentence(_ characters: [Character], at index: Int) -> Bool {
        guard index < characters.count, characters[index].isWhitespace else { return false }
        let rest = characters[index...].drop(while: \.isWhitespace)
        return rest.first.map { $0.isUppercase || "\"“".contains($0) } ?? true
    }
}

private struct WireEnvelope: Decodable {
    let generatedAt: Date?
    let feed: WireFeed

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, generatedAt, payload
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion),
           schemaVersion != PublicEventsFeedClient.schemaVersion {
            throw CatalogError.unsupportedSchema(schemaVersion)
        }
        generatedAt = try c.decodeIfPresent(Date.self, forKey: .generatedAt)
        if c.contains(.payload), try !c.decodeNil(forKey: .payload) {
            feed = try c.decode(WireFeed.self, forKey: .payload)
        } else {
            feed = try WireFeed(from: decoder)
        }
    }
}

private struct WireFeed: Decodable {
    let version: String
    let versionName: String
    let startTime: String
    let endTime: String
    let cover: String?
    let activities: [WireActivity]

    private enum CodingKeys: String, CodingKey {
        case version, versionName, startTime, endTime, cover, activities
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(String.self, forKey: .version)
        versionName = try c.decode(String.self, forKey: .versionName)
        startTime = try c.decode(String.self, forKey: .startTime)
        endTime = try c.decode(String.self, forKey: .endTime)
        cover = try c.decodeIfPresent(String.self, forKey: .cover)
        guard c.contains(.activities) else {
            throw DecodingError.keyNotFound(CodingKeys.activities,
                                            .init(codingPath: decoder.codingPath, debugDescription: "Missing activities"))
        }
        activities = try c.lossyArray(WireActivity.self, forKey: .activities)
    }
}

private struct WireActivity: Decodable {
    let name: String
    let description: String?
    let startTime: String
    let endTime: String
    let cover: String?
    let kind: String?
    let category: String?
}
