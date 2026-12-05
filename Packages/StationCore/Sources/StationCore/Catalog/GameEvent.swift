import Foundation

public enum EventKind: Hashable, Codable, Sendable {
    public enum DoubleDrop: String, Hashable, Codable, Sendable {
        case areaPatrol
        case combatSimulation
        case routineCleanup
    }

    case doubleDrop(DoubleDrop)
    case login
    case combat
    case minigame
    case shop
    case story
    case other
}

public struct GameEvent: Hashable, Codable, Sendable {
    public let id: String
    public let name: String
    public let kind: EventKind
    public let window: EventWindow
    public let rewards: [String]
    public let summary: String
    public let cover: URL?
}

extension GameEvent {
    public var start: EventTime { window.start }
    public var end: EventTime { window.end }
}
