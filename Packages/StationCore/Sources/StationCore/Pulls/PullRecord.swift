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
    let timeReferenceInterval: Double

    @inline(__always)
    public var time: Date { Date(timeIntervalSinceReferenceDate: timeReferenceInterval) }

    public init(id: PullID, channel: SignalChannel, itemID: Int, name: String, kind: PullItemKind, rarity: Rarity,
                time: Date) {
        self.id = id
        self.channel = channel
        self.itemID = itemID
        self.name = name
        self.kind = kind
        self.rarity = rarity
        self.timeReferenceInterval = time.timeIntervalSinceReferenceDate
    }

    @inline(__always)
    init(id: PullID, channel: SignalChannel, itemID: Int, name: String, kind: PullItemKind, rarity: Rarity,
         timeReferenceInterval: Double) {
        self.id = id
        self.channel = channel
        self.itemID = itemID
        self.name = name
        self.kind = kind
        self.rarity = rarity
        self.timeReferenceInterval = timeReferenceInterval
    }

    private enum CodingKeys: String, CodingKey {
        case id, channel, itemID, name, kind, rarity, time
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(PullID.self, forKey: .id)
        channel = try c.decode(SignalChannel.self, forKey: .channel)
        itemID = try c.decode(Int.self, forKey: .itemID)
        name = try c.decode(String.self, forKey: .name)
        kind = try c.decode(PullItemKind.self, forKey: .kind)
        rarity = try c.decode(Rarity.self, forKey: .rarity)
        timeReferenceInterval = try c.decode(Date.self, forKey: .time).timeIntervalSinceReferenceDate
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(channel, forKey: .channel)
        try c.encode(itemID, forKey: .itemID)
        try c.encode(name, forKey: .name)
        try c.encode(kind, forKey: .kind)
        try c.encode(rarity, forKey: .rarity)
        try c.encode(time, forKey: .time)
    }
}
