import Foundation

public struct CheckIn: Hashable, Sendable {
    public struct Reward: Hashable, Codable, Sendable {
        public let name: String
        public let count: Int
        public let icon: URL?

        public init(name: String, count: Int, icon: URL? = nil) {
            self.name = name
            self.count = count
            self.icon = icon.flatMap { HoYoWikiArtwork.isCDN($0) ? $0 : nil }
        }
    }

    public enum SignOutcome: Hashable, Sendable {
        case signed
        case alreadySigned
    }

    public let signedToday: Bool
    public let totalDays: Int
    public let rewards: [Reward]
    /// Last reachable reward number when the monthly calendar rules out make-up check-ins.
    public let lastReachableDay: Int?

    public init(signedToday: Bool, totalDays: Int, rewards: [Reward], lastReachableDay: Int? = nil) {
        self.signedToday = signedToday
        self.totalDays = totalDays
        self.rewards = rewards
        self.lastReachableDay = lastReachableDay
    }

    public var todaysReward: Reward? {
        guard totalDays >= 0 else { return nil }
        let index = signedToday ? totalDays - 1 : totalDays
        return rewards.indices.contains(index) ? rewards[index] : nil
    }
}
