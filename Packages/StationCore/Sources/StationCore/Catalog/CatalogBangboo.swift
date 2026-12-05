import Foundation

public struct CatalogBangboo: Hashable, Codable, Sendable {
    public let id: Int?
    public let name: String
    public let rarity: Rarity
    public let attribute: Attribute?
    public let faction: String?
    public let portrait: URL?
}

public struct CatalogWEngine: Hashable, Codable, Sendable {
    public let id: Int
    public let name: String
    public let rarity: Rarity
    public let specialty: Specialty
    public let icon: URL

    /// Enka names an S-rank W-Engine's icon after the agent it was made for: `Weapon_S_1161.png` is Lighter's.
    public var signatureAgent: AgentID? {
        guard rarity == .s,
              let match = icon.lastPathComponent.wholeMatch(of: /Weapon_S_([0-9]{4})\.png/),
              let id = Int(match.1)
        else { return nil }
        return AgentID(id)
    }
}
