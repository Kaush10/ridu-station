import Foundation
import StationCore

public struct BuildBoard: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        case graded(BuildGrade.Report)
        /// No discs, or fewer than six: the suggested build stands in for the grade.
        case unbuilt(discs: Int)
        /// Six discs whose rolls can't be counted.
        case ungraded(offStep: Int)
        /// No build was read: a kit from the catalog, or an agent whose build HoYoLAB hasn't sent.
        case kit
        case noProfile
    }

    public struct Engine: Hashable, Sendable {
        public let id: Int
        public let name: String
        public let rarity: Rarity?
        public let level: Int
        public let refinement: Int
        public let art: URL?
        public let isSignature: Bool
    }

    public struct SetCount: Hashable, Sendable {
        public let id: Int
        public let name: String
        public let pieces: Int
        public let bonus: String
    }

    public struct Line: Hashable, Sendable {
        public let stat: StatKind
        public let value: Double
        public let rolls: Int?
        public let useful: Bool
    }

    public struct Slot: Hashable, Sendable, Identifiable {
        public var id: DiscSlot { slot }
        public let slot: DiscSlot
        public let setName: String?
        public let rarity: Rarity?
        public let level: Int
        public let main: StatAmount
        public let lines: [Line]
        /// The report's grade for this disc: tier and set-agnostic rolls.
        public let grade: BuildGrade.Slot?
        public let isOffStep: Bool
    }

    public struct Weakest: Hashable, Sendable {
        public let slot: DiscSlot
        public let main: StatKind
        /// The lowest-valued line that took the most rolls on that disc.
        public let wasted: Line?
        public let effectiveRolls: Double
        public let ceiling: Double
        public var headroom: Double { ceiling - effectiveRolls }
    }

    public struct Dock: Hashable, Sendable {
        public let fit: BuildGrade.SetFit
        /// The worn 4-piece set, when it is off-profile.
        public let equipped: String?
        public let preferred: [String]
        public let from: BuildGrade.Tier
        public let to: BuildGrade.Tier
    }

    public struct Suggested: Hashable, Sendable {
        public let fourPiece: String?
        public let twoPiece: String?
        public let mains: [DiscSlot: [StatKind]]
        public let substats: [StatKind]
    }

    public let agent: AgentsBoard.Agent
    /// The roster the pager steps through, in the Agents page's order.
    public let roster: [AgentID]
    public let faction: String?
    /// The attribute as the game names it on the agent: "Auric Ink" rather than Ether.
    public let attributeName: String?
    public let state: State
    public let build: AgentBuild?
    public let engine: Engine?
    public let sets: [SetCount]
    public let slots: [Slot]
    public let roleClass: RoleClass?
    private let profile: AgentBuildProfile?
    /// The agent's core stats: the report's when graded, else the catalog profile's.
    public let coreStats: [StatKind]
    public let dock: Dock?
    public let suggested: Suggested?
    /// Effective rolls gained or lost since the baseline snapshot, and when that was.
    public let sinceBaseline: (delta: Double, since: Date)?

    public static func == (a: BuildBoard, b: BuildBoard) -> Bool {
        a.agent == b.agent && a.state == b.state && a.build == b.build && a.slots == b.slots
            && a.sinceBaseline?.delta == b.sinceBaseline?.delta && a.sinceBaseline?.since == b.sinceBaseline?.since
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(agent)
        hasher.combine(build)
    }

    public init?(_ inputs: PublicInputs, agent id: AgentID, profiles: AgentBuildProfiles? = nil) {
        let profiles = profiles ?? inputs.catalog.buildProfiles
        let roster = AgentsBoard(inputs, profiles: profiles)
        guard let agent = roster.agent(id) ?? roster.kits.first(where: { $0.id == id }) else { return nil }
        let catalog = inputs.catalog
        let profile = profiles.profile(for: id, specialty: agent.specialty, attribute: agent.attribute)
        let build = agent.build?.value
        let sets = Dictionary(catalog.discSets.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        self.agent = agent
        self.roster = AgentsOnDeck.flattened(roster.sections(AgentsQuery())).map(\.id)
        faction = catalog.agent(id)?.faction
        attributeName = catalog.agent(id)?.subAttribute?.rawValue ?? agent.attribute?.rawValue
        self.build = build
        roleClass = profile?.roleClass
        self.profile = profile

        engine = build?.engine.map { equipped in
            let known = catalog.wEngines.first { $0.id == equipped.id }
            return Engine(id: equipped.id, name: known?.name ?? "W-Engine \(equipped.id)", rarity: equipped.rarity ?? known?.rarity,
                          level: equipped.level, refinement: equipped.refinement,
                          art: inputs.remoteArt ? known?.icon : nil,
                          isSignature: AgentsBoard.signatureEngine(of: id, in: catalog) == equipped.id)
        }

        let grade = AgentDrawerFixture.board == "04.1c" && build != nil ? BuildGrade.noProfile : agent.grade
        let report = grade?.report
        let readings = Dictionary((build?.discs ?? []).map {
            ($0.slot, DiscRollSteps.reading(for: $0, from: build?.source ?? .hoyolab))
        }, uniquingKeysWith: { _, latest in latest })
        slots = (build?.discs ?? []).map { disc in
            let scored = report?.slots.first { $0.slot == disc.slot }
            let rolls = readings[disc.slot]?.rolls ?? [:]
            return Slot(slot: disc.slot, setName: sets[disc.setID]?.name, rarity: disc.rarity,
                        level: disc.level, main: disc.main,
                        lines: disc.subs.map { sub in
                            Line(stat: sub.amount.stat, value: sub.amount.value, rolls: rolls[sub.amount.stat],
                                 useful: (profile?.weight(of: sub.amount.stat) ?? 0) >= 0.5)
                        },
                        grade: scored,
                        isOffStep: { if case .ungraded = readings[disc.slot] { true } else { false } }())
        }

        let worn = Dictionary(grouping: build?.discs ?? [], by: \.setID)
            .map { (id: $0.key, pieces: $0.value.count) }
            .sorted { ($0.pieces, -$0.id) > ($1.pieces, -$1.id) }
        self.sets = worn.map { entry in
            let set = sets[entry.id]
            let bonus: String
            if entry.pieces >= 4 {
                bonus = "4-piece on"
            } else if entry.pieces >= 2 {
                bonus = set?.twoPiece.stat.map(BuildFormat.bonus) ?? "2-piece on"
            } else {
                bonus = "1 of 2 on"
            }
            return SetCount(id: entry.id, name: set?.name ?? "Set \(entry.id)", pieces: entry.pieces, bonus: bonus)
        }

        switch grade {
        case .graded(let report)?: state = .graded(report)
        case .unbuilt(let discs, _)?: state = .unbuilt(discs: discs)
        case .ungraded(let readings)?: state = .ungraded(offStep: readings.values.filter { $0.precision == .ungradedHoYoLABOnly }.count)
        case .noProfile?: state = .noProfile
        case nil: state = .kit
        }

        coreStats = report?.coreStats ?? profile?.coreStats ?? []
        dock = report?.diagnostics.compactMap { diagnostic -> Dock? in
            guard case .fourPieceDocked(let equipped, let fit, let preferred, let from, let to) = diagnostic else { return nil }
            return Dock(fit: fit, equipped: equipped.flatMap { sets[$0]?.name }, preferred: preferred.compactMap { sets[$0]?.name }.sorted(),
                        from: from, to: to)
        }.first

        suggested = profile.map { profile in
            let named = { (ids: Set<Int>) in ids.compactMap { sets[$0]?.name }.sorted().first }
            let best = profile.substatWeights.values.max() ?? 0
            return Suggested(fourPiece: named(profile.preferredFourPiece), twoPiece: named(profile.preferredTwoPiece),
                             mains: Dictionary([DiscSlot.four, .five, .six].compactMap { slot in
                                 profile.mainStatRule(for: slot).map { (slot, BuildFormat.ordered($0.optimal)) }
                             }, uniquingKeysWith: { _, latest in latest }),
                             substats: BuildFormat.ordered(Set(profile.substatWeights.filter { $0.value >= best * 0.75 }.keys)))
        }

        sinceBaseline = Self.sinceBaseline(of: id, in: inputs)
    }

    /// Effective rolls gained or lost since the agent's baseline snapshot, and when that was.
    static func sinceBaseline(of id: AgentID, in inputs: PublicInputs) -> (delta: Double, since: Date)? {
        let diff = inputs.uid.flatMap { inputs.archive.builds.diffAgainstBaseline(of: id, for: $0) }
        return diff.flatMap { diff in
            diff.effectiveRollsDelta.map { ($0, diff.baseline.takenAt) }
        }
    }

    /// The drawer and its tab display roll changes to one decimal place.
    var visibleChange: (delta: Double, since: Date)? {
        sinceBaseline.flatMap { $0.delta.magnitude >= 0.05 ? $0 : nil }
    }

    public var report: BuildGrade.Report? {
        if case .graded(let report) = state { report } else { nil }
    }

    public func slot(_ slot: DiscSlot) -> Slot? { slots.first { $0.slot == slot } }

    public var weakest: Weakest? {
        guard let worst = report?.weakestSlot, let face = slot(worst.slot) else { return nil }
        let wasted = face.lines.filter { ($0.rolls ?? 0) > 1 }
            .min { a, b in
                let weights = (weight(a.stat), weight(b.stat))
                return weights.0 != weights.1 ? weights.0 < weights.1 : (a.rolls ?? 0) > (b.rolls ?? 0)
            }
        return Weakest(slot: worst.slot, main: worst.main.stat, wasted: wasted, effectiveRolls: worst.effectiveRolls,
                       ceiling: worst.calibratedCeiling)
    }

    /// The four-piece set the build is closest to finishing, and how many more discs it needs.
    public var fourPieceShort: (name: String, needs: Int)? {
        guard let top = sets.first, top.pieces < 4 else { return nil }
        return (top.name, 4 - top.pieces)
    }

    private func weight(_ stat: StatKind) -> Double { profile?.weight(of: stat) ?? 0 }

    public var statColumns: (left: [StatAmount], right: [StatAmount]) {
        guard let stats = build?.stats else { return ([], []) }
        let pick = { (kinds: [StatKind]) in kinds.compactMap { kind in stats[kind].map { StatAmount(kind, $0) } } }
        return (pick([.hp, .atk, .def, .impact, .pen, .penRatio, .energyRegen]).filter { $0.value > 0 },
                pick([.critRate, .critDMG, .sheerForce, .anomalyProficiency, .anomalyMastery, .physicalDMG, .fireDMG,
                      .iceDMG, .electricDMG, .etherDMG, .windDMG]).filter { $0.value > 0 })
    }

    /// "01 / 36": where the agent sits in the roster.
    public var position: String {
        let index = (roster.firstIndex(of: agent.id) ?? 0) + 1
        return "\(String(format: "%02d", index)) / \(String(format: "%02d", roster.count))"
    }

    /// The agent `by` steps along the roster, wrapping at either end.
    public func step(_ by: Int) -> AgentID? {
        guard roster.count > 1, let index = roster.firstIndex(of: agent.id) else { return nil }
        return roster[(index + by + roster.count) % roster.count]
    }

    /// A tab key's LCD readout; `accent` reads amber after `text`.
    public struct Readout: Hashable, Sendable {
        public let text: String
        public var accent: String? = nil
        public var line: String { text + (accent ?? "") }
    }

    public func readout(_ tab: BuildTab) -> Readout {
        switch tab {
        case .overview:
            switch state {
            case .graded(let report):
                let delta = visibleChange.map { " " + BuildFormat.delta($0.delta) }
                return Readout(text: report.tier.rawValue + (delta ?? ""))
            case .unbuilt(let discs): return Readout(text: "\(discs) OF 6")
            case .ungraded, .noProfile: return Readout(text: "UNGRADED")
            case .kit: return Readout(text: "—")
            }
        case .discs:
            guard build != nil else { return Readout(text: "—") }
            let pieces = sets.filter { $0.pieces >= 2 }.map { $0.pieces >= 4 ? "4" : "2" }.joined(separator: "+")
            let lead = pieces.isEmpty ? "\(slots.count) OF 6" : pieces
            guard let weakest else { return Readout(text: lead) }
            return Readout(text: lead + " · ", accent: "S\(weakest.slot.rawValue)")
        case .stats:
            guard let stat = gradedStats.first ?? statColumns.left.first else { return Readout(text: "—") }
            return Readout(text: "\(BuildFormat.short(stat.stat)) \(BuildFormat.whole(stat))")
        case .kit:
            let core = build?.skills[.core].flatMap { $0 > 1 ? BuildFormat.core($0) : nil } ?? "–"
            return Readout(text: "M\(agent.mindscape) · \(core)")
        }
    }

    /// The stats the agent's grade weighs, biggest first: its core stats and its attribute's DMG bonus.
    public var gradedStats: [StatAmount] {
        guard let stats = build?.stats else { return [] }
        let damage = agent.attribute.flatMap(Self.damage(of:))
        let weighed = Set(coreStats + [damage].compactMap { $0 })
        return Self.statOrder.filter(weighed.contains).compactMap { kind in
            stats[kind].flatMap { $0 > 0 ? StatAmount(kind, $0) : nil }
        }
    }

    /// Every other non-zero stat, in reading order.
    public var otherStats: [StatAmount] {
        guard let stats = build?.stats else { return [] }
        let graded = Set(gradedStats.map(\.stat))
        return Self.otherOrder.filter { !graded.contains($0) }.compactMap { kind in
            stats[kind].flatMap { $0 > 0 ? StatAmount(kind, $0) : nil }
        }
    }

    // A recommendation is separate from kit requirements that affect the grade.
    var critRecommendation: Double? {
        guard agent.id == AgentID(1371), build?.stats[.critRate] != nil,
              report?.kitTargets.contains(where: { $0.stat == .critRate }) != true else { return nil }
        return 60
    }

    var recommendedCritGap: Double? {
        guard let goal = critRecommendation, let current = build?.stats[.critRate], current < goal else { return nil }
        return goal - current
    }

    /// Every displayed stat has a single home, even when a kit target isn't a graded stat.
    var priorityStats: [StatAmount] {
        let targets = report?.kitTargets ?? []
        var result: [StatAmount] = []
        for target in targets where !result.contains(where: { $0.stat == target.stat }) {
            result.append(StatAmount(target.stat, target.current))
        }
        if critRecommendation != nil, let current = build?.stats[.critRate] {
            result.append(StatAmount(.critRate, current))
        }
        for stat in gradedStats where !result.contains(where: { $0.stat == stat.stat }) { result.append(stat) }
        return result
    }

    var remainingStats: [StatAmount] {
        let shown = Set(priorityStats.map(\.stat))
        return (statColumns.left + statColumns.right).filter { !shown.contains($0.stat) }
    }

    static func damage(of attribute: Attribute) -> StatKind? {
        switch attribute {
        case .physical: .physicalDMG
        case .fire: .fireDMG
        case .ice: .iceDMG
        case .electric: .electricDMG
        case .ether: .etherDMG
        case .wind: .windDMG
        default: nil
        }
    }

    private static let statOrder: [StatKind] = [.critRate, .critDMG, .sheerForce, .anomalyProficiency, .anomalyMastery,
                                                .impact, .penRatio, .energyRegen, .hp, .atk, .def, .pen, .physicalDMG,
                                                .fireDMG, .iceDMG, .electricDMG, .etherDMG, .windDMG]
    private static let otherOrder: [StatKind] = [.hp, .atk, .def, .impact, .pen, .anomalyMastery, .anomalyProficiency,
                                                 .penRatio, .energyRegen, .sheerForce, .critRate, .critDMG]

    public static let skillOrder: [SkillKind] = [.basic, .special, .dodge, .chain, .core, .assist]
}
