import Foundation

public enum RollPrecision: String, Codable, CaseIterable, Comparable, Sendable {
    case ungradedHoYoLABOnly
    case inferredFixedStep
    case exactEnka

    public static func < (lhs: RollPrecision, rhs: RollPrecision) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}
