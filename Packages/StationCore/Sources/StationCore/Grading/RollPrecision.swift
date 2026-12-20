import Foundation

public enum RollPrecision: String, Codable, CaseIterable, Comparable, Sendable {
    case ungradedHoYoLABOnly
    case inferredFixedStep
    case exactEnka

    private var rank: Int {
        switch self {
        case .ungradedHoYoLABOnly: 0
        case .inferredFixedStep: 1
        case .exactEnka: 2
        }
    }

    public static func < (lhs: RollPrecision, rhs: RollPrecision) -> Bool {
        lhs.rank < rhs.rank
    }
}
