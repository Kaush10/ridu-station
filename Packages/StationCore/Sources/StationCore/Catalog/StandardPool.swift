import Foundation

/// The standard S-rank agents and W-Engines. A limited channel's S-rank that is one of these lost its 50/50.
public struct StandardPool: Hashable, Codable, Sendable {
    public let agents: [AgentID]
    public let wEngines: [Int]

    public init(agents: [AgentID], wEngines: [Int]) {
        self.agents = agents
        self.wEngines = wEngines
    }

    public static let none = StandardPool(agents: [], wEngines: [])

    public var itemIDs: Set<Int> { Set(agents.map(\.rawValue) + wEngines) }
}

extension StandardPool {
    private enum CodingKeys: String, CodingKey { case agents, wEngines }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(agents: try c.decodeIfPresent([AgentID].self, forKey: .agents) ?? [],
                  wEngines: try c.decodeIfPresent([Int].self, forKey: .wEngines) ?? [])
    }
}
