public struct AgentCombatProfile: Hashable, Codable, Sendable {
    public enum Role: String, Codable, Sendable {
        case carry, subCarry, stunner, support, defense

        var dealsDamage: Bool { self == .carry || self == .subCarry }
    }

    public enum Archetype: String, Codable, CodingKeyRepresentable, Sendable {
        case attack, aftershock, stunBurst, anomaly, rupture

        init?(specialty: Specialty) {
            switch specialty {
            case .attack: self = .attack
            case .anomaly: self = .anomaly
            case .rupture: self = .rupture
            default: return nil
            }
        }

        var family: Self {
            switch self {
            case .aftershock, .stunBurst: .attack
            default: self
            }
        }
    }

    public enum FieldTime: String, Codable, Sendable {
        case onField, quickSwap, offField
    }

    public enum Assist: String, Codable, Sendable {
        case defensive, evasive
    }

    public enum JoinCondition: Hashable, Codable, Sendable {
        case sameAttribute, sameFaction
        case specialty(Specialty)
        case attribute(Attribute)
        case agent(AgentID)
        case assist(Assist)
    }

    public enum Tier: String, Codable, Sendable {
        case standard, strong, exceptional
    }

    public let role: Role
    public let archetype: Archetype?
    public let fieldTime: FieldTime
    public let join: [JoinCondition]
    public let assist: Assist?
    public let supplies: Set<CombatEffect>
    public let joinedSupplies: Set<CombatEffect>
    public let needs: Set<CombatEffect>
    public let canDisorderSameAttribute: Bool
    public let metaTier: Tier?
    public let scoringTier: Tier?
    public let titledCarry: Bool?

    public init(role: Role, archetype: Archetype? = nil, fieldTime: FieldTime, join: [JoinCondition] = [],
                assist: Assist? = nil, supplies: Set<CombatEffect> = [], joinedSupplies: Set<CombatEffect> = [],
                needs: Set<CombatEffect> = [], canDisorderSameAttribute: Bool = false,
                metaTier: Tier? = nil, scoringTier: Tier? = nil,
                titledCarry: Bool? = nil) {
        self.role = role
        self.archetype = archetype
        self.fieldTime = fieldTime
        self.join = join
        self.assist = assist
        self.supplies = supplies
        self.joinedSupplies = joinedSupplies
        self.needs = needs
        self.canDisorderSameAttribute = canDisorderSameAttribute
        self.metaTier = metaTier
        self.scoringTier = scoringTier
        self.titledCarry = titledCarry
    }

    private enum CodingKeys: String, CodingKey {
        case role, archetype, fieldTime, join, assist, supplies, joinedSupplies, needs, canDisorderSameAttribute
        case metaTier, scoringTier, titledCarry
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(role: try c.decode(Role.self, forKey: .role),
                  archetype: try c.decodeIfPresent(Archetype.self, forKey: .archetype),
                  fieldTime: try c.decode(FieldTime.self, forKey: .fieldTime),
                  join: try c.decodeIfPresent([JoinCondition].self, forKey: .join) ?? [],
                  assist: try c.decodeIfPresent(Assist.self, forKey: .assist),
                  supplies: try c.decodeIfPresent(Set<CombatEffect>.self, forKey: .supplies) ?? [],
                  joinedSupplies: try c.decodeIfPresent(Set<CombatEffect>.self, forKey: .joinedSupplies) ?? [],
                  needs: try c.decodeIfPresent(Set<CombatEffect>.self, forKey: .needs) ?? [],
                  canDisorderSameAttribute: try c.decodeIfPresent(Bool.self, forKey: .canDisorderSameAttribute) ?? false,
                  metaTier: try c.decodeIfPresent(Tier.self, forKey: .metaTier),
                  scoringTier: try c.decodeIfPresent(Tier.self, forKey: .scoringTier),
                  titledCarry: try c.decodeIfPresent(Bool.self, forKey: .titledCarry))
    }
}

public enum CombatEffect: String, CaseIterable, Codable, Sendable {
    case attack = "ATK"
    case crit = "CRIT"
    case damage = "DMG"
    case defenseReduction = "DEF reduction"
    case penetration = "PEN"
    case sheerForce = "Sheer Force"
    case health = "HP"
    case anomalyProficiency = "Anomaly Proficiency"
    case fireDamage = "Fire DMG"
    case iceDamage = "Ice DMG"
    case etherDamage = "Ether DMG"
    case energy = "energy"
    case decibels = "Decibels"
    case quickAssist = "Quick Assist"
    case stunWindow = "stun windows"
    case daze = "Daze"
    case anomalyBuildup = "Anomaly Buildup"
    case disorder = "Disorder"
    case aftershock = "Aftershock"
    case aftershockPenetration = "Aftershock DEF ignore"
    case shield = "shielding"
    case healing = "healing"
    case freeze = "Freeze"
    case frostbite = "Frostbite"
}
