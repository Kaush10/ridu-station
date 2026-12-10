public struct AreaPatrolDiscSets: Hashable, Sendable {
    public enum Scope: Hashable, CaseIterable, Sendable {
        case starred
        case sixty
    }

    public struct Row: Hashable, Identifiable, Sendable {
        public var id: Int { discSet.id }
        public var stage: DiscSet.CleanupDomain { discSet.routineCleanup }
        public let discSet: DiscSet
        public let agentIDs: [AgentID]
    }

    public struct Stage: Hashable, Identifiable, Sendable {
        public let id: DiscSet.CleanupDomain
        public let rows: [Row]
        public let agentIDs: [AgentID]
    }

    public struct Selection: Hashable, Sendable {
        public let agentIDs: [AgentID]
        public let stages: [Stage]
        public var rows: [Row] { stages.flatMap(\.rows) }
    }

    private let starred: Selection
    private let sixty: Selection

    public var defaultScope: Scope { starred.agentIDs.isEmpty ? .sixty : .starred }

    public subscript(scope: Scope) -> Selection {
        switch scope {
        case .starred: starred
        case .sixty: sixty
        }
    }

    public init(roster: AgentRoster, catalog: PublicCatalog, profiles: AgentBuildProfiles? = nil) {
        let profiles = profiles ?? catalog.buildProfiles
        let owned = roster.ownedIDs
        let levels = roster.levels
        var seen: Set<AgentID> = []
        let starredIDs = roster.starred.filter { owned.contains($0) && seen.insert($0).inserted }
        let sixtyIDs = owned.sorted().filter { id in
            (levels[id] ?? roster.build(of: id)?.value.level ?? 0) >= 60
        }
        let stages = Dictionary(grouping: catalog.discSets.sorted { $0.id < $1.id }, by: \.routineCleanup)
        let preferred = owned.reduce(into: [AgentID: Set<Int>]()) { sets, id in
            sets[id] = profiles.profile(for: id, roster: roster, catalog: catalog)?.preferredFourPiece
        }
        starred = Self.selection(agents: starredIDs, stages: stages, preferred: preferred)
        sixty = Self.selection(agents: sixtyIDs, stages: stages, preferred: preferred)
    }

    private static func selection(agents: [AgentID], stages: [DiscSet.CleanupDomain: [DiscSet]],
                                  preferred: [AgentID: Set<Int>]) -> Selection {
        let groups = stages.map { stage, sets in
            let rows = sets.map { set in
                Row(discSet: set, agentIDs: agents.filter { preferred[$0]?.contains(set.id) == true })
            }
            let matching = Set(rows.flatMap(\.agentIDs))
            return Stage(id: stage, rows: rows, agentIDs: agents.filter(matching.contains))
        }
        let ordered = groups.sorted { a, b in
            let firstA = a.agentIDs.first.flatMap { agents.firstIndex(of: $0) } ?? agents.count
            let firstB = b.agentIDs.first.flatMap { agents.firstIndex(of: $0) } ?? agents.count
            return (-a.agentIDs.count, firstA, a.id.rawValue) < (-b.agentIDs.count, firstB, b.id.rawValue)
        }
        return Selection(agentIDs: agents, stages: ordered)
    }
}
