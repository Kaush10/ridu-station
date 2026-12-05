import Foundation

public struct DiscSet: Hashable, Codable, Sendable {
    public struct TwoPiece: Hashable, Codable, Sendable {
        public let text: String
        public let stat: StatAmount?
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
}
