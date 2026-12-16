import Foundation
import StationCore

/// Everything an agent card prints, already worded. Built once from a `BuildBoard`; drawing only places it.
nonisolated struct AgentShareCard: Hashable, Sendable {
    struct Stat: Hashable, Sendable {
        let name: String
        let value: String
    }

    struct Skill: Hashable, Sendable {
        let name: String
        let level: String
        let isCore: Bool
    }

    struct Engine: Hashable, Sendable {
        let name: String
        let detail: String
        let isSignature: Bool
        let art: URL?
    }

    struct SetCount: Hashable, Sendable {
        let name: String
        let pieces: Int
        let art: URL?
    }

    struct Grade: Hashable, Sendable {
        let tier: BuildGrade.Tier
        let rolls: String
    }

    struct Line: Hashable, Sendable {
        let name: String
        let value: String
        /// Upgrades the line took after its first roll; nil when the rolls can't be counted.
        let upgrades: Int?
        let isUseful: Bool
    }

    struct Disc: Hashable, Sendable {
        let setName: String
        let level: String
        let art: URL?
        /// Whether the disc belongs to the build's smaller set, which the press finish prints in cobalt.
        let isSecondSet: Bool
        let main: Stat
        let lines: [Line]
        let grade: Grade?
    }

    static let leadCount = 3
    static let supportCount = 6

    let owner: ShareCardOwner
    let name: String
    /// Where the agent sits in the roster the card was opened from.
    let number: Int?
    let level: Int
    let mindscape: Int
    let art: URL?
    let rarity: Rarity?
    let rarityArt: URL?
    let attribute: String?
    let attributeArt: URL?
    let specialty: String?
    let specialtyArt: URL?
    /// Core skill upgrades, 0...6.
    let coreUpgrades: Int
    let coreName: String
    let skills: [Skill]
    let leadStats: [Stat]
    let supportStats: [Stat]
    let target: String?
    let isTargetMet: Bool
    let grade: Grade?
    let engine: Engine?
    let sets: [SetCount]
    /// One entry per slot, 1...6; nil where no disc is worn.
    let discs: [Disc?]
    let provenance: String

    var discCount: Int { discs.count { $0 != nil } }
    var isGraded: Bool { grade != nil }
}

extension AgentShareCard {
    /// Nil until the account has a player to print.
    init?(_ board: BuildBoard, in inputs: PublicInputs) {
        guard let role = inputs.account.role else { return nil }
        let agent = board.agent
        let faces = inputs.remoteArt ? Dictionary(inputs.catalog.discSets.map { ($0.id, CodexArtwork.discFace(for: $0)) },
                                                  uniquingKeysWith: { _, latest in latest }) : [:]
        let stats = board.stats
        let lead = Self.lead(stats)
        let secondSet = board.sets.first { $0.pieces < (board.sets.first?.pieces ?? 0) }?.id
        let core = board.build?.skills[.core]
        let target = board.report?.kitTargets.first
        self.init(
            owner: ShareCardOwner(nickname: role.nickname, level: role.level, uid: role.uid, region: role.region),
            name: agent.name,
            number: board.roster.firstIndex(of: agent.id).map { $0 + 1 },
            level: agent.level,
            mindscape: agent.mindscape,
            art: agent.art,
            rarity: agent.rarity,
            rarityArt: inputs.remoteArt ? agent.rarity.flatMap(CodexDrawerArt.rankCoin) : nil,
            attribute: board.attributeName,
            attributeArt: !inputs.remoteArt ? nil : agent.attribute.flatMap { CodexArtwork.icon(for: $0, subAttribute: agent.subAttribute) },
            specialty: agent.specialty?.rawValue,
            specialtyArt: inputs.remoteArt ? agent.specialty.flatMap(CodexArtwork.icon(for:)) : nil,
            coreUpgrades: min(max((core ?? 1) - 1, 0), 6),
            coreName: core.map { $0 > 1 ? BuildFormat.core($0) : "–" } ?? "–",
            skills: Self.skillOrder.map { kind in
                let level = board.build?.skills[kind]
                return Skill(name: BuildFormat.skill(kind),
                             level: level.map { kind == .core ? ($0 > 1 ? BuildFormat.core($0) : "–") : String($0) } ?? "–",
                             isCore: kind == .core)
            },
            leadStats: lead.map(Self.worded),
            supportStats: Self.support(stats, lead: lead, attribute: agent.attribute).map(Self.worded),
            target: target.map(Self.target),
            isTargetMet: target?.isMet ?? false,
            grade: board.report.map {
                Grade(tier: $0.tier,
                      rolls: "\(BuildFormat.rolls($0.effectiveRolls)) / \(BuildFormat.rolls($0.theoreticalMaxWeightedRolls))")
            },
            engine: board.engine.map {
                Engine(name: $0.name, detail: "Lv \($0.level)   ·   Refinement \($0.refinement)", isSignature: $0.isSignature,
                       art: $0.art)
            },
            sets: board.sets.filter { $0.pieces >= 2 }.prefix(2).map {
                SetCount(name: $0.name, pieces: $0.pieces >= 4 ? 4 : 2, art: faces[$0.id] ?? nil)
            },
            discs: DiscSlot.allCases.map { slot in
                board.slot(slot).map { Self.disc($0, art: faces[$0.setID] ?? nil, secondSet: secondSet) }
            },
            provenance: Self.provenance(board)
        )
    }

