import Foundation

public struct CatalogBuildOverride: Hashable, Codable, Sendable {
    public let profileAgentID: AgentID?
    public let preferredFourPiece: Set<Int>?
    public let preferredTwoPiece: Set<Int>?

    public init(profileAgentID: AgentID? = nil, preferredFourPiece: Set<Int>? = nil, preferredTwoPiece: Set<Int>? = nil) {
        self.profileAgentID = profileAgentID
        self.preferredFourPiece = preferredFourPiece
        self.preferredTwoPiece = preferredTwoPiece
    }
}

public struct AgentBuildProfiles: Sendable {
    public static let standard = AgentBuildProfiles(GradingRoster.profiles)

    fileprivate let byAgent: [AgentID: AgentBuildProfile]

    public init(_ byAgent: [AgentID: AgentBuildProfile]) {
        self.byAgent = byAgent
    }

    public var agentIDs: Set<AgentID> { Set(byAgent.keys) }

    public subscript(agentID: AgentID) -> AgentBuildProfile? { byAgent[agentID] }

    public func profile(for agentID: AgentID, specialty: Specialty?, attribute: Attribute? = nil) -> AgentBuildProfile? {
        byAgent[agentID] ?? specialty.flatMap { Self.fallback(for: $0, attribute: attribute) }
    }

    public static func fallback(for specialty: Specialty, attribute: Attribute?) -> AgentBuildProfile? {
        let elements = GradingRecipe.elements(for: attribute)
        switch specialty {
        case .attack: return GradingRecipe.critDPS(elements).profile
        case .anomaly: return GradingRecipe.anomaly(elements).profile
        case .rupture: return GradingRecipe.rupture(elements).profile
        case .stun: return GradingRecipe.stun(elements).profile
        default: return nil
        }
    }
}

extension PublicCatalog {
    public var buildProfiles: AgentBuildProfiles {
        guard let buildOverrides else { return .standard }
        let standard = AgentBuildProfiles.standard
        var profiles = standard.byAgent
        for (id, override) in buildOverrides {
            guard let agent = agent(id),
                  var profile = override.profileAgentID.flatMap({ standard[$0] })
                    ?? standard.profile(for: id, specialty: agent.specialty, attribute: agent.attribute)
            else { continue }
            if let sets = override.preferredFourPiece { profile.preferredFourPiece = sets }
            if let sets = override.preferredTwoPiece { profile.preferredTwoPiece = sets }
            profiles[id] = profile
        }
        return AgentBuildProfiles(profiles)
    }
}
