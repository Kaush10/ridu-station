import Foundation

public struct AgentBuildProfiles: Hashable, Sendable {
    public static let standard = AgentBuildProfiles(GradingRoster.profiles)

    private let byAgent: [AgentID: AgentBuildProfile]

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
