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

        private enum CodingKeys: String, CodingKey {
            case name, shortName, weaknesses, aliases, portraitURL
        }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            shortName = try? c.decodeIfPresent(String.self, forKey: .shortName)
            weaknesses = try c.decodeIfPresent([Attribute].self, forKey: .weaknesses) ?? []
            aliases = try? c.decodeIfPresent([String].self, forKey: .aliases)
            portraitURL = try? c.decodeIfPresent(URL.self, forKey: .portraitURL)
        }

        private static let posixLocale = Locale(identifier: "en_US_POSIX")

        static func key(_ name: String) -> String {
            if let fast = name.utf8.withContiguousStorageIfAvailable({ buf -> String? in
                guard let ptr = buf.baseAddress else { return "" }
                let n = buf.count
                var i = 0
                while i < n {
                    if ptr[i] >= 0x80 { return nil }
                    i &+= 1
                }
                if n == 0 { return "" }
                let maxCap = n &* 2 &+ 1
                return String(unsafeUninitializedCapacity: maxCap) { dst in
                    guard let out = dst.baseAddress else { return 0 }
                    var outCount = 0
                    var pendingSpace = false
                    var k = 0
                    while k < n {
                        let raw = ptr[k]
                        if raw == 0x2D {
                            if outCount > 0 { out[outCount] = 0x20; outCount &+= 1 }
                            out[outCount] = 0x2D; outCount &+= 1
                            pendingSpace = true
                        } else if raw == 0x5F || raw == 0x20 || raw == 0x09 || raw == 0x0A || raw == 0x0D || raw == 0x0B || raw == 0x0C {
                            if outCount > 0 { pendingSpace = true }
                        } else {
                            if pendingSpace {
                                out[outCount] = 0x20; outCount &+= 1
                                pendingSpace = false
                            }
                            out[outCount] = (raw >= 0x41 && raw <= 0x5A) ? (raw &+ 32) : raw
                            outCount &+= 1
                        }
                        k &+= 1
                    }
                    return outCount
                }
            }), let result = fast {
                return result
            }

            let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                      locale: posixLocale)
            var result = ""
            result.reserveCapacity(folded.utf8.count + 4)
            var pendingSpace = false
            for scalar in folded.unicodeScalars {
                switch scalar.value {
                case 0x2D, 0x2010, 0x2011, 0x2012, 0x2013, 0x2014, 0x2212: // - ‐ ‑ ‒ – — −
                    if !result.isEmpty { result.append(" ") }
                    result.append("-")
                    pendingSpace = true
                case 0x5F: // '_'
                    if !result.isEmpty { pendingSpace = true }
                default:
                    if Character(scalar).isWhitespace {
                        if !result.isEmpty { pendingSpace = true }
                    } else {
                        if pendingSpace {
                            result.append(" ")
                            pendingSpace = false
                        }
                        result.unicodeScalars.append(scalar)
                    }
                }
            }
            return result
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
    private let bossesByKey: [String: Boss]
    let bossKeys: [String]
    let bossIsMasked: [Bool]
    let canonicalKeyByName: [String: String]
    let canonicalBossByKey: [String: Boss]
    let sanitizedPortraitURLs: [URL?]

    @inline(__always)
    static func containsTripleQuestionMark(_ text: String) -> Bool {
        var streak = 0
        for byte in text.utf8 {
            if byte == 0x3F { // '?'
                streak &+= 1
                if streak == 3 { return true }
            } else {
                streak = 0
            }
        }
        return false
    }

    public init(bosses: [Boss], assaultLineups: [AssaultLineup], shiyuWindows: [Window]) {
        self.bosses = bosses
        self.assaultLineups = assaultLineups.count > 1 ? assaultLineups.sorted { $0.opens < $1.opens } : assaultLineups
        self.shiyuWindows = shiyuWindows.count > 1 ? shiyuWindows.sorted { $0.opens < $1.opens } : shiyuWindows
        var byKey = Dictionary<String, Boss>(minimumCapacity: bosses.count * 2)
        // Aliases and shortNames first (first match wins), then canonical names override (first match wins).
        for boss in bosses {
            if let shortName = boss.shortName {
                let k = Boss.key(shortName)
                if byKey[k] == nil { byKey[k] = boss }
            }
            if let aliases = boss.aliases {
                for alias in aliases {
                    let k = Boss.key(alias)
                    if byKey[k] == nil { byKey[k] = boss }
                }
            }
        }
        var keys: [String] = []
        keys.reserveCapacity(bosses.count)
        var masked: [Bool] = []
        masked.reserveCapacity(bosses.count)
        var byName = Dictionary<String, String>(minimumCapacity: bosses.count)
        var canonicalMap = Dictionary<String, Boss>(minimumCapacity: bosses.count)
        var portraits: [URL?] = []
        portraits.reserveCapacity(bosses.count)
        for boss in bosses {
            let k = Boss.key(boss.name)
            keys.append(k)
            masked.append(Self.containsTripleQuestionMark(k))
            byName[boss.name] = k
            if canonicalMap[k] == nil {
                canonicalMap[k] = boss
                byKey[k] = boss
            }
            portraits.append(boss.portraitURL.flatMap(CompanionURL.https))
        }
        bossesByKey = byKey
        bossKeys = keys
        bossIsMasked = masked
        canonicalKeyByName = byName
        canonicalBossByKey = canonicalMap
        sanitizedPortraitURLs = portraits
    }

    public static func == (lhs: CatalogEndgame, rhs: CatalogEndgame) -> Bool {
        lhs.bosses == rhs.bosses && lhs.assaultLineups == rhs.assaultLineups && lhs.shiyuWindows == rhs.shiyuWindows
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(bosses)
        hasher.combine(assaultLineups)
        hasher.combine(shiyuWindows)
    }

    private enum CodingKeys: String, CodingKey {
        case bosses, assaultLineups, shiyuWindows
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(bosses: try container.lossyArray(Boss.self, forKey: .bosses),
                  assaultLineups: try container.lossyArray(AssaultLineup.self, forKey: .assaultLineups),
                  shiyuWindows: try container.lossyArray(Window.self, forKey: .shiyuWindows))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(bosses, forKey: .bosses)
        try container.encode(assaultLineups, forKey: .assaultLineups)
        try container.encode(shiyuWindows, forKey: .shiyuWindows)
    }

    public func boss(named name: String) -> Boss? {
        let key = Boss.key(name)
        guard let entry = bossesByKey[key] else { return nil }
        guard Self.containsTripleQuestionMark(key) else { return entry }
        return Boss(name: name, weaknesses: entry.weaknesses)
    }

    func boss(forKey key: String) -> Boss? {
        bossesByKey[key]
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
