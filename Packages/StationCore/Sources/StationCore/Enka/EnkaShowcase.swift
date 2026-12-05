import Foundation

public struct EnkaShowcase: Hashable, Codable, Sendable {
    public struct Player: Hashable, Codable, Sendable {
        public let uid: GameUID
        public let nickname: String
        public let interKnotLevel: Int
        public let signature: String
        public let profilePictureID: Int?
        public let namecardID: Int?
        public let mainCharacterID: Int?
    }

    public let player: Player
    public let builds: [AgentBuild]
    public let unresolvedAgents: [AgentID]
    public let refreshesAt: Date
}

public enum EnkaError: Error, Hashable, Sendable {
    case invalidUID
    case playerNotFound
    case unavailable
    case rateLimited
    case serverError(status: Int)
    case unexpectedStatus(Int)
    case offline
    case network(URLError.Code)
    case malformedResponse
}
