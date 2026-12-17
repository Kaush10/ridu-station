import Foundation

public struct CatalogBangboo: Hashable, Codable, Sendable {
    public let id: Int?
    public let name: String
    public let rarity: Rarity
    public let attribute: Attribute?
    public let faction: String?
    public let portrait: URL?
}

extension CatalogBangboo {
    private enum CodingKeys: String, CodingKey {
        case id, name, rarity, attribute, faction, portrait
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(Int.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        rarity = try c.decode(Rarity.self, forKey: .rarity)
        attribute = try? c.decodeIfPresent(Attribute.self, forKey: .attribute)
        faction = try? c.decodeIfPresent(String.self, forKey: .faction)
        portrait = try? c.decodeIfPresent(URL.self, forKey: .portrait)
    }
}

public struct CatalogWEngine: Hashable, Codable, Sendable {
    public let id: Int
    public let name: String
    public let rarity: Rarity
    public let specialty: Specialty
    public let icon: URL

    /// Enka labels signature icons with the agent ID, for example `Weapon_S_1161.png`.
    public var signatureAgent: AgentID? {
        guard let match = icon.lastPathComponent.wholeMatch(of: /Weapon_([AS])_([0-9]{4})\.png/),
              rarity.rawValue == match.1, let id = Int(match.2)
        else { return nil }
        return AgentID(id)
    }
}
