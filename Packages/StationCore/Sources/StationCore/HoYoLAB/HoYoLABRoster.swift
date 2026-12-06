import Foundation

public struct HoYoLABAgentSummary: Hashable, Codable, Sendable {
    public let id: AgentID
    public let name: String
    public let level: Int
    public let mindscape: Int
    public let rarity: Rarity?
    public let attribute: Attribute?
    public let specialty: Specialty?
    public let portraitURL: URL?

    public init(id: AgentID, name: String, level: Int, mindscape: Int, rarity: Rarity?, attribute: Attribute?,
                specialty: Specialty?, portraitURL: URL? = nil) {
        self.id = id
        self.name = name
        self.level = level
        self.mindscape = mindscape
        self.rarity = rarity
        self.attribute = attribute
        self.specialty = specialty
        self.portraitURL = portraitURL
    }
}

public struct HoYoLABBangboo: Hashable, Codable, Sendable {
    public let id: Int
    public let name: String
    public let rarity: Rarity?
    public let level: Int
    public let rank: Int

    public init(id: Int, name: String, rarity: Rarity?, level: Int, rank: Int) {
        self.id = id
        self.name = name
        self.rarity = rarity
        self.level = level
        self.rank = rank
    }
}

public struct HoYoLABAccountStats: Hashable, Codable, Sendable {
    public let activeDays: Int
    public let agentsOwned: Int
    public let bangboosOwned: Int
    public let achievements: Int
    public let shiyuFrontiers: Int
    public let reputation: String
    public let avatarURL: URL?

    public init(activeDays: Int, agentsOwned: Int, bangboosOwned: Int, achievements: Int, shiyuFrontiers: Int,
                reputation: String, avatarURL: URL? = nil) {
        self.activeDays = activeDays
        self.agentsOwned = agentsOwned
        self.bangboosOwned = bangboosOwned
        self.achievements = achievements
        self.shiyuFrontiers = shiyuFrontiers
        self.reputation = reputation
        self.avatarURL = avatarURL
    }
}

enum HoYoLABGameCodes {
    // HoYoLAB element_type and avatar_profession codes (genshin.py models/zzz/character.py).
    static let attributes: [Int: Attribute] = [
        200: .physical, 201: .fire, 202: .ice, 203: .electric, 204: .wind, 205: .ether,
    ]
    static let specialties: [Int: Specialty] = [
        1: .attack, 2: .stun, 3: .anomaly, 4: .support, 5: .defense, 6: .rupture, 7: .armorer,
    ]
}
