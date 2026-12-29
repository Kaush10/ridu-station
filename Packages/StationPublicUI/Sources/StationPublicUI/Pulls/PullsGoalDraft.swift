import StationCore
import SwiftUI

/// A single edit can expand into several independently ordered pulls.
struct PullsGoalDraft {
    enum Kind: String, CaseIterable {
        case agent = "Agent", both = "Both", engine = "W-Engine"
    }

    var kind = Kind.agent
    var agent: AgentID?
    var label: String?
    var agentCopies = 1
    var engineCopies = 1
    var priority = PullOrderPreset.engineFirst
    private(set) var source: [PullGoal] = []
    private var other: [PullGoal] = []

    init(queue: [PullGoal] = [], editing goal: PullGoal? = nil, completed: [PullGoal] = []) {
        if let goal {
            source = queue.copies(for: goal)
            agent = goal.namedTarget?.agent
            label = goal.genericName
            let agents = source.filter { $0.channel == .exclusive }
            let engines = source.filter { $0.channel == .wEngine }
            kind = agents.isEmpty ? .engine : engines.isEmpty ? .agent : .both
            agentCopies = max(1, agents.count)
            engineCopies = max(1, engines.count)
            priority = sourcePriority
        }
        let ids = Set(source.map(\.id))
        other = completed + queue.filter { !ids.contains($0.id) }
    }

    private func start(_ channel: SignalChannel) -> Int {
        let initial = channel == .exclusive ? 0 : 1
        if let agent {
            let previous = other.compactMap(\.namedTarget).filter { $0.agent == agent && $0.channel == channel }
            let first = source.compactMap(\.namedTarget).filter { $0.agent == agent && $0.channel == channel }
            return max(first.map(\.level).min() ?? initial, (previous.map(\.level).max() ?? initial - 1) + 1)
        }
        if channel == .exclusive, let first = source.first(where: { $0.channel == channel }),
           case .generic(_, _, true) = first.kind { return 1 }
        return initial
    }

    var maxAgents: Int { max(0, PullTarget.mindscapes.upperBound + 1 - start(.exclusive)) }
    var maxEngines: Int { max(0, PullTarget.refinements.upperBound + 1 - start(.wEngine)) }
    var agents: Int { kind == .engine ? 0 : agentCopies }
    var engines: Int { kind == .agent ? 0 : engineCopies }
    var count: Int { agents + engines }
    var valid: Bool {
        (kind == .engine || (agentCopies > 0 && agentCopies <= maxAgents))
            && (kind == .agent || (engineCopies > 0 && engineCopies <= maxEngines))
    }
    var lastAgent: String { "M\(start(.exclusive) + agentCopies - 1)" }
    var lastEngine: String { "W\(start(.wEngine) + engineCopies - 1)" }
    var summary: String {
        let levels = [agents > 0 ? lastAgent : nil, engines > 0 ? lastEngine : nil].compactMap { $0 }
        return "\(count) \(count == 1 ? "copy" : "copies") · \(levels.joined(separator: " + "))"
    }

    mutating func choose(_ id: AgentID?) {
        agent = id
        label = nil
    }

    private var sourcePriority: PullOrderPreset {
        source.dropFirst().first?.channel == .exclusive ? .mindscapesFirst : .engineFirst
    }

    var levels: [PullTarget.Copy] {
        guard valid else { return [] }
        if !source.isEmpty, agent == source.first?.namedTarget?.agent, priority == sourcePriority,
           agents == source.filter({ $0.channel == .exclusive }).count, count == source.count {
            var nextAgent = start(.exclusive)
            var nextEngine = start(.wEngine)
            return source.map { goal in
                if let target = goal.namedTarget { return target.copy }
                if goal.channel == .exclusive {
                    defer { nextAgent += 1 }
                    return .mindscape(nextAgent)
                }
                defer { nextEngine += 1 }
                return .wEngine(refinement: nextEngine)
            }
        }
        var copies = (0..<agents).map { PullTarget.Copy.mindscape(start(.exclusive) + $0) }
        copies += (0..<engines).map { PullTarget.Copy.wEngine(refinement: start(.wEngine) + $0) }
        if priority == .engineFirst, agents > 1, engines > 0 {
            let firstEngine = copies.remove(at: agents)
            copies.insert(firstEngine, at: 1)
        }
        return copies
    }

