import Foundation

public struct AgentID: RawRepresentable, Hashable, Comparable, Codable, CodingKeyRepresentable, Sendable,
    CustomStringConvertible {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public init(_ rawValue: Int) {
        self.rawValue = rawValue
    }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(Int.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static func < (lhs: AgentID, rhs: AgentID) -> Bool { lhs.rawValue < rhs.rawValue }

    public var description: String { String(rawValue) }
}

public enum Rarity: String, Codable, CaseIterable, Comparable, Sendable {
    case unknown = "?"
    case b = "B"
    case a = "A"
    case s = "S"

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let value = try c.decode(String.self)
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Empty rarity")
        }
        self = Self(rawValue: value) ?? .unknown
    }

    static func known(_ wire: String) -> Rarity? {
        guard let rarity = Self(rawValue: wire), rarity != .unknown else { return nil }
        return rarity
    }

    @inline(__always)
    private var sortRank: Int {
        switch self {
        case .unknown: 0
        case .b: 1
        case .a: 2
        case .s: 3
        }
    }

    @inline(__always)
    public func hash(into hasher: inout Hasher) {
        hasher.combine(sortRank)
    }

    @inline(__always)
    public static func < (lhs: Rarity, rhs: Rarity) -> Bool {
        lhs.sortRank < rhs.sortRank
    }
}

public struct Specialty: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let attack = Specialty(rawValue: "Attack")
    public static let stun = Specialty(rawValue: "Stun")
    public static let anomaly = Specialty(rawValue: "Anomaly")
    public static let support = Specialty(rawValue: "Support")
    public static let defense = Specialty(rawValue: "Defense")
    public static let rupture = Specialty(rawValue: "Rupture")
    public static let armorer = Specialty(rawValue: "Armorer")
}

public struct Attribute: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let physical = Attribute(rawValue: "Physical")
    public static let fire = Attribute(rawValue: "Fire")
    public static let ice = Attribute(rawValue: "Ice")
    public static let electric = Attribute(rawValue: "Electric")
    public static let ether = Attribute(rawValue: "Ether")
    public static let lumiflux = Attribute(rawValue: "Lumiflux")
    public static let wind = Attribute(rawValue: "Wind")
}
