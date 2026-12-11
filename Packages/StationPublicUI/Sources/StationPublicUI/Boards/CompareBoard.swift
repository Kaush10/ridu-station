import Foundation
import StationCore

public struct CompareBoard: Hashable, Sendable {
    public struct Column: Hashable, Identifiable, Sendable {
        public var id: AgentID { agent.id }
        public let agent: AgentsBoard.Agent
        public let roleClass: RoleClass?
        public let stats: StatSheet?
        /// Effective rolls per slot, in slot order; nil where the slot is empty or ungraded.
        public let slots: [Double?]
        public let weakest: DiscSlot?
    }

    public struct MainStatPenalty: Hashable, Sendable {
        public let agent: String
        public let slot: DiscSlot
        public let stat: StatKind
        public let fit: AgentBuildProfile.MainStatFit
        public let effectiveRolls: Double
    }

    public let columns: [Column]
    public let stats: [StatKind]
    public let penalties: [MainStatPenalty]

    static let sheetStats: [StatKind] = [.hp, .atk, .def, .impact, .critRate, .critDMG, .anomalyProficiency,
                                         .anomalyMastery, .pen, .penRatio, .energyRegen, .sheerForce]

    public init?(_ inputs: PublicInputs, agents ids: [AgentID], profiles: AgentBuildProfiles? = nil) {
        let profiles = profiles ?? inputs.catalog.buildProfiles
        let roster = AgentsBoard(inputs, profiles: profiles)
        var seen = Set<AgentID>()
        let agents = ids.filter { seen.insert($0).inserted }
            .compactMap { id in roster.agent(id) ?? roster.kits.first { $0.id == id } }
            .prefix(AgentsFormat.compareLimit)
        guard agents.count >= 2 else { return nil }
        let profiled = agents.map { ($0, profiles.profile(for: $0.id, specialty: $0.specialty, attribute: $0.attribute)) }
        let columns = profiled.map { agent, profile in
            let report = agent.report
            return Column(agent: agent, roleClass: report?.roleClass ?? profile?.roleClass,
                          stats: agent.isBuilt ? agent.build?.value.stats : nil,
                          slots: DiscSlot.allCases.map { slot in report?.slots.first { $0.slot == slot }?.effectiveRolls },
                          weakest: report?.weakestSlot.slot)
        }
        self.columns = columns
        var wanted = Set(profiled.flatMap { _, profile in
            (profile?.substatWeights ?? [:]).filter { $0.value >= 0.5 }.keys.map(Self.sheetStat)
        })
        if agents.contains(where: { $0.specialty == .anomaly }) {
            wanted.formUnion([.anomalyMastery, .anomalyProficiency])
        }
        stats = Self.sheetStats.filter { stat in
            if columns.count == AgentsFormat.compareLimit, stat == .penRatio { return true }
            return wanted.contains(stat) && columns.contains { $0.stats?[stat] != nil }
        }
        penalties = agents.flatMap { agent in
            (agent.report?.adjustments ?? []).compactMap { adjustment in
                guard case .mainStat(let slot, let stat, let fit) = adjustment.reason, fit != .optimal,
                      adjustment.effectiveRolls < 0 else { return nil }
                return MainStatPenalty(agent: agent.name, slot: slot, stat: stat, fit: fit, effectiveRolls: adjustment.effectiveRolls)
            }
        }
    }

    /// The highest value of a row, where it is one agent's alone.
    public func best(_ values: [Double?]) -> Int? {
        let present = values.compactMap { $0 }
        guard let top = present.max(), present.count(where: { $0 == top }) == 1 else { return nil }
        return values.firstIndex { $0 == top }
    }

    private static func sheetStat(_ substat: StatKind) -> StatKind {
        switch substat {
        case .hpPercent, .flatHP: .hp
        case .atkPercent, .flatATK: .atk
        case .defPercent, .flatDEF: .def
        default: substat
        }
    }
}
