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
        let rankByte: UInt8
        switch rarity {
        case .s: rankByte = 0x53 // 'S'
        case .a: rankByte = 0x41 // 'A'
        default: return nil
        }
        let name = icon.lastPathComponent
        let utf8 = name.utf8
        // Exact format: "Weapon_" (7) + rank (1) + "_" (1) + 4 ASCII digits (4) + ".png" (4) = 17 bytes.
        guard utf8.count == 17, name.hasPrefix("Weapon_"), name.hasSuffix(".png") else { return nil }
        var idx = utf8.index(utf8.startIndex, offsetBy: 7)
        guard utf8[idx] == rankByte else { return nil }
        idx = utf8.index(after: idx)
        guard utf8[idx] == 0x5F else { return nil } // '_'
        var id = 0
        for _ in 0..<4 {
            idx = utf8.index(after: idx)
            let b = utf8[idx]
            guard b >= 0x30 && b <= 0x39 else { return nil }
            id = id * 10 + Int(b - 0x30)
        }
        return AgentID(id)
    }
}