    private static let skillOrder: [SkillKind] = [.basic, .dodge, .assist, .special, .chain, .core]

    private static func disc(_ slot: BuildBoard.Slot, art: URL?, secondSet: Int?) -> Disc {
        Disc(setName: slot.setName ?? "Set \(slot.setID)",
             level: "\(slot.rarity?.rawValue ?? "–")  +\(slot.level)",
             art: art,
             isSecondSet: slot.setID == secondSet,
             main: Stat(name: BuildFormat.mainName(slot.main.stat), value: BuildFormat.amount(slot.main)),
             lines: slot.lines.map { line in
                 Line(name: BuildFormat.mainName(line.stat), value: BuildFormat.value(line.value, stat: line.stat),
                      upgrades: line.rolls.map { max(0, $0 - 1) }, isUseful: line.useful)
             },
             grade: slot.grade.map { grade in
                 let ceiling = grade.theoreticalMaxWeightedRolls
                 return Grade(tier: grade.tier,
                              rolls: "\(BuildFormat.rolls(min(grade.discEffectiveRolls, ceiling))) / \(BuildFormat.rolls(ceiling))")
             })
    }

    /// The three stats the agent is built around, in the order the game lists them. An agent without a profile leads
    /// with its first three.
    private static func lead(_ stats: [BuildBoard.Stat]) -> [BuildBoard.Stat] {
        let core = stats.filter { $0.detail != nil }
        let rest = stats.filter { $0.detail == nil }
        return Array((core + rest).prefix(leadCount))
    }

    private static func support(_ stats: [BuildBoard.Stat], lead: [BuildBoard.Stat], attribute: Attribute?) -> [BuildBoard.Stat] {
        let taken = Set(lead.map(\.id))
        let order: [StatKind] = [.hp, .atk, .def] + [attribute?.damageStat].compactMap(\.self)
            + [.critRate, .critDMG, .impact, .penRatio, .anomalyProficiency, .anomalyMastery, .energyRegen, .sheerForce, .pen]
        return Array(order.filter { !taken.contains($0) }.compactMap { kind in stats.first { $0.id == kind } }.prefix(supportCount))
    }

    private static func worded(_ stat: BuildBoard.Stat) -> Stat {
        Stat(name: BuildFormat.statName(stat.id), value: BuildFormat.amount(stat.amount))
    }

    private static func target(_ target: BuildGrade.KitTarget) -> String {
        let name = BuildFormat.statName(target.stat), goal = BuildFormat.value(target.target, stat: target.stat)
        return target.isMet ? "\(name) target   \(goal)"
            : "\(name) target   \(BuildFormat.value(target.current, stat: target.stat)) / \(goal)"
    }

    private static func provenance(_ board: BuildBoard) -> String {
        guard let source = board.build?.source else { return "No build read yet" }
        if let report = board.report {
            return switch report.precision {
            case .exactEnka: "Enka showcase   ·   exact rolls"
            case .inferredFixedStep: "HoYoLAB   ·   counted rolls"
            case .ungradedHoYoLABOnly: "HoYoLAB   ·   ungraded"
            }
        }
        return "\(source == .enka ? "Enka showcase" : "HoYoLAB")   ·   ungraded"
    }
}

private extension Attribute {
    var damageStat: StatKind? {
        switch self {
        case .physical: .physicalDMG
        case .fire: .fireDMG
        case .ice: .iceDMG
        case .electric: .electricDMG
        case .ether: .etherDMG
        case .wind: .windDMG
        default: nil
        }
    }
}
