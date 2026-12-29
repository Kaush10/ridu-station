import Foundation
import StationCore

nonisolated public enum PullAdvisorScope: String, CaseIterable, Hashable, Identifiable, Sendable {
    case topImpact
    case allUnowned

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .topImpact: "Top impact"
        case .allUnowned: "All unowned"
        }
    }

    var lifts: [PullRecommendation.Lift] {
        switch self {
        case .topImpact: [.opensMatchups, .improvesTeams, .fillsGap]
        case .allUnowned: [.opensMatchups, .improvesTeams, .fillsGap, .overlap, .awaitingProfile]
        }
    }
}

nonisolated public struct PullAdvisorContext: Equatable, Sendable {
    public let catalog: PublicCatalog
    /// Nil until HoYoLAB is linked: a UID-only roster lists showcased builds, not every agent the player owns.
    public let roster: AgentRoster?
    public let shiyuHistory: [ShiyuCycle]
    public let currentAssault: DeadlyAssaultCycleBrief?
    public let remoteArt: Bool

    public init(catalog: PublicCatalog, roster: AgentRoster?, shiyuHistory: [ShiyuCycle] = [], remoteArt: Bool = false, currentAssault: DeadlyAssaultCycleBrief? = nil) {
        self.currentAssault = currentAssault
        self.catalog = catalog
        self.roster = roster
        self.shiyuHistory = shiyuHistory
        self.remoteArt = remoteArt
    }

    @MainActor
    public init(inputs: PublicInputs) {
        self.init(catalog: inputs.catalog,
                  roster: inputs.account.isLinked ? inputs.roster : nil,
                  shiyuHistory: inputs.uid.map { inputs.archive.endgame.shiyuCycles(of: $0).map(\.cycle) } ?? [],
                  remoteArt: inputs.remoteArt,
                  currentAssault: inputs.companion.currentAssaultBrief.flatMap {
                      $0.startsAt <= inputs.now && inputs.now < $0.endsAt ? $0 : nil
                  })
    }
}

nonisolated public struct PullAdvisorCandidate: Hashable, Identifiable, Sendable {
    public let face: EndgameFace
    public let lift: PullRecommendation.Lift
    public let kindLine: String
    /// Gaps after the first, which `rationale` already states.
    public let moreGapTags: [String]
    public let openedBosses: [String]
    public let improvedBosses: [String]
    public let rationale: String

    public var id: Int { face.id }

    public var matchupLine: String? {
        let opened = openedBosses.count, improved = improvedBosses.count
        switch (opened, improved) {
        case (0, 0): return nil
        case (_, 0): return "New \(PullAdvisorCopy.plural(opened, "team")) against \(PullAdvisorCopy.bosses(opened))"
        case (0, _): return "Better \(PullAdvisorCopy.plural(improved, "grade")) against \(PullAdvisorCopy.bosses(improved))"
        default: return "New teams against \(opened) · better against \(improved)"
        }
    }

    public var accessibilityLabel: String {
        let rank = face.rarity.map { "\($0.rawValue)-rank " } ?? ""
        return "\(face.name), \(rank)\(kindLine.replacingOccurrences(of: " · ", with: " ")). \(rationale)"
    }
}

nonisolated public struct PullAdvisorSection: Hashable, Identifiable, Sendable {
    public let lift: PullRecommendation.Lift
    public let candidates: [PullAdvisorCandidate]

    public var id: PullRecommendation.Lift { lift }
    public var title: String { PullAdvisorCopy.title(of: lift) }
}

nonisolated public struct PullAdvisorCoverage: Hashable, Sendable {
    public let ownedCount: Int
    public let unownedCount: Int
    public let liftingCount: Int
    public let liftingByRarity: [Rarity: Int]
    /// Roles, elements and archetypes the roster lacks and at least one unowned agent supplies.
    public let missing: [String]
    public let openableBossCount: Int
    public let improvableBossCount: Int

    public var ownedLine: String { "\(ownedCount) \(ownedCount == 1 ? "agent" : "agents")" }

    public var headline: String {
        if unownedCount == 0 { return "You own every agent in the catalog" }
        if liftingCount == 0 { return "No single pull adds new coverage" }
        return "\(liftingCount) of \(unownedCount) unowned agents lift your roster"
    }

    public var detail: String {
        if unownedCount == 0 { return "New agents show up here as the catalog grows." }
        if liftingCount == 0 { return "Your roster already covers every role, element and boss team the catalog offers." }
        return Rarity.allCases.reversed().compactMap { rarity in
            liftingByRarity[rarity].map { "\($0) \(rarity.rawValue)-rank" }
        }.joined(separator: " · ")
    }

    public var matchupLine: String? {
        let opened = openableBossCount, improved = improvableBossCount
        switch (opened, improved) {
        case (0, 0): return nil
        case (_, 0): return "One pull can open new teams against \(PullAdvisorCopy.bosses(opened))"
        case (0, _): return "One pull can raise your grade against \(PullAdvisorCopy.bosses(improved))"
        default: return "One pull can open teams against \(PullAdvisorCopy.bosses(opened)) and raise grades against \(improved)"
        }
    }

}

