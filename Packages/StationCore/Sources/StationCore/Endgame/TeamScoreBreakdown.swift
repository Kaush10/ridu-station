public enum TeamScoringMode: Sendable {
    case strict, lenient
}

public struct TeamScoreBreakdown: Hashable, Sendable {
    public enum Grade: String, Codable, Sendable {
        case excellent, great, good, ok, weak

        static let excellentMinimum = 116
        static let goodMinimum = 73
        static let okMinimum = 53

        /// Zero for the lowest grade.
        var rank: Int {
            switch self {
            case .weak: 0
            case .ok: 1
            case .good: 2
            case .great: 3
            case .excellent: 4
            }
        }

        init(score: Int) {
            switch score {
            case Self.excellentMinimum...: self = .excellent
            case 106...: self = .great
            case Self.goodMinimum...: self = .good
            case Self.okMinimum...: self = .ok
            default: self = .weak
            }
        }
    }

    public enum Legality: String, Sendable {
        case legal, disqualified, lenient
    }

    public struct Reason: Hashable, Sendable {
        public enum Kind: String, Sendable {
            case invalidTeam, incompleteTeam, unprofiledAgent, inactiveAdditionalAbility, missingCarry, threeCarries
            case resistedCarry, antiArchetype, defensiveAssistShortfall, primaryCarry, secondaryCarry
            case elementWeakness, offElement, archetypeMatchup, attributeBuff, missingEnabler, soloFieldTime, fieldTimeCompetition
            case supportless, stunnerless, synergy, utilizedQuality, bossOpening, bossDebuff, bossDebuffMitigated
            case underleveled
        }

        public let kind: Kind
        public let points: Int
        public let supplier: AgentID?
        public let consumer: AgentID?
        public let effects: [CombatEffect]
        public let text: String
    }

    public let score: Int
    public let grade: Grade
    public let legality: Legality
    public let primaryCarry: AgentID?
    public let archetype: AgentCombatProfile.Archetype?
    public let reasons: [Reason]
}
