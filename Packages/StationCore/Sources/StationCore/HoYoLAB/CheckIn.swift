import Foundation

public struct CheckIn: Hashable, Sendable {
    public struct Reward: Hashable, Codable, Sendable {
        public let name: String
        public let count: Int

        public init(name: String, count: Int) {
            self.name = name
            self.count = count
        }
    }

    public enum SignOutcome: Hashable, Sendable {
        case signed
        case alreadySigned
    }

    public let signedToday: Bool
    public let totalDays: Int
    public let rewards: [Reward]

    public init(signedToday: Bool, totalDays: Int, rewards: [Reward]) {
        self.signedToday = signedToday
        self.totalDays = totalDays
        self.rewards = rewards
    }

    public var todaysReward: Reward? {
        guard totalDays >= 0 else { return nil }
        let index = signedToday ? totalDays - 1 : totalDays
        return rewards.indices.contains(index) ? rewards[index] : nil
    }
}
