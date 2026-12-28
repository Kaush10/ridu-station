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
    // Older cached responses stored resolved and unresolved agents separately.
    let showcaseOrder: [AgentID]?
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

    var circuitCooldownSeconds: TimeInterval? {
        switch self {
        case .unavailable: 120
        case .rateLimited: 60
        case .serverError(status: 503): 60
        default: nil
        }
    }
}

extension EnkaError: CustomStringConvertible, CustomDebugStringConvertible, LocalizedError {
    public var description: String {
        let summary: String = switch self {
        case .invalidUID: "Enka UID is invalid"
        case .playerNotFound: "Enka player not found"
        case .unavailable: "Enka service is temporarily unavailable"
        case .rateLimited: "Enka request rate limited"
        case .serverError(let status): "Enka server error (\(status))"
        case .unexpectedStatus(let status): "Enka unexpected HTTP status (\(status))"
        case .offline: "Enka request failed (offline)"
        case .network(let code): "Enka network error (\(code.rawValue))"
        case .malformedResponse: "Enka response could not be decoded"
        }
        return StationRedactor.redact(summary)
    }

    public var debugDescription: String { description }
    public var errorDescription: String? { description }
}
