import Foundation

public enum SignalChannel: Int, Codable, CaseIterable, CodingKeyRepresentable, Sendable {
    case exclusive = 2001
    case wEngine = 3001
    case stable = 1001
    case bangboo = 5001

    public static let importOrder: [SignalChannel] = [.exclusive, .wEngine, .stable, .bangboo]

    var baseGachaType: Int { rawValue / 1000 }
}

public enum PullItemKind: String, Codable, CaseIterable, Sendable {
    case agent
    case wEngine
    case bangboo

    public init?(itemID: Int) {
        switch itemID {
        case 1000..<10_000: self = .agent
        case 10_000..<50_000: self = .wEngine
        case 50_000..<60_000: self = .bangboo
        default: return nil
        }
    }
}
