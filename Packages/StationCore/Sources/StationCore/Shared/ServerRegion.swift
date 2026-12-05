import Foundation

public enum ServerRegion: String, Codable, CaseIterable, Sendable {
    case america = "prod_gf_us"
    case europe = "prod_gf_eu"
    case asia = "prod_gf_jp"
    case twHKMO = "prod_gf_sg"

    public var serverID: String { rawValue }

    public var utcOffsetSeconds: Int {
        switch self {
        case .america: -5 * 3600
        case .europe: 1 * 3600
        case .asia, .twHKMO: 8 * 3600
        }
    }

    public var timeZone: TimeZone { TimeZone(secondsFromGMT: utcOffsetSeconds)! }

    public var clock: GameClock { GameClock(utcOffsetSeconds: utcOffsetSeconds) }
}

public struct GameUID: RawRepresentable, Hashable, Codable, CodingKeyRepresentable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init?(rawValue: String) {
        guard (8...11).contains(rawValue.count), rawValue.allSatisfy(\.isASCIIDigit) else { return nil }
        self.rawValue = rawValue
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let uid = GameUID(rawValue: raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a ZZZ UID"))
        }
        self = uid
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public var codingKey: CodingKey { StringCodingKey(stringValue: rawValue) }

    public init?<T: CodingKey>(codingKey: T) {
        self.init(rawValue: codingKey.stringValue)
    }

    public var description: String { rawValue }

    public var region: ServerRegion? {
        switch rawValue.prefix(2) {
        case "10": .america
        case "13": .asia
        case "15": .europe
        case "17": .twHKMO
        default: nil
        }
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
