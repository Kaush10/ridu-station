import Foundation

public struct PullID: RawRepresentable, Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public init?(_ text: String) {
        guard let value = UInt64(text) else { return nil }
        rawValue = value
    }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let id = PullID(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a pull id"))
        }
        self = id
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    public static func < (lhs: PullID, rhs: PullID) -> Bool { lhs.rawValue < rhs.rawValue }

    public var description: String { String(rawValue) }
}

public struct PullRecord: Hashable, Codable, Sendable, Identifiable {
    public let id: PullID
    public let channel: SignalChannel
    public let itemID: Int
    public let name: String
    public let kind: PullItemKind
    public let rarity: Rarity
    public let time: Date

    public init(id: PullID, channel: SignalChannel, itemID: Int, name: String, kind: PullItemKind, rarity: Rarity,
                time: Date) {
        self.id = id
        self.channel = channel
        self.itemID = itemID
        self.name = name
        self.kind = kind
        self.rarity = rarity
        self.time = time
    }
}
