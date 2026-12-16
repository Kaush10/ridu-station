public struct BossMatchupProfile: Hashable, Codable, Sendable {
    public enum Shill: Int, Codable, Sendable {
        case stronglyOpposes = -2
        case opposes = -1
        case neutral = 0
        case favors = 1
        case stronglyFavors = 2
    }

    public enum Opening: String, Codable, Sendable {
        case disorders, stunWindows, parries, vortex
    }

    public enum Debuff: String, Codable, Sendable {
        case dazeSlowdown, buildupSlowdown
    }

    public enum ElementalState: String, Codable, Sendable {
        case frostbite = "Frostbite"
        case windswept = "Windswept"
    }

    public let weaknesses: Set<Attribute>
    public let resistances: Set<Attribute>
    public let shill: [AgentCombatProfile.Archetype: Shill]
    public let minimumDefensiveAssists: Int
    public let openings: Set<Opening>
    public let debuffs: Set<Debuff>
    public let freezable: Bool
    public let elementalStates: Set<ElementalState>
    /// Attributes the stage buff boosts, such as Encircle's Ice and Ether DMG.
    public let buffedAttributes: Set<Attribute>

    public init(weaknesses: Set<Attribute> = [], resistances: Set<Attribute> = [],
                shill: [AgentCombatProfile.Archetype: Shill] = [:], minimumDefensiveAssists: Int = 0,
                openings: Set<Opening> = [], debuffs: Set<Debuff> = [], freezable: Bool = false,
                elementalStates: Set<ElementalState> = [], buffedAttributes: Set<Attribute> = []) {
        self.weaknesses = weaknesses.subtracting(resistances)
        self.resistances = resistances
        self.shill = shill
        self.minimumDefensiveAssists = min(3, max(0, minimumDefensiveAssists))
        self.openings = openings
        self.debuffs = debuffs
        self.freezable = freezable
        self.elementalStates = elementalStates
        self.buffedAttributes = buffedAttributes
    }

    private enum CodingKeys: String, CodingKey {
        case weaknesses, resistances, shill, minimumDefensiveAssists, openings, debuffs, freezable, elementalStates
        case buffedAttributes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let minimum = try c.decodeIfPresent(Int.self, forKey: .minimumDefensiveAssists) ?? 0
        guard (0...3).contains(minimum) else {
            throw DecodingError.dataCorruptedError(forKey: .minimumDefensiveAssists, in: c,
                                                   debugDescription: "Expected zero to three defensive assists")
        }
        let ratings = try c.decodeIfPresent([String: Shill].self, forKey: .shill) ?? [:]
        var knownRatings: [AgentCombatProfile.Archetype: Shill] = [:]
        for (name, rating) in ratings {
            if let archetype = AgentCombatProfile.Archetype(rawValue: name) { knownRatings[archetype] = rating }
        }
        self.init(weaknesses: try c.decodeIfPresent(Set<Attribute>.self, forKey: .weaknesses) ?? [],
                  resistances: try c.decodeIfPresent(Set<Attribute>.self, forKey: .resistances) ?? [],
                  shill: knownRatings,
                  minimumDefensiveAssists: minimum,
                  openings: try c.knownSet(Opening.self, forKey: .openings),
                  debuffs: try c.knownSet(Debuff.self, forKey: .debuffs),
                  freezable: try c.decodeIfPresent(Bool.self, forKey: .freezable) ?? false,
                  elementalStates: try c.knownSet(ElementalState.self, forKey: .elementalStates),
                  buffedAttributes: try c.decodeIfPresent(Set<Attribute>.self, forKey: .buffedAttributes) ?? [])
    }

    /// A rotation with no affinities at all has not been recorded yet, so the boss keeps its own.
    /// The suggested specialty lifts a lower stored rating and leaves a stronger one alone.
    public func forRotation(weaknesses: Set<Attribute>, resistances: Set<Attribute>, suggestedSpecialty: Specialty? = nil) -> Self {
        var ratings = shill
        if let suggestedSpecialty, let archetype = AgentCombatProfile.Archetype(specialty: suggestedSpecialty),
           (ratings[archetype] ?? .neutral).rawValue < Shill.favors.rawValue {
            ratings[archetype] = .favors
        }
        let unrecorded = weaknesses.isEmpty && resistances.isEmpty
        return Self(weaknesses: unrecorded ? self.weaknesses : weaknesses,
                    resistances: unrecorded ? self.resistances : resistances, shill: ratings,
                    minimumDefensiveAssists: minimumDefensiveAssists, openings: openings, debuffs: debuffs,
                    freezable: freezable, elementalStates: elementalStates, buffedAttributes: buffedAttributes)
    }
}
