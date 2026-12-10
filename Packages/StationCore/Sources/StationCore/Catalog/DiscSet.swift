import Foundation

public struct DiscSet: Hashable, Codable, Sendable {
    public struct TwoPiece: Hashable, Codable, Sendable {
        public let text: String
        public let stat: StatAmount?

        private enum CodingKeys: String, CodingKey { case text, stat }
        private enum AmountKeys: String, CodingKey { case stat, value }

        public init(text: String, stat: StatAmount?) {
            self.text = text
            self.stat = stat
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            text = try c.decode(String.self, forKey: .text)
            if c.contains(.stat), try !c.decodeNil(forKey: .stat) {
                let amount = try c.nestedContainer(keyedBy: AmountKeys.self, forKey: .stat)
                let name = try amount.decode(String.self, forKey: .stat)
                let value = try amount.decode(Double.self, forKey: .value)
                stat = StatKind(rawValue: name).map { StatAmount($0, value) }
            } else {
                stat = nil
            }
        }
    }

    public struct CleanupDomain: RawRepresentable, Hashable, Codable, Sendable, CustomStringConvertible {
        public let rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        public var description: String { rawValue }
    }

    public let id: Int
    public let name: String
    public let twoPiece: TwoPiece
    public let fourPiece: String
    public let routineCleanup: CleanupDomain
    public internal(set) var iconURL: URL?
}
