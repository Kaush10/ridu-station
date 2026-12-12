import Foundation

public struct CatalogEndgame: Hashable, Codable, Sendable {
    public struct Boss: Hashable, Codable, Sendable {
        public let name: String
        public let shortName: String?
        public let weaknesses: [Attribute]
        public let aliases: [String]?
        public let portraitURL: URL?

        public init(name: String, shortName: String? = nil, weaknesses: [Attribute],
                    aliases: [String]? = nil, portraitURL: URL? = nil) {
            self.name = name
            self.shortName = shortName
            self.weaknesses = weaknesses
            self.aliases = aliases
            self.portraitURL = portraitURL
        }

        static func key(_ name: String) -> String {
            name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                         locale: Locale(identifier: "en_US_POSIX"))
                .replacingOccurrences(of: #"\s*[-‐‑‒–—−]\s*"#, with: " - ", options: .regularExpression)
                .replacingOccurrences(of: "_", with: " ")
                .split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
        }
    }

    public struct AssaultLineup: Hashable, Codable, Sendable {
        public let opens: Date
        public let closes: Date
        public let bosses: [String]

        public init(opens: Date, closes: Date, bosses: [String]) {
            self.opens = opens
            self.closes = closes
            self.bosses = bosses
        }
    }

    public struct Window: Hashable, Codable, Sendable {
        public let opens: Date
        public let closes: Date

        public init(opens: Date, closes: Date) {
            self.opens = opens
            self.closes = closes
        }
    }

    public static let none = CatalogEndgame(bosses: [], assaultLineups: [], shiyuWindows: [])

    public let bosses: [Boss]
    public let assaultLineups: [AssaultLineup]
    public let shiyuWindows: [Window]
    private let bossByKey: [String: Boss]

    public init(bosses: [Boss], assaultLineups: [AssaultLineup], shiyuWindows: [Window]) {
        self.bosses = bosses
        self.assaultLineups = assaultLineups.sorted { $0.opens < $1.opens }
        self.shiyuWindows = shiyuWindows.sorted { $0.opens < $1.opens }

        var bossByKey = Dictionary(bosses.map { (Boss.key($0.name), $0) }, uniquingKeysWith: { first, _ in first })
        for boss in bosses {
            let alternatives = (boss.shortName.map { [$0] } ?? []) + (boss.aliases ?? [])
            for name in alternatives {
                let key = Boss.key(name)
                if bossByKey[key] == nil { bossByKey[key] = boss }
            }
        }
        self.bossByKey = bossByKey
    }

    private enum CodingKeys: String, CodingKey {
        case bosses, assaultLineups, shiyuWindows
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(bosses: try container.decodeIfPresent([Boss].self, forKey: .bosses) ?? [],
                  assaultLineups: try container.decodeIfPresent([AssaultLineup].self, forKey: .assaultLineups) ?? [],
                  shiyuWindows: try container.decodeIfPresent([Window].self, forKey: .shiyuWindows) ?? [])
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.bosses == rhs.bosses && lhs.assaultLineups == rhs.assaultLineups && lhs.shiyuWindows == rhs.shiyuWindows
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(bosses)
        hasher.combine(assaultLineups)
        hasher.combine(shiyuWindows)
    }

    public func boss(named name: String) -> Boss? {
        bossByKey[Boss.key(name)]
    }

    public func assaultLineup(opening opens: Date) -> AssaultLineup? {
        assaultLineups.first { $0.opens == opens }
    }

    public func assaultLineup(at now: Date) -> AssaultLineup? {
        assaultLineups.first { $0.opens <= now && now < $0.closes }
    }

    public func nextAssaultLineup(after now: Date) -> AssaultLineup? {
        assaultLineups.first { $0.opens > now }
    }

    /// Friday 2026-11-27 04:00 server-local anchor for ZZZ's bi-weekly Shiyu Defense Critical Node cadence.
    public static let shiyuAnchorDay = GameDay(year: 2026, month: 11, day: 27)!
    public static let shiyuCycleDays = 14

    /// The Shiyu Defense cycle window containing `now` on `region`: prefers explicit catalog windows,
    /// falling back to the deterministic bi-weekly Friday 04:00 server-time cadence.
    public func shiyuWindow(at now: Date, on region: ServerRegion) -> Window {
        if let explicit = shiyuWindows.first(where: { $0.opens <= now && now < $0.closes }) {
            return explicit
        }
        return Self.scheduledShiyuWindow(at: now, on: region)
    }

    public static func scheduledShiyuWindow(at now: Date, on region: ServerRegion) -> Window {
        let clock = region.clock
        let day = clock.day(containing: now)
        let span = shiyuCycleDays
        let offset = ((day.index - shiyuAnchorDay.index) % span + span) % span
        let startDay = day.adding(days: -offset)
        let opens = clock.start(of: startDay)
        let closes = clock.start(of: startDay.adding(days: span)).addingTimeInterval(-1)
        return Window(opens: opens, closes: closes)
    }
}