    var goalKinds: [PullGoal.Kind] {
        levels.map { copy in
            if let agent, let target = PullTarget(agent: agent, copy: copy) {
                return .named(target)
            }
            switch copy {
            case .mindscape(let level):
                return .generic(channel: .exclusive, label: label, isDuplicate: level > 0)
            case .wEngine:
                return .generic(channel: .wEngine, label: label.map { "\($0)'s W-Engine" }, isDuplicate: false)
            }
        }
    }

    func makeGoals() -> [PullGoal] {
        var originals = source
        return levels.map { copy in
            let goal: PullGoal
            if let agent, let target = PullTarget(agent: agent, copy: copy) {
                goal = .named(target)
            } else {
                switch copy {
                case .mindscape(let level):
                    goal = .generic(channel: .exclusive, label: label, isDuplicate: level > 0)
                case .wEngine:
                    goal = .generic(channel: .wEngine, label: label.map { "\($0)'s W-Engine" })
                }
            }
            guard let index = originals.firstIndex(where: { $0.kind == goal.kind }) else { return goal }
            return originals.remove(at: index)
        }
    }

    /// Preserve other rows' positions, including any manually interleaved copies.
    func applying(to queue: [PullGoal]) -> [PullGoal] {
        guard valid else { return queue }
        let ids = Set(source.map(\.id))
        var replacement = makeGoals()[...]
        var result: [PullGoal] = []
        for goal in queue {
            if ids.contains(goal.id) {
                if let copy = replacement.popFirst() { result.append(copy) }
                if goal.id == source.last?.id { result += replacement }
            } else {
                result.append(goal)
            }
        }
        if source.isEmpty { result += replacement }
        return result
    }
}

extension PullTarget {
    fileprivate var level: Int {
        switch copy {
        case .mindscape(let value), .wEngine(let value): value
        }
    }
}

extension PullGoal {
    fileprivate var genericName: String? {
        guard case .generic(let channel, let label?, _) = kind else { return nil }
        let suffix = "'s W-Engine"
        return channel == .wEngine && label.hasSuffix(suffix) ? String(label.dropLast(suffix.count)) : label
    }
}

extension Array where Element == PullGoal {
    func copies(for goal: PullGoal) -> [PullGoal] {
        if let agent = goal.namedTarget?.agent { return filter { $0.namedTarget?.agent == agent } }
        // A new anonymous M0 starts a separate goal, even when the names match.
        var group: [PullGoal] = []
        for item in self where item.namedTarget == nil && item.genericName == goal.genericName {
            if case .generic(.exclusive, _, false) = item.kind {
                if group.contains(goal) { break }
                group = []
            }
            group.append(item)
        }
        return group
    }

    func levelLabel(for goal: PullGoal) -> String {
        if let target = goal.namedTarget { return target.description }
        let channel = copies(for: goal).filter { $0.channel == goal.channel }
        let index = channel.firstIndex(of: goal) ?? 0
        if goal.channel == .wEngine { return "W\(index + 1)" }
        if case .generic(_, _, true) = channel.first?.kind { return "M\(index + 1)" }
        return "M\(index)"
    }

    /// Removing an early copy reduces the requested total. Keep later slots in their
    /// chosen positions, and keep the IDs of the levels that remain in the plan.
    func removing(_ goal: PullGoal) -> [PullGoal] {
        let related = copies(for: goal).filter { $0.channel == goal.channel }
        let ids = Set(related.map(\.id))
        var levels = related.makeIterator()
        return compactMap { item in
            if item.id == goal.id { return nil }
            return ids.contains(item.id) ? levels.next() : item
        }
    }

    func moving(_ offsets: IndexSet, to destination: Int) -> [PullGoal] {
        var result = self
        result.move(fromOffsets: offsets, toOffset: destination)
        for offset in offsets {
            let goal = self[offset]
            let related = copies(for: goal).filter { $0.channel == goal.channel }
            let ids = Set(related.map(\.id))
            guard result.filter({ ids.contains($0.id) }) == related else { return self }
        }
        return result
    }
}

extension PublicStation {
    func saveGoalChanges(to original: SavedPullPlan, name: String, avatar: PlanAvatar, goals: [PullGoal]) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !goals.isEmpty else { return false }
        let uid = inputs.uid
        let saved = await updatePlanner { planner, now in
            guard planner.activePlans.contains(original) else { return }
            planner.updatePlanIdentity(original.id, name: trimmed, avatar: avatar, at: now)
            planner.updateGoals(goals, for: original.id, at: now)
        }
        return saved && inputs.uid == uid && libraryPlanner.activePlans.contains {
            $0.id == original.id && $0.name == trimmed && $0.avatar == avatar && $0.goals == goals
        }
    }
}
