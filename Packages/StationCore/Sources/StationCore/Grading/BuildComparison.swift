public struct BuildComparison: Hashable, Sendable {
    public struct Lane: Hashable, Identifiable, Sendable {
        public enum EmptyReason: Hashable, Sendable {
            case noBuild
            case unbuilt(discCount: Int, agentLevel: Int)
            case ungraded([DiscSlot: DiscRollSteps.Reading])
            case noProfile
        }

        public enum State: Hashable, Sendable {
            case empty(EmptyReason)
            case graded(build: AgentBuild, report: BuildGrade.Report)
        }

        public let id: AgentID
        public let state: State

        public var build: AgentBuild? {
            guard case .graded(let build, _) = state else { return nil }
            return build
        }

        public var report: BuildGrade.Report? {
            guard case .graded(_, let report) = state else { return nil }
            return report
        }
    }

    public struct StatRow: Hashable, Identifiable, Sendable {
        public let id: StatKind
        public let values: [Double?]
    }

    public struct DiscRow: Hashable, Identifiable, Sendable {
        public struct Cell: Hashable, Sendable {
            public let disc: DriveDisc
            public let grade: BuildGrade.Slot?
        }

        public let id: DiscSlot
        public let values: [Cell?]
    }

    /// All row values follow this order, including empty lanes.
    public let lanes: [Lane]
    public let statRows: [StatRow]
    public let discRows: [DiscRow]
    public var grades: [BuildGrade.Report?] { lanes.map(\.report) }
    public var engines: [EquippedEngine?] { lanes.map(\.build?.engine) }

    public init(agents: [AgentID], roster: AgentRoster, catalog: PublicCatalog, profiles: AgentBuildProfiles? = nil) {
        let profiles = profiles ?? catalog.buildProfiles
        var seen: Set<AgentID> = []
        let selected = agents.filter { seen.insert($0).inserted }
        let lanes = selected.map { id in
            Lane(id: id, state: Self.state(for: id, roster: roster, catalog: catalog, profiles: profiles))
        }
        self.lanes = lanes
        statRows = StatKind.allCases.compactMap { stat in
            let values = lanes.map { $0.build?.stats[stat] }
            return values.allSatisfy { $0 == nil } ? nil : StatRow(id: stat, values: values)
        }
        discRows = lanes.isEmpty ? [] : DiscSlot.allCases.map { slot in
            let values = lanes.map { lane in
                lane.build?.disc(in: slot).map { disc in
                    DiscRow.Cell(disc: disc, grade: lane.report?.slots.first { $0.slot == slot })
                }
            }
            return DiscRow(id: slot, values: values)
        }
    }

    private static func state(for id: AgentID, roster: AgentRoster, catalog: PublicCatalog,
                              profiles: AgentBuildProfiles) -> Lane.State {
        guard let build = roster.build(of: id)?.value else { return .empty(.noBuild) }
        let profile = profiles.profile(for: id, roster: roster, catalog: catalog)
        switch DiscGradingEngine.grade(build, profile: profile) {
        case .graded(let report): return .graded(build: build, report: report)
        case .unbuilt(let count, let level): return .empty(.unbuilt(discCount: count, agentLevel: level))
        case .ungraded(let readings): return .empty(.ungraded(readings))
        case .noProfile: return .empty(.noProfile)
        }
    }
}
