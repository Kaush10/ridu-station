import Foundation

public struct SignalBanner: Hashable, Codable, Sendable {
    public enum Channel: String, Hashable, Codable, Sendable {
        case exclusive
        case wEngine
    }

    public let id: String
    public let name: String
    public let channel: Channel
    public let featuredS: [String]
    public let featuredA: [String]
    public let version: String
    public let phase: Int
    public let window: EventWindow
}
