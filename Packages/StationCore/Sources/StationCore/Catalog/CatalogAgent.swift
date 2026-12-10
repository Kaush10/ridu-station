import Foundation

public struct CatalogAgent: Hashable, Codable, Sendable {
    public struct SubAttribute: RawRepresentable, Hashable, Codable, Sendable {
        public let rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }
    }

    public let id: AgentID
    public let name: String
    public let fullName: String
    public let rarity: Rarity
    public let specialty: Specialty
    public let attribute: Attribute
    public let subAttribute: SubAttribute?
    public let faction: String?
    public let portrait: URL
    public let circleIcon: URL
    public internal(set) var artFace: AgentArtFace?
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
