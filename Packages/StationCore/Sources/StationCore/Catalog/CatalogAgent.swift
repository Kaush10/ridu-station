import Foundation

public struct CatalogAgent: Hashable, Codable, Sendable {
    public struct SubAttribute: RawRepresentable, Hashable, Codable, Sendable {
        public let rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }
    }

    /// How the game's English text refers to the agent: "she", "he" or "they".
    public struct Pronoun: RawRepresentable, Hashable, Codable, Sendable {
        public static let she = Pronoun(rawValue: "she")
        public static let he = Pronoun(rawValue: "he")
        public static let they = Pronoun(rawValue: "they")

        public let rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }
    }

    public let id: AgentID
    public let name: String
    public let fullName: String
    public let pronoun: Pronoun?
    public let rarity: Rarity
    public let specialty: Specialty
    public let attribute: Attribute
    public let subAttribute: SubAttribute?
    public let faction: String?
    public let portrait: URL
    public let circleIcon: URL
    public internal(set) var artFace: AgentArtFace?
}

extension CatalogAgent {
    private enum CodingKeys: String, CodingKey {
        case id, name, fullName, pronoun, rarity, specialty, attribute, subAttribute, faction, portrait, circleIcon, artFace
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(AgentID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        fullName = try c.decode(String.self, forKey: .fullName)
        pronoun = try? c.decodeIfPresent(Pronoun.self, forKey: .pronoun)
        rarity = try c.decode(Rarity.self, forKey: .rarity)
        specialty = try c.decode(Specialty.self, forKey: .specialty)
        attribute = try c.decode(Attribute.self, forKey: .attribute)
        subAttribute = try? c.decodeIfPresent(SubAttribute.self, forKey: .subAttribute)
        faction = try? c.decodeIfPresent(String.self, forKey: .faction)
        portrait = try c.decode(URL.self, forKey: .portrait)
        circleIcon = try c.decode(URL.self, forKey: .circleIcon)
        artFace = try? c.decodeIfPresent(AgentArtFace.self, forKey: .artFace)
    }
}

public struct ComingAgent: Hashable, Codable, Sendable {
    public let name: String
    public let agentID: AgentID?
    public let rarity: Rarity?
    public let specialty: Specialty?
    public let attribute: Attribute?
    public let faction: String?
    public let expectedRelease: GameDay?
}

extension ComingAgent {
    private enum CodingKeys: String, CodingKey {
        case name, agentID, rarity, specialty, attribute, faction, expectedRelease
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        agentID = try c.decodeIfPresent(AgentID.self, forKey: .agentID)
        rarity = try? c.decodeIfPresent(Rarity.self, forKey: .rarity)
        specialty = try? c.decodeIfPresent(Specialty.self, forKey: .specialty)
        attribute = try? c.decodeIfPresent(Attribute.self, forKey: .attribute)
        faction = try? c.decodeIfPresent(String.self, forKey: .faction)
        expectedRelease = try? c.decodeIfPresent(GameDay.self, forKey: .expectedRelease)
    }
}
