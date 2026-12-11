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
    private let url: URL

    public init(session: URLSession, now: @escaping @Sendable () -> Date = { Date() }, url: URL = feedURL) {
        self.session = session
        self.now = now
        self.url = url
    }

    /// The live feed, or the bundled one when it can't be read. A live read is also kept at `cache`, so the next
    /// launch can draw from it before the network answers.
    public func fetch(caching cache: URL? = nil) async -> CatalogFeed<Snapshot> {
        do throws(CatalogError) {
            let data = try await CatalogHTTP.get(URLRequest(url: url), session: session)
            let feed = CatalogFeed(content: try Self.parse(data), origin: .live(fetchedAt: now()))
            if let cache { CatalogCache.keep(data, at: cache) }
            return feed
        } catch {
            return CatalogFeed(content: Self.bundled, origin: .bundled(fallbackFrom: error))
        }
    }

    /// The last live read kept at `cache`, dated when it was fetched. Nil when there is none or it no longer parses.
    public static func cached(at cache: URL) -> CatalogFeed<Snapshot>? {
        guard let (data, fetchedAt) = CatalogCache.read(cache), let snapshot = try? parse(data) else { return nil }
        return CatalogFeed(content: snapshot, origin: .live(fetchedAt: fetchedAt))
    }

    static func parse(_ data: Data) throws(CatalogError) -> Snapshot {
        guard let feed = try? JSONDecoder().decode(WireFeed.self, from: data),
              let versionStart = EventTime.WallClock(feed.startTime),
              let versionEnd = EventTime.WallClock(feed.endTime),
              let versionWindow = EventWindow(start: .instant(versionStart.instant(atUTCOffset: globalUTCOffset)),
                                              end: .instant(versionEnd.instant(atUTCOffset: globalUTCOffset)))
        else { throw .malformed }
        let events = feed.activities.compactMap { event(from: $0, versionStart: versionStart) }
        guard !events.isEmpty else { throw .malformed }
        return Snapshot(version: feed.version, versionName: feed.versionName, versionWindow: versionWindow,
                        versionCover: feed.cover.flatMap(CompanionURL.https),
                        events: events)
    }

    private static func event(from activity: WireActivity, versionStart: EventTime.WallClock) -> GameEvent? {
        guard let startWall = EventTime.WallClock(activity.startTime),
              let endWall = EventTime.WallClock(activity.endTime),
              let window = EventWindow(start: eventTime(startWall, isStart: true, versionStart: versionStart),
                                       end: eventTime(endWall, isStart: false, versionStart: versionStart))
        else { return nil }
        let summary = activity.description ?? ""
        return GameEvent(id: "\(activity.name)@\(startWall)", name: activity.name,
                         kind: kind(name: activity.name, summary: summary), window: window,
                         rewards: rewards(in: summary), summary: summary,
                         cover: activity.cover.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil })
    }

    // HoYoverse times tied to a version update ("after the update", "before the next update") are UTC+8;
    // the rest of the calendar is in each server's own time.
    private static let globalUTCOffset = 8 * 3600

    private static func eventTime(_ wall: EventTime.WallClock, isStart: Bool, versionStart: EventTime.WallClock)
        -> EventTime {
        let tiedToUpdate = isStart ? wall.day == versionStart.day : wall.secondOfDay == versionStart.secondOfDay - 1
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

private struct WireFeed: Decodable {
    let version: String
    let versionName: String
    let startTime: String
    let endTime: String
    let cover: String?
    let activities: [WireActivity]
}

private struct WireActivity: Decodable {
    let name: String
    let description: String?
    let startTime: String
    let endTime: String
    let cover: String?
}
