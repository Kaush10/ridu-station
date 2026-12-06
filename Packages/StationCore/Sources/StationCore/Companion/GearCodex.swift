import Foundation

public enum GearCodexCategory: String, CaseIterable, Sendable {
    case wEngines = "W-Engines"
    case driveDiscs = "Drive_Discs"
    case bangboos = "Bangboo"
}

public enum WEngineRefinement: Int, CaseIterable, Codable, Sendable {
    case r1 = 1, r2, r3, r4, r5
}

public struct WEngineCodexEntry: Identifiable, Hashable, Codable, Sendable {
    public struct SecondaryStat: Hashable, Codable, Sendable {
        public let name: String
        public let values: ClosedRange<Double>
        public let isPercent: Bool
    }

    public struct Passive: Hashable, Codable, Sendable {
        public let mechanic: StructuredMechanic
        /// The Wiki's supplied values keyed by placeholder number.
        public let values: [Int: String]
    }

    public let id: Int
    public let name: String
    public let rarity: Rarity?
    public let specialty: Specialty?
    public let iconURL: URL?
    public let baseATK: ClosedRange<Int>?
    public let secondaryStat: SecondaryStat?
    public let passiveName: String?
    public let passives: [WEngineRefinement: Passive]
    public let savedAt: Date?

    public func equippedBy(in roster: AgentRoster) -> [AgentID] {
        roster.builtAgents.filter { roster.build(of: $0)?.value.engine?.id == id }
    }
}

public struct DriveDiscCodexEntry: Identifiable, Hashable, Codable, Sendable {
    public let id: Int
    public let name: String
    public let twoPiece: StructuredMechanic
    public let twoPieceStat: StatAmount?
    public let fourPiece: StructuredMechanic
    public let iconURL: URL?
    public let domain: DiscSet.CleanupDomain?
    public let savedAt: Date?

    /// An agent appears once even when they wear several discs from the set.
    public func equippedBy(in roster: AgentRoster) -> [AgentID] {
        roster.builtAgents.filter { agent in
            roster.build(of: agent)?.value.discs.contains { $0.setID == id } == true
        }
    }
}

public struct BangbooCodexEntry: Identifiable, Hashable, Codable, Sendable {
    public let id: Int?
    public let name: String
    public let rarity: Rarity?
    public let iconURL: URL?
    public let activeSkill: BangbooSkill?
    public let additionalAbility: BangbooSkill?
    public let chainAttack: BangbooSkill?
    public let stats: BangbooBaseStats?
    public internal(set) var savedAt: Date?
}

public struct BangbooSkill: Hashable, Codable, Sendable {
    public let name: String
    public let requirement: String?
    public let description: StructuredMechanic
    public let values: [Int: String]
}

public struct BangbooBaseStats: Hashable, Codable, Sendable {
    public let hp: Double?
    public let attack: Double?
    public let defense: Double?
    public let impact: Double?
    public let anomalyMastery: Double?
    public let critRate: Double?
    public let critDamage: Double?
}

extension BangbooSkill {
    init(_ skill: WikiSkillTable, hasRequirement: Bool = false) {
        name = skill.name
        description = skill.description
        values = skill.levelValues
        requirement = hasRequirement ? description.text.firstMatch(of: /^(?i:when|if)\b[^:\n]+(?=:)/)
            .map { String($0.0) } : nil
    }
}

extension BangbooBaseStats {
    init?(expanded markup: String) {
        let rows = WikiHTMLTable.rows(in: markup)
        guard let header = rows.first,
              let levelColumn = header.firstIndex(where: { EncounterWikiMarkup.text($0.markup) == "Level" }),
              let maxLevel = rows.last(where: { $0.contains { EncounterWikiMarkup.text($0.markup) == "60/60" } }),
              let levelCell = maxLevel.firstIndex(where: { EncounterWikiMarkup.text($0.markup) == "60/60" })
        else { return nil }
        let stats = zip(header.dropFirst(levelColumn + 1), maxLevel.dropFirst(levelCell + 1)).reduce(into: [String: Double]()) {
            values, pair in
            guard let label = EncounterWikiMarkup.text(pair.0.markup),
                  let text = EncounterWikiMarkup.text(pair.1.markup) else { return }
            let key = label.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
                .replacingOccurrences(of: "base ", with: "")
            if let number = Double(text.filter { $0 != "," && $0 != "%" }), number.isFinite, number >= 0 {
                values[key] = number
            }
        }
        guard !stats.isEmpty else { return nil }
        hp = stats["hp"]
        attack = stats["atk"] ?? stats["attack"]
        defense = stats["def"] ?? stats["defense"]
        impact = stats["impact"]
        anomalyMastery = stats["anomaly mastery"]
        critRate = stats["crit rate"]
        critDamage = stats["crit dmg"] ?? stats["crit damage"]
    }
}