nonisolated public struct PullAdvisorAdvice: Hashable, Sendable {
    public let coverage: PullAdvisorCoverage
    public let candidates: [PullAdvisorCandidate]
    private let sectionsByScope: [PullAdvisorScope: [PullAdvisorSection]]

    public init(coverage: PullAdvisorCoverage, candidates: [PullAdvisorCandidate]) {
        self.coverage = coverage
        self.candidates = candidates
        let grouped = Dictionary(grouping: candidates, by: \.lift)
        var byScope: [PullAdvisorScope: [PullAdvisorSection]] = [:]
        for scope in PullAdvisorScope.allCases {
            byScope[scope] = scope.lifts.compactMap { lift in
                grouped[lift].map { PullAdvisorSection(lift: lift, candidates: $0) }
            }
        }
        sectionsByScope = byScope
    }

    public func sections(_ scope: PullAdvisorScope) -> [PullAdvisorSection] {
        sectionsByScope[scope] ?? []
    }
}

nonisolated public enum PullAdvisorBoard: Hashable, Sendable {
    case guest
    case noAgents
    case advice(PullAdvisorAdvice)

    public init(context: PullAdvisorContext) {
        guard let roster = context.roster else {
            self = .guest
            return
        }
        let catalog = context.catalog
        let ownedCount = Self.ownedCount(roster, in: catalog)
        guard ownedCount > 0 else {
            self = .noAgents
            return
        }
        let scorer = TeamScoringEngine(catalog: catalog)
        let picks = RosterPullAdvisor(scorer: scorer, shiyuHistory: context.shiyuHistory,
                                      currentAssault: context.currentAssault).recommendations(for: roster)

        let candidates = picks.compactMap { pick -> PullAdvisorCandidate? in
            guard let agent = catalog.agent(pick.agentID) else { return nil }
            return PullAdvisorCandidate(
                face: EndgameFace(id: agent.id.rawValue, name: agent.name, rarity: agent.rarity, attribute: agent.attribute,
                                  art: context.remoteArt ? agent.circleIcon : nil),
                lift: pick.lift,
                kindLine: "\(agent.attribute.rawValue) · \(agent.specialty.rawValue)",
                moreGapTags: pick.gapsFilled.dropFirst().compactMap(PullAdvisorCopy.tag),
                openedBosses: pick.openedMatchups,
                improvedBosses: pick.improvedMatchups,
                rationale: pick.rationale
            )
        }
        let lifting = candidates.filter { PullAdvisorScope.topImpact.lifts.contains($0.lift) }
        let missing = Set(picks.flatMap(\.gapsFilled)).sorted(by: PullAdvisorCopy.precedes).compactMap(PullAdvisorCopy.tag)
        let coverage = PullAdvisorCoverage(
            ownedCount: ownedCount,
            unownedCount: candidates.count,
            liftingCount: lifting.count,
            liftingByRarity: lifting.reduce(into: [:]) { $0[$1.face.rarity ?? .unknown, default: 0] += 1 },
            missing: missing,
            openableBossCount: Set(picks.flatMap(\.openedMatchups)).count,
            improvableBossCount: Set(picks.flatMap(\.improvedMatchups)).count
        )
        self = .advice(PullAdvisorAdvice(coverage: coverage, candidates: candidates))
    }

    /// Weighs every unowned agent away from the main actor; a deep roster takes a few hundred milliseconds.
    @concurrent public static func load(_ context: PullAdvisorContext) async -> PullAdvisorBoard {
        PullAdvisorBoard(context: context)
    }

    /// The guest and empty-roster boards need no advisor run, so the drawer can size for them before `load` returns.
    public static func prompt(for context: PullAdvisorContext) -> PullAdvisorBoard? {
        guard let roster = context.roster else { return .guest }
        guard let agents = roster.agents,
              agents.value.contains(where: { context.catalog.agent($0.id) != nil })
        else { return .noAgents }
        return nil
    }

    /// A showcase is only a subset, even after linking, until the first roster read succeeds.
    private static func ownedCount(_ roster: AgentRoster, in catalog: PublicCatalog) -> Int {
        guard let agents = roster.agents else { return 0 }
        var seen: Set<AgentID> = []
        seen.reserveCapacity(agents.value.count)
        var count = 0
        for agent in agents.value where catalog.agent(agent.id) != nil {
            if seen.insert(agent.id).inserted { count &+= 1 }
        }
        return count
    }
}

nonisolated enum PullAdvisorCopy {
    static func title(of lift: PullRecommendation.Lift) -> String {
        switch lift {
        case .opensMatchups: "Opens new boss teams"
        case .improvesTeams: "Raises team grades"
        case .fillsGap: "Fills a roster gap"
        case .overlap: "Overlaps your roster"
        case .awaitingProfile: "Awaiting combat data"
        }
    }

    static func tag(_ gap: PullRecommendation.Gap) -> String? {
        switch gap {
        case let .carryAttribute(attribute): "\(attribute.rawValue) damage"
        case .archetype(.stunBurst): "Stun burst"
        case .archetype(.aftershock): "Aftershock"
        case let .archetype(archetype): "\(archetype.rawValue.capitalized) teams"
        case .role(.carry): "Main damage"
        case .role(.subCarry): "Sub damage"
        case .role(.support): "Support"
        case .role(.stunner): "Stunner"
        case .role(.defense): "Defense"
        case .role(.unknown): nil
        }
    }

    static func precedes(_ lhs: PullRecommendation.Gap, _ rhs: PullRecommendation.Gap) -> Bool {
        func rank(_ gap: PullRecommendation.Gap) -> Int {
            switch gap {
            case .role: 0
            case .carryAttribute: 1
            case .archetype: 2
            }
        }
        return (rank(lhs), tag(lhs) ?? "") < (rank(rhs), tag(rhs) ?? "")
    }

    static func plural(_ count: Int, _ noun: String) -> String {
        count == 1 ? noun : noun + "s"
    }

    static func bosses(_ count: Int) -> String {
        count == 1 ? "1 boss" : "\(count) bosses"
    }
}
