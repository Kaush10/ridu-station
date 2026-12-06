import Foundation
import StationCore

nonisolated struct CodexSkillRow: Hashable, Identifiable, Sendable {
    let label: String
    let name: String
    let description: StructuredMechanic
    var id: String { label }
}

nonisolated struct BangbooDepthBoard: Hashable, Sendable {
    let skills: [CodexSkillRow]
    let stats: [StatAmount]

    init?(_ entry: BangbooCodexEntry) {
        let skills: [(String, BangbooSkill?)] = [
            ("Active Skill", entry.activeSkill),
            ("Additional Ability", entry.additionalAbility),
            ("Chain Attack", entry.chainAttack),
        ]
        self.skills = skills.compactMap { label, skill in
            skill.map { CodexSkillRow(label: label, name: $0.name, description: $0.description) }
        }
        let stats: [(StatKind, Double?)] = [
            (.hp, entry.stats?.hp), (.atk, entry.stats?.attack), (.def, entry.stats?.defense),
            (.impact, entry.stats?.impact), (.anomalyMastery, entry.stats?.anomalyMastery),
            (.critRate, entry.stats?.critRate), (.critDMG, entry.stats?.critDamage),
        ]
        self.stats = stats.compactMap { kind, value in value.map { StatAmount(kind, $0) } }
        guard !self.skills.isEmpty || !self.stats.isEmpty else { return nil }
    }
}

nonisolated struct AgentKitBoard: Hashable, Sendable {
    let skills: [CodexSkillRow]
    let mindscapes: [CodexSkillRow]

    init?(_ entry: AgentKitCodexEntry) {
        let skills: [(String, AgentSkillSummary?)] = [
            ("Basic Attack", entry.skills[.basic]), ("Dodge", entry.skills[.dodge]),
            ("Assist", entry.skills[.assist]), ("Special Attack", entry.skills[.special]),
            ("Chain Attack", entry.skills[.chain]), ("Core Passive", entry.corePassive),
            ("Additional Ability", entry.additionalAbility),
        ]
        self.skills = skills.compactMap { label, skill in
            skill.map { CodexSkillRow(label: label, name: $0.name, description: $0.description) }
        }
        mindscapes = entry.mindscapes.sorted { $0.level < $1.level }.map {
            CodexSkillRow(label: "M\($0.level)", name: $0.name, description: $0.description)
        }
        guard !self.skills.isEmpty || !mindscapes.isEmpty else { return nil }
    }
}

nonisolated struct ShiyuFrontierBoard: Hashable, Sendable {
    struct Stage: Hashable, Identifiable, Sendable {
        let number: Int
        let target: StructuredMechanic?
        let encounters: [Encounter]
        var id: Int { number }
    }

    struct Encounter: Hashable, Identifiable, Sendable {
        let title: String
        let target: StructuredMechanic?
        let briefing: ShiyuHalfBrief
        var id: String { title }
        var enemyNames: [String] { briefing.enemyNames }
        var enemyLevel: Int? { briefing.enemyLevel }
        var recommendedAttributes: [Attribute] { briefing.recommendedAttributes }
        var weaknesses: [Attribute] { briefing.weaknesses }
        var resistances: [Attribute] { briefing.resistances }
    }

    let cycleID: String
    let opens: Date
    let closes: Date
    let buff: StructuredMechanic?
    let stages: [Stage]

    init(_ brief: ShiyuCycleBrief) {
        cycleID = brief.cycleId
        opens = brief.startsAt
        closes = brief.endsAt
        buff = brief.buff
        stages = brief.stages.map { stage in
            let halves: [(String, ShiyuHalfBrief?)] = [
                ("First half", stage.firstHalf), ("Second half", stage.secondHalf),
            ]
            let encounters = halves.compactMap { title, half in
                half.map { Encounter(title: title, target: nil, briefing: $0) }
            }
            let rooms = stage.rooms.sorted { $0.number < $1.number }.map {
                Encounter(title: "Room \($0.number)", target: $0.targetSRankCondition, briefing: $0.encounter)
            }
            return Stage(number: stage.number, target: stage.targetSRankCondition, encounters: encounters + rooms)
        }
    }
}
