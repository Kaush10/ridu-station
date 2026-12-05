import Foundation

public struct CatalogEndgame: Hashable, Codable, Sendable {
    public struct Boss: Hashable, Codable, Sendable {
        public let name: String
        public let shortName: String?
        public let weaknesses: [Attribute]

        public init(name: String, shortName: String? = nil, weaknesses: [Attribute]) {
            self.name = name
            self.shortName = shortName
            self.weaknesses = weaknesses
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

    public init(bosses: [Boss], assaultLineups: [AssaultLineup], shiyuWindows: [Window]) {
        self.bosses = bosses
        self.assaultLineups = assaultLineups.sorted { $0.opens < $1.opens }
        self.shiyuWindows = shiyuWindows.sorted { $0.opens < $1.opens }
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

    public func boss(named name: String) -> Boss? {
        bosses.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    public func assaultLineup(opening opens: Date) -> AssaultLineup? {
        assaultLineups.first { $0.opens == opens }
    }

    public func nextAssaultLineup(after now: Date) -> AssaultLineup? {
        assaultLineups.first { $0.opens > now }
    }
}
