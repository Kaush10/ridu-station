public struct AgentCombatProfile: Hashable, Codable, Sendable {
    public enum Role: String, Codable, Sendable {
        case carry, subCarry, stunner, support, defense, unknown

        var dealsDamage: Bool { self == .carry || self == .subCarry }
    }

    public enum Archetype: String, Codable, CodingKeyRepresentable, Sendable {
        case attack, aftershock, stunBurst, anomaly, rupture, armorer

        public init?(specialty: Specialty) {
            switch specialty {
            case .attack: self = .attack
            case .anomaly: self = .anomaly
            case .rupture: self = .rupture
            case .armorer: self = .armorer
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
        case onField, quickSwap, offField, unknown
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
        case t0, t0_5 = "t0.5", t1, t1_5 = "t1.5", t2, t3

        var strength: (rank: Int, carry: Int, partner: Int) {
            switch self {
            case .t0: (5, 78, 9)
            case .t0_5, .exceptional: (4, 66, 7)
            case .t1, .strong: (3, 44, 5)
            case .t1_5, .standard: (2, 36, 3)
            case .t2: (1, 27, 1)
            case .t3: (0, 19, 0)
            }
        }
    }

    public let role: Role
    public let archetype: Archetype?
    public let fieldTime: FieldTime
    public let join: [JoinCondition]
    /// Teammates this agent still earns a slot beside with the Additional Ability off. Its joined supplies stay off too.
    public let playsWithoutJoin: [JoinCondition]
    public let assist: Assist?
    public let supplies: Set<CombatEffect>
    public let joinedSupplies: Set<CombatEffect>
    public let needs: Set<CombatEffect>
    /// Kit-defining effects the carry must get from a teammate. Each one is also a need.
    public let requires: Set<CombatEffect>
    public let canDisorderSameAttribute: Bool
    public let metaTier: Tier?
    public let scoringTier: Tier?
    public let titledCarry: Bool?

    public init(role: Role, archetype: Archetype? = nil, fieldTime: FieldTime, join: [JoinCondition] = [],
                playsWithoutJoin: [JoinCondition] = [], assist: Assist? = nil,
                supplies: Set<CombatEffect> = [], joinedSupplies: Set<CombatEffect> = [],
                needs: Set<CombatEffect> = [], requires: Set<CombatEffect> = [], canDisorderSameAttribute: Bool = false,
                metaTier: Tier? = nil, scoringTier: Tier? = nil,
                titledCarry: Bool? = nil) {
        self.role = role
        self.archetype = archetype
        self.fieldTime = fieldTime
        self.join = join
        self.playsWithoutJoin = playsWithoutJoin
        self.assist = assist
        self.supplies = supplies
        self.joinedSupplies = joinedSupplies
        self.needs = needs.union(requires)
        self.requires = requires
        self.canDisorderSameAttribute = canDisorderSameAttribute
        self.metaTier = metaTier
        self.scoringTier = scoringTier
        self.titledCarry = titledCarry
    }

    private enum CodingKeys: String, CodingKey {
        case role, archetype, fieldTime, join, playsWithoutJoin, assist, supplies, joinedSupplies, needs, requires
        case canDisorderSameAttribute, metaTier, scoringTier, titledCarry
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(role: Role(rawValue: try c.decode(String.self, forKey: .role)) ?? .unknown,
                  archetype: try c.knownValue(Archetype.self, forKey: .archetype),
                  fieldTime: FieldTime(rawValue: try c.decode(String.self, forKey: .fieldTime)) ?? .unknown,
                  join: try c.decodeIfPresent([CatalogJoin].self, forKey: .join)?.compactMap(\.condition) ?? [],
                  playsWithoutJoin: try c.decodeIfPresent([CatalogJoin].self, forKey: .playsWithoutJoin)?
                      .compactMap(\.condition) ?? [],
                  assist: try c.knownValue(Assist.self, forKey: .assist),
                  supplies: try c.knownSet(CombatEffect.self, forKey: .supplies),
                  joinedSupplies: try c.knownSet(CombatEffect.self, forKey: .joinedSupplies),
                  needs: try c.knownSet(CombatEffect.self, forKey: .needs),
                  requires: try c.knownSet(CombatEffect.self, forKey: .requires),
                  canDisorderSameAttribute: try c.decodeIfPresent(Bool.self, forKey: .canDisorderSameAttribute) ?? false,
                  metaTier: try c.knownValue(Tier.self, forKey: .metaTier),
                  scoringTier: try c.knownValue(Tier.self, forKey: .scoringTier),
                  titledCarry: try c.decodeIfPresent(Bool.self, forKey: .titledCarry))
    }
}

private struct CatalogJoin: Decodable {
    let condition: AgentCombatProfile.JoinCondition?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: StringCodingKey.self)
        guard c.allKeys.count == 1, let tag = c.allKeys.first else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Expected one join condition"))
        }
        switch tag.stringValue {
        case "assist":
            let payload = try c.nestedContainer(keyedBy: StringCodingKey.self, forKey: tag)
            let value = try payload.decode(String.self, forKey: .init(stringValue: "_0"))
            condition = AgentCombatProfile.Assist(rawValue: value).map(AgentCombatProfile.JoinCondition.assist)
        case "sameAttribute", "sameFaction", "specialty", "attribute", "agent":
            condition = try AgentCombatProfile.JoinCondition(from: decoder)
        default:
            condition = nil
        }
    }
}

public enum CombatEffect: String, CaseIterable, Codable, Sendable {
    case attack = "ATK"
    case crit = "CRIT"
    case damage = "DMG"
    case defense = "DEF"
    case electricDefenseIgnore = "Electric DEF ignore"
    case laceration = "Laceration DMG"
    case refringe = "Refringe"
    case vortex = "Vortex"
    case defenseReduction = "DEF reduction"
    case penetration = "PEN"
    case sheerForce = "Sheer Force"
    case health = "HP"
    case anomalyCrit = "Anomaly CRIT"
    case anomalyDamage = "Anomaly DMG"
    case catsGaze = "Cat's Gaze"
    case etherVeil = "Ether Veil"
    case anomalyProficiency = "Anomaly Proficiency"
    case fireIceResistanceReduction = "Fire and Ice RES reduction"
    case fireDamage = "Fire DMG"
    case iceDamage = "Ice DMG"
    case etherDamage = "Ether DMG"
    case windDamage = "Wind DMG"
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
