import Foundation

public struct PullRecommendation: Hashable, Codable, Sendable {
    public enum Lift: String, Codable, Sendable {
        case opensMatchups, improvesTeams, fillsGap, overlap, awaitingProfile
    }

    public enum Gap: Hashable, Codable, Sendable {
        case carryAttribute(Attribute)
        case archetype(AgentCombatProfile.Archetype)
        case role(AgentCombatProfile.Role)

        public var rationale: String {
            switch self {
            case let .carryAttribute(attribute): "Adds \(attribute.rawValue) damage coverage."
            case let .archetype(archetype):
                switch archetype {
                case .stunBurst: "Adds a stun burst damage option."
                case .aftershock: "Adds an Aftershock damage option."
                default: "Adds damage coverage for \(archetype.rawValue.capitalized) teams."
                }
            case .role(.carry): "Gives the roster a primary damage dealer."
            case .role(.subCarry): "Adds a secondary damage dealer."
            case .role(.support): "Fills the open support role."
            case .role(.stunner): "Fills the open stunner role."
            case .role(.defense): "Fills the open defense role."
            case .role(.unknown): "The agent’s role is unknown."
            }
        }
    }

    public let agentID: AgentID
    public let gapsFilled: [Gap]
    public let openedMatchups: [String]
    public let improvedMatchups: [String]
    public let hasCombatProfile: Bool

    public var lift: Lift {
        if !openedMatchups.isEmpty { return .opensMatchups }
        if !improvedMatchups.isEmpty { return .improvesTeams }
        if !gapsFilled.isEmpty { return .fillsGap }
        return hasCombatProfile ? .overlap : .awaitingProfile
    }

    public var rationale: String {
        var reasons: [String] = []
        if let boss = openedMatchups.first {
            reasons.append("You can field a full team against \(boss).")
        } else if let boss = improvedMatchups.first {
            reasons.append("Raises your best team grade against \(boss).")
        }
        if let gap = gapsFilled.first { reasons.append(gap.rationale) }
        if !hasCombatProfile { reasons.append("Boss matchups need a combat profile for this agent.") }
        return reasons.isEmpty ? "Your roster already covers these roles and team grades." : reasons.joined(separator: " ")
    }

    static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
        let left = (lhs.openedMatchups.count, lhs.improvedMatchups.count, lhs.gapsFilled.count, lhs.hasCombatProfile ? 1 : 0)
        let right = (rhs.openedMatchups.count, rhs.improvedMatchups.count, rhs.gapsFilled.count, rhs.hasCombatProfile ? 1 : 0)
        return left == right ? lhs.agentID < rhs.agentID : left > right
    }
}
