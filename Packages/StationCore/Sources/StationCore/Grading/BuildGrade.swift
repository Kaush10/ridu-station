import Foundation

public enum BuildGrade: Hashable, Sendable {
    case graded(Report)
    case unbuilt(discCount: Int, agentLevel: Int)
    case ungraded([DiscSlot: DiscRollSteps.Reading])
    case noProfile

    public var report: Report? {
        guard case .graded(let report) = self else { return nil }
        return report
    }

    public static func rosterTier(_ grades: [BuildGrade]) -> Tier? {
        let scores = grades.compactMap(\.report?.score)
        guard !scores.isEmpty else { return nil }
        return Tier(score: scores.reduce(0, +) / Double(scores.count))
    }
}

extension BuildGrade {
    public enum Tier: String, Codable, CaseIterable, Comparable, Sendable {
        case b = "B"
        case a = "A"
        case s = "S"
        case ss = "SS"
        case sss = "SSS"
        case god = "GOD"

        public init(score: Double) {
            self = GradingCalibration.tierFloors.first { score >= $0.1 }?.0 ?? .b
        }

        public var rank: Int { Self.allCases.firstIndex(of: self)! }

        public static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.rank < rhs.rank }
    }

    public enum SetFit: String, Codable, Sendable {
        case preferred
        case unguided
        case offProfile
        case missing
    }

    public struct Slot: Hashable, Sendable {
        public let slot: DiscSlot
        public let main: StatAmount
        public let reading: DiscRollSteps.Reading
        public let effectiveRolls: Double
        public let theoreticalMaxWeightedRolls: Double
        public let calibratedCeiling: Double

        public var headroom: Double { calibratedCeiling - effectiveRolls }
    }

    public struct Adjustment: Hashable, Sendable {
        public enum Reason: Hashable, Sendable {
            case mainStat(DiscSlot, StatKind, AgentBuildProfile.MainStatFit)
            case fourPiece(setID: Int?, SetFit)
            case twoPiece(setID: Int?, SetFit)
        }

        public let reason: Reason
        public let effectiveRolls: Double
    }

    public enum Diagnostic: Hashable, Sendable {
        case overcapped(StatKind, total: Double, limit: Double, deadRolls: Double)
        case breakpointReached(AgentBuildProfile.Breakpoint, total: Double)
        case offRoleMainStat(DiscSlot, StatKind, optimal: Set<StatKind>)
    }

    public struct Report: Hashable, Sendable {
        public let roleClass: RoleClass
        public let precision: RollPrecision
        public let slots: [Slot]
        public let adjustments: [Adjustment]
        public let diagnostics: [Diagnostic]
        public let effectiveRolls: Double
        public let theoreticalMaxWeightedRolls: Double
        public let calibratedCeiling: Double
        public let score: Double
        public let tier: Tier

        init(roleClass: RoleClass, slots: [Slot], adjustments: [Adjustment], diagnostics: [Diagnostic]) {
            self.roleClass = roleClass
            self.slots = slots
            self.adjustments = adjustments
            self.diagnostics = diagnostics
            precision = slots.map(\.reading.precision).min() ?? .ungradedHoYoLABOnly
            effectiveRolls = slots.map(\.effectiveRolls).reduce(0, +)
            theoreticalMaxWeightedRolls = slots.map(\.theoreticalMaxWeightedRolls).reduce(0, +)
            calibratedCeiling = slots.map(\.calibratedCeiling).reduce(0, +)
            score = (effectiveRolls + adjustments.map(\.effectiveRolls).reduce(0, +)) / calibratedCeiling
            tier = Tier(score: score)
        }

        public var weakestSlot: Slot {
            slots.dropFirst().reduce(slots[0]) { $1.headroom > $0.headroom ? $1 : $0 }
        }

        public var badges: [String] {
            diagnostics.compactMap {
                guard case .breakpointReached(let breakpoint, _) = $0 else { return nil }
                return breakpoint.badge
            }
        }

        public var ceilingLabel: String {
            "\(GradingFormat.oneDecimal(effectiveRolls)) / \(GradingFormat.whole(calibratedCeiling)) eff. rolls · "
                + "\(roleClass.displayName) ceiling"
        }
    }
}
