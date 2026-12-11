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
    public internal(set) var refinementLabels: [Int: String]?
    public internal(set) var flavor: WikiLore?
    public internal(set) var lore: WikiLore?

    public struct RefinementRow: Hashable, Sendable {
        public let variable: Int
        public let label: String?
        public let values: [WEngineRefinement: String]
    }

    public var refinementRows: [RefinementRow] {
        Set(passives.values.flatMap { $0.values.keys }).sorted().map { variable in
            let column = passives.compactMapValues { passive -> String? in
                guard let value = passive.values[variable] else { return nil }
                return passive.mechanic.spans.first { $0.variableIndex == variable && $0.text.hasSuffix("%") }?.text ?? value
            }
            return RefinementRow(variable: variable, label: refinementLabels?[variable], values: column)
        }
    }

    public func equippedBy(in roster: AgentRoster) -> [AgentID] {
        CodexInventory.wEngineWearers(for: id, in: roster).map(\.agentID)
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

    public internal(set) var flavor: WikiLore? = nil
    public internal(set) var partitions: [Partition]? = nil

    public struct Partition: Hashable, Codable, Sendable {
        public let title: String
        public let text: StructuredMechanic
    }

    /// An agent appears once even when they wear several discs from the set.
    public func equippedBy(in roster: AgentRoster) -> [AgentID] {
        equippedBy(in: roster, minimumPieces: 1)
    }

    public func equippedBy(in roster: AgentRoster, minimumPieces: Int) -> [AgentID] {
        CodexInventory.discSetWearers(for: id, in: roster, minimumPieces: minimumPieces).map(\.agentID).sorted()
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
    public internal(set) var statsByLevel: [Int: BangbooBaseStats]? = nil
    public internal(set) var savedAt: Date?
}

public struct BangbooSkill: Hashable, Codable, Sendable {
    public let name: String
    public let requirement: String?
    public let description: StructuredMechanic
    public let values: [Int: String]

    public var condition: WikiCondition? { requirement == nil ? nil : WikiCondition.split(description).0 }

    public var effect: StructuredMechanic { requirement == nil ? description : WikiCondition.split(description).1 }

    public func effect(atRank rank: Int?) -> StructuredMechanic {
        effect.resolvingPercentages(level: rank, values: values)
    }

    public func cooldown(atLevel level: Int) -> String? {
        values[level]?.split(separator: "\n").first { $0.hasPrefix("Cooldown") }
            .flatMap { $0.split(separator: ":", maxSplits: 1).last?.trimmingCharacters(in: .whitespaces) }
    }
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
        requirement = hasRequirement ? WikiCondition.split(description).0?.text : nil
    }
}

extension BangbooBaseStats {
    static func levels(in markup: String) -> [Int: Self] {
        let rows = WikiHTMLTable.rows(in: markup)
        guard let header = rows.first,
              let levelColumn = header.firstIndex(where: { EncounterWikiMarkup.text($0.markup) == "Level" })
        else { return [:] }
        var levels: [Int: Self] = [:]
        for row in rows.dropFirst() {
            guard let levelCell = row.firstIndex(where: {
                EncounterWikiMarkup.text($0.markup)?.wholeMatch(of: /[0-9]{1,2}\/[0-9]{1,2}/) != nil
            }), let text = EncounterWikiMarkup.text(row[levelCell].markup),
               let level = text.split(separator: "/").first.flatMap({ Int($0) }),
               (1...60).contains(level) else { continue }
            levels[level] = Self(labels: header.dropFirst(levelColumn + 1).map(\.markup),
                                 values: row.dropFirst(levelCell + 1).map(\.markup)) ?? levels[level]
        }
        return levels
    }

    private init?(labels: [String], values: [String]) {
        let stats = zip(labels, values).reduce(into: [String: Double]()) {
            values, pair in
            guard let label = EncounterWikiMarkup.text(pair.0),
                  let text = EncounterWikiMarkup.text(pair.1) else { return }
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
