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

public struct AgentBuildProfiles: Hashable, Sendable {
    public static let standard = AgentBuildProfiles(GradingRoster.profiles)

    fileprivate let byAgent: [AgentID: AgentBuildProfile]

    public init(_ byAgent: [AgentID: AgentBuildProfile]) {
        self.byAgent = byAgent
    }

    init(overrides: [AgentID: AgentBuildProfileOverride], agents: [CatalogAgent]) {
        var profiles = Self.standard.byAgent
        for agent in agents {
            guard let row = overrides[agent.id] else { continue }
            let base = Self.standard.profile(for: agent.id, specialty: agent.specialty, attribute: agent.attribute)
            if let profile = row.profile(over: base, specialty: agent.specialty) {
                profiles[agent.id] = profile
            }
        }
        self.init(profiles)
    }

    public var agentIDs: Set<AgentID> { Set(byAgent.keys) }

    public subscript(agentID: AgentID) -> AgentBuildProfile? { byAgent[agentID] }

    public func profile(for agentID: AgentID, specialty: Specialty?, attribute: Attribute? = nil) -> AgentBuildProfile? {
        byAgent[agentID] ?? specialty.flatMap { Self.fallback(for: $0, attribute: attribute) }
    }

    func profile(for agentID: AgentID, roster: AgentRoster, catalog: PublicCatalog) -> AgentBuildProfile? {
        let owned = roster.agents?.value.first { $0.id == agentID }
        let known = catalog.agent(agentID)
        return profile(for: agentID, specialty: owned?.specialty ?? known?.specialty,
                       attribute: known?.attribute ?? owned?.attribute)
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
        let hasSetOverrides = !(buildOverrides?.isEmpty ?? true)
        guard hasSetOverrides || !buildProfileOverrides.isEmpty else { return .standard }
        return cachedBuildProfiles {
            let standard = AgentBuildProfiles.standard
            var profiles = standard.byAgent
            if let buildOverrides {
                for (id, override) in buildOverrides {
                    guard let agent = agent(id),
                          var profile = override.profileAgentID.flatMap({ standard[$0] })
                            ?? standard.profile(for: id, specialty: agent.specialty, attribute: agent.attribute)
                    else { continue }
                    if let sets = override.preferredFourPiece { profile.preferredFourPiece = sets }
                    if let sets = override.preferredTwoPiece { profile.preferredTwoPiece = sets }
                    profiles[id] = profile
                }
            }
            for agent in agents {
                guard let row = buildProfileOverrides[agent.id] else { continue }
                let base = profiles[agent.id]
                    ?? standard.profile(for: agent.id, specialty: agent.specialty, attribute: agent.attribute)
                if let profile = row.profile(over: base, specialty: agent.specialty) {
                    profiles[agent.id] = profile
                }
            }
            return AgentBuildProfiles(profiles)
        }
    }
}
