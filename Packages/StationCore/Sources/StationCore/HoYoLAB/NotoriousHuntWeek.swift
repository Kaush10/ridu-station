import Foundation

public struct NotoriousHuntWeek: Hashable, Sendable {
    public static let weeklyRewardedClears = 3

    public let week: GameWeek
    public let clears: Int

    public init?(week: GameWeek, clears: Int) {
        guard (0...Self.weeklyRewardedClears).contains(clears) else { return nil }
        self.week = week
        self.clears = clears
    }

    public static func fresh(at now: Date, clock: GameClock) -> NotoriousHuntWeek {
        NotoriousHuntWeek(week: clock.week(containing: now), counting: 0)
    }

    public func rolled(to now: Date, clock: GameClock) -> NotoriousHuntWeek {
        let current = clock.week(containing: now)
        return current == week ? self : NotoriousHuntWeek(week: current, counting: 0)
    }

    public func confirmingClear(at now: Date, clock: GameClock) -> NotoriousHuntWeek {
        let current = rolled(to: now, clock: clock)
        return NotoriousHuntWeek(week: current.week, counting: min(current.clears + 1, Self.weeklyRewardedClears))
    }

    public func undoingClear(at now: Date, clock: GameClock) -> NotoriousHuntWeek {
        let current = rolled(to: now, clock: clock)
        return NotoriousHuntWeek(week: current.week, counting: max(current.clears - 1, 0))
    }

    private init(week: GameWeek, counting clears: Int) {
        self.week = week
        self.clears = clears
    }
}

extension NotoriousHuntWeek: Codable {
    private enum CodingKeys: String, CodingKey { case week, clears }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let hunt = NotoriousHuntWeek(week: try c.decode(GameWeek.self, forKey: .week),
                                           clears: try c.decode(Int.self, forKey: .clears))
        else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Clears out of range")) }
        self = hunt
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(week, forKey: .week)
        try c.encode(clears, forKey: .clears)
    }
}
