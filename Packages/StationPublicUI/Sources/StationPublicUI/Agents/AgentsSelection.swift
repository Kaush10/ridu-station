import StationCore

struct AgentsSelection: Hashable {
    private(set) var agents: [AgentID] = []

    init(_ agents: [AgentID] = []) {
        for agent in agents where !contains(agent) { toggle(agent) }
    }

    func contains(_ agent: AgentID) -> Bool { agents.contains(agent) }

    func leavesOut(_ agent: AgentID) -> Bool { !agents.isEmpty && !contains(agent) }

    var canCompare: Bool { agents.count >= 2 }

    mutating func toggle(_ agent: AgentID) {
        if let index = agents.firstIndex(of: agent) {
            agents.remove(at: index)
        } else if agents.count < AgentsFormat.compareLimit {
            agents.append(agent)
        }
    }
}
