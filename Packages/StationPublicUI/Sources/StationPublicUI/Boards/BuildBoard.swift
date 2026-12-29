import Foundation
import StationCore

public struct BuildBoard: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        case graded(BuildGrade.Report)
        case support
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
        public let setID: Int
        public let setName: String?
        let setCatalog: DiscSet?
        public let rarity: Rarity?
        public let level: Int
        public let main: StatAmount
        public let lines: [Line]
        let sortedLines: [Line]
        /// The report's grade for this disc: tier and set-agnostic rolls.
        public let grade: BuildGrade.Slot?
        public let isOffStep: Bool

        public static func == (lhs: Slot, rhs: Slot) -> Bool {
            lhs.slot == rhs.slot && lhs.setID == rhs.setID && lhs.setName == rhs.setName && lhs.setCatalog == rhs.setCatalog
                && lhs.rarity == rhs.rarity && lhs.level == rhs.level && lhs.main == rhs.main
                && lhs.lines == rhs.lines && lhs.grade == rhs.grade && lhs.isOffStep == rhs.isOffStep
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(slot)
            hasher.combine(setID)
            hasher.combine(setName)
            hasher.combine(setCatalog)
            hasher.combine(rarity)
            hasher.combine(level)
            hasher.combine(main)
            hasher.combine(lines)
            hasher.combine(grade)
            hasher.combine(isOffStep)
        }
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
    /// The agents the pager steps through: the list the build was opened from, else the Agents page's default order.
    public let roster: [AgentID]
    public let faction: String?
    /// The attribute as the game names it on the agent: "Auric Ink" rather than Ether.
    public let attributeName: String?
    public let state: State
    public let build: AgentBuild?
    public let engine: Engine?
    let engineCatalog: CatalogWEngine?
    let signatureEngine: CatalogWEngine?
    let agentFullName: String
    let remoteArt: Bool
    private let setCatalogs: [Int: DiscSet]
    public let sets: [SetCount]
    public let slots: [Slot]
    private let slotsBySlot: [DiscSlot: Slot]
    public let roleClass: RoleClass?
    private let profile: AgentBuildProfile?
    /// The agent's core stats: the report's when graded, else the catalog profile's.
    public let coreStats: [StatKind]
    public let dock: Dock?
    public let suggested: Suggested?
    /// Effective rolls gained or lost since the baseline snapshot, and when that was.
    public let sinceBaseline: (delta: Double, since: Date)?
    public let weakest: Weakest?
    let weakestSlot: DiscSlot?
    let stats: [Stat]

    struct Input: Equatable {
        let roster: AgentsBoard
        let uid: GameUID?
        let agentID: AgentID
        let order: [AgentID]
        let builds: BuildSnapshotHistory
        let catalog: PublicCatalog
        let remoteArt: Bool
        let fixtureBoard: String?

        init(_ inputs: PublicInputs, roster: AgentsBoard, agent: AgentID, order: [AgentID]) {
            self.roster = roster
            self.uid = inputs.uid
            self.agentID = agent
            self.order = order
            self.builds = inputs.archive.builds
            self.catalog = inputs.catalog
            self.remoteArt = inputs.remoteArt
            self.fixtureBoard = AgentDrawerFixture.board
        }
    }

    @MainActor final class Memo {
        private var live = StationLiveMemo<Input, BuildBoard?>()

        func value(for inputs: PublicInputs, roster: AgentsBoard, agent: AgentID, order: [AgentID]) -> BuildBoard? {
            let input = Input(inputs, roster: roster, agent: agent, order: order)
            return live.value(for: input) {
                BuildBoard(inputs, roster: roster, agent: agent, order: order)
            }
        }
    }

    public static func == (a: BuildBoard, b: BuildBoard) -> Bool {
        a.agent == b.agent && a.roster == b.roster && a.state == b.state && a.build == b.build && a.slots == b.slots
            && a.sinceBaseline?.delta == b.sinceBaseline?.delta && a.sinceBaseline?.since == b.sinceBaseline?.since
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(agent)
        hasher.combine(build)
    }

    /// `order` is the list the build was opened from. Agents no longer in the roster drop out of it, and one that
    /// leaves `id` out is ignored.
    public init?(_ inputs: PublicInputs, agent id: AgentID, order: [AgentID] = [], profiles: AgentBuildProfiles? = nil) {
        let profiles = profiles ?? inputs.catalog.buildProfiles
        self.init(inputs, roster: AgentsBoard(inputs, profiles: profiles), agent: id, order: order, profiles: profiles)
    }

    init?(_ inputs: PublicInputs, roster: AgentsBoard, agent id: AgentID, order: [AgentID] = [],
          profiles: AgentBuildProfiles? = nil) {
        guard let agent = roster.agent(id) ?? roster.kit(id) else { return nil }
        let catalog = inputs.catalog
        let profiles = profiles ?? catalog.buildProfiles
        let profile = profiles.profile(for: id, specialty: agent.specialty, attribute: agent.attribute)
        let build = agent.build?.value
        let catalogAgent = catalog.agent(id)
        self.agent = agent
        if order.isEmpty {
            self.roster = roster.defaultAgentOrder
        } else {
            let everyoneSet = roster.defaultAgentSet
            let listed = order.filter { everyoneSet.contains($0) }
            self.roster = listed.contains(id) ? listed : roster.defaultAgentOrder
        }
        faction = catalogAgent?.faction
        agentFullName = catalogAgent?.fullName ?? agent.name
        remoteArt = inputs.remoteArt
        attributeName = catalogAgent?.subAttribute?.rawValue ?? agent.attribute?.rawValue
        self.build = build
        roleClass = profile?.roleClass
        self.profile = profile

        let equippedCatalog = build?.engine.flatMap { catalog.wEngine($0.id) }
        engineCatalog = equippedCatalog
        signatureEngine = build != nil && build?.engine == nil ? catalog.signatureWEngine(of: id) : nil
        engine = build?.engine.map { equipped in
            return Engine(id: equipped.id, name: equippedCatalog?.name ?? "W-Engine \(equipped.id)",
                          rarity: equipped.rarity ?? equippedCatalog?.rarity,
                          level: equipped.level, refinement: equipped.refinement,
                          art: inputs.remoteArt ? equippedCatalog?.icon : nil,
                          isSignature: AgentsBoard.signatureEngine(of: id, in: catalog) == equipped.id)
        }

        let grade = AgentDrawerFixture.board == "04.1c" && build != nil ? BuildGrade.noProfile : agent.grade
        let report = grade?.report
        var scoredBySlot: [DiscSlot: BuildGrade.Slot] = [:]
        if let report {
            scoredBySlot.reserveCapacity(report.slots.count)
            for scored in report.slots { scoredBySlot[scored.slot] = scored }
        }
        let precomputedUngraded: [DiscSlot: DiscRollSteps.Reading]? = if case .ungraded(let map)? = grade { map } else { nil }
        let discs = build?.discs ?? []
        var discSetMap: [Int: DiscSet] = [:]
        var builtSlots: [Slot] = []
        var builtSlotsBySlot: [DiscSlot: Slot] = [:]
        builtSlots.reserveCapacity(discs.count)
        builtSlotsBySlot.reserveCapacity(discs.count)
        for disc in discs {
            let scored = scoredBySlot[disc.slot]
            let reading = scored?.reading ?? precomputedUngraded?[disc.slot]
                ?? DiscRollSteps.reading(for: disc, from: build?.source ?? .hoyolab)
            let rolls = reading.rolls
            let isOffStep: Bool = if case .ungraded = reading { true } else { false }
            let set = catalog.discSet(disc.setID)
            if let set { discSetMap[disc.setID] = set }
            let lines = disc.subs.map { sub in
                Line(stat: sub.amount.stat, value: sub.amount.value, rolls: rolls[sub.amount.stat],
                     useful: (profile?.weight(of: sub.amount.stat) ?? 0) >= 0.5)
            }
            let sortedLines = lines.sorted { ($0.useful ? 1 : 0, $0.rolls ?? 0) > ($1.useful ? 1 : 0, $1.rolls ?? 0) }
            let built = Slot(slot: disc.slot, setID: disc.setID, setName: set?.name, setCatalog: set,
                             rarity: disc.rarity, level: disc.level, main: disc.main, lines: lines,
                             sortedLines: sortedLines, grade: scored, isOffStep: isOffStep)
            builtSlots.append(built)
            builtSlotsBySlot[disc.slot] = built
        }
        slots = builtSlots
        slotsBySlot = builtSlotsBySlot
        setCatalogs = discSetMap

        var pieceCounts: [Int: Int] = [:]
        for disc in discs { pieceCounts[disc.setID, default: 0] &+= 1 }
        let worn = pieceCounts.map { (id: $0.key, pieces: $0.value) }
            .sorted { ($0.pieces, -$0.id) > ($1.pieces, -$1.id) }
        self.sets = worn.map { entry in
            let set = discSetMap[entry.id] ?? catalog.discSet(entry.id)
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
        case .ungraded(let readings)?: state = .ungraded(offStep: readings.values.count { $0.precision == .ungradedHoYoLABOnly })
        case .noProfile?: state = .noProfile
        case nil: state = agent.support == nil ? .kit : .support
        }

        let resolvedCoreStats = report?.coreStats ?? profile?.coreStats ?? []
        coreStats = resolvedCoreStats
        dock = report?.diagnostics.compactMap { diagnostic -> Dock? in
            guard case .fourPieceDocked(let equipped, let fit, let preferred, let from, let to) = diagnostic else { return nil }
            return Dock(fit: fit, equipped: equipped.flatMap { catalog.discSet($0)?.name },
                        preferred: preferred.compactMap { catalog.discSet($0)?.name }.sorted(),
                        from: from, to: to)
        }.first

        suggested = profile.map { profile in
            let named = { (ids: Set<Int>) in ids.compactMap { catalog.discSet($0)?.name }.sorted().first }
            let best = profile.substatWeights.values.max() ?? 0
            return Suggested(fourPiece: named(profile.preferredFourPiece), twoPiece: named(profile.preferredTwoPiece),
                             mains: Dictionary([DiscSlot.four, .five, .six].compactMap { slot in
                                 profile.mainStatRule(for: slot).map { (slot, BuildFormat.ordered($0.optimal)) }
                             }, uniquingKeysWith: { _, latest in latest }),
                             substats: BuildFormat.ordered(Set(profile.substatWeights.filter { $0.value >= best * 0.75 }.keys)))
        }

        sinceBaseline = Self.sinceBaseline(of: id, in: inputs)

        if let worst = report?.weakestSlot, let face = builtSlotsBySlot[worst.slot] {
            let wasted = face.lines.filter { ($0.rolls ?? 0) > 1 }
                .min { a, b in
                    let weights = (profile?.weight(of: a.stat) ?? 0, profile?.weight(of: b.stat) ?? 0)
                    return weights.0 != weights.1 ? weights.0 < weights.1 : (a.rolls ?? 0) > (b.rolls ?? 0)
                }
            weakest = Weakest(slot: worst.slot, main: worst.main.stat, wasted: wasted,
                              effectiveRolls: worst.effectiveRolls, ceiling: worst.calibratedCeiling)
            weakestSlot = worst.slot
        } else {
            weakest = nil
            weakestSlot = report?.weakestSlot.slot
        }

        let resolvedKitTargets = agent.support?.targets ?? report?.kitTargets ?? []
        stats = Stat.ordered(build?.stats ?? [:], agent: agent.id, core: resolvedCoreStats, targets: resolvedKitTargets)
    }

    func discSet(for id: Int) -> DiscSet? { setCatalogs[id] }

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

    public func slot(_ slot: DiscSlot) -> Slot? { slotsBySlot[slot] }

    /// The four-piece set the build is closest to finishing, and how many more discs it needs.
    public var fourPieceShort: (name: String, needs: Int)? {
        guard let top = sets.first, top.pieces < 4 else { return nil }
        return (top.name, 4 - top.pieces)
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

    public func readout(_ tab: BuildTab) -> String {
        switch tab {
        case .overview:
            switch state {
            case .graded(let report):
                let delta = visibleChange.map { " " + BuildFormat.delta($0.delta) }
                return report.tier.rawValue + (delta ?? "")
            case .unbuilt(let discs): return "\(discs) OF 6"
            case .ungraded, .noProfile: return "UNGRADED"
            case .support: return agent.support?.complete == true ? "COMPLETE" : "IN PROGRESS"
            case .kit: return "—"
            }
        case .discs:
            guard build != nil else { return "—" }
            let pieces = sets.filter { $0.pieces >= 2 }.map { $0.pieces >= 4 ? "4" : "2" }.joined(separator: "+")
            let lead = pieces.isEmpty ? "\(slots.count) OF 6" : pieces
            guard let weakest else { return lead }
            return lead + " · S\(weakest.slot.rawValue)"
        case .stats:
            let stats = stats
            let important = stats.filter { $0.detail != nil }
            guard let stat = important.first(where: { $0.id == .critRate }) ?? important.first ?? stats.first else {
                return "—"
            }
            return "\(BuildFormat.short(stat.id)) \(BuildFormat.whole(stat.amount))"
        case .kit:
            let core = build?.skills[.core].flatMap { $0 > 1 ? BuildFormat.core($0) : nil } ?? "–"
            return "M\(agent.mindscape) · \(core)"
        }
    }

    struct Stat: Identifiable, Hashable, Sendable {
        enum Detail: Hashable, Sendable {
            case kit([BuildGrade.KitTarget])
            case recommendation(target: Double, remaining: Double)
            case core
        }

        var id: StatKind { amount.stat }
        let amount: StatAmount
        let detail: Detail?

        private static let order: [StatKind] = [
            .hp, .atk, .def, .impact, .critRate, .critDMG, .anomalyMastery, .anomalyProficiency, .penRatio, .energyRegen,
            .physicalDMG, .fireDMG, .iceDMG, .electricDMG, .etherDMG, .windDMG, .pen, .sheerForce,
        ]

        static func ordered(_ sheet: StatSheet, agent: AgentID, core: [StatKind], targets: [BuildGrade.KitTarget]) -> [Stat] {
            let goals = Dictionary(grouping: targets, by: \.stat)
            return order.compactMap { kind in
                guard let value = sheet[kind] ?? goals[kind]?.first?.current else { return nil }
                let detail: Detail?
                if let targets = goals[kind] {
                    detail = .kit(targets)
                } else if agent == AgentID(1371), kind == .critRate {
                    let target = 60.0
                    detail = .recommendation(target: target, remaining: max(0, target - value))
                } else {
                    detail = core.contains(kind) ? .core : nil
                }
                return Stat(amount: StatAmount(kind, value), detail: detail)
            }
        }
    }

    var kitTargets: [BuildGrade.KitTarget] { agent.support?.targets ?? report?.kitTargets ?? [] }

    var critRecommendation: Double? {
        guard case .recommendation(let target, _) = stats.first(where: { $0.id == .critRate })?.detail else { return nil }
        return target
    }

    func discMainAndSubstatBonuses(for stat: StatKind) -> [StatAmount] {
        let kinds: [StatKind] = switch stat {
        case .hp: [.flatHP, .hpPercent]
        case .atk: [.flatATK, .atkPercent]
        case .def: [.flatDEF, .defPercent]
        case .impact: [.impactPercent]
        case .anomalyMastery: [.anomalyMasteryPercent]
        case .energyRegen: [.energyRegenPercent]
        default: [stat]
        }
        return kinds.compactMap { kind in
            let total = slots.reduce(0.0) { sum, slot in
                let main = slot.main.stat == kind ? slot.main.value : 0
                let sub = slot.lines.first { $0.stat == kind }?.value ?? 0
                return sum + main + sub
            }
            return total > 0 ? StatAmount(kind, total) : nil
        }
    }

    public static let skillOrder: [SkillKind] = [.basic, .special, .dodge, .chain, .core, .assist]
}
