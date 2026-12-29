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

    private static let americaZone = TimeZone(secondsFromGMT: -5 * 3600)!
    private static let europeZone = TimeZone(secondsFromGMT: 1 * 3600)!
    private static let asiaZone = TimeZone(secondsFromGMT: 8 * 3600)!

    public var timeZone: TimeZone {
        switch self {
        case .america: Self.americaZone
        case .europe: Self.europeZone
        case .asia, .twHKMO: Self.asiaZone
        }
    }

    public var clock: GameClock { GameClock(utcOffsetSeconds: utcOffsetSeconds) }
}

public enum GlobalUIDError: Error, Equatable, Sendable {
    case malformed
    case unsupportedServer

    public var message: String {
        switch self {
        case .malformed:
            "Enter a 10-digit global UID."
        case .unsupportedServer:
            GameUID.globalServerErrorMessage
        }
    }
}

public struct GameUID: RawRepresentable, Hashable, Codable, CodingKeyRepresentable, Sendable, CustomStringConvertible {
    public static let globalDigitCount = 10
    public static let globalServerErrorMessage = "Global servers only (America, Europe, Asia, TW/HK/MO)"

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
        guard rawValue.count == Self.globalDigitCount else { return nil }
        return Self.region(forPrefix: rawValue.prefix(2))
    }

    public static func validateGlobal(_ text: String) -> Result<GameUID, GlobalUIDError> {
        let digits = text.filter { !$0.isWhitespace }
        guard !digits.isEmpty, digits.allSatisfy(\.isASCIIDigit) else {
            return .failure(.malformed)
        }
        if digits.count == globalDigitCount, let uid = GameUID(rawValue: digits), uid.region != nil {
            return .success(uid)
        }
        if digits.count == 8 || (9...11).contains(digits.count) {
            return .failure(.unsupportedServer)
        }
        if digits.count >= 2, region(forPrefix: digits.prefix(2)) == nil {
            return .failure(.unsupportedServer)
        }
        return .failure(.malformed)
    }

    private static func region(forPrefix prefix: Substring) -> ServerRegion? {
        switch prefix {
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
