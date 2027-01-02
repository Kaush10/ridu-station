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

    public static func closestUpgrades(in grades: [AgentID: BuildGrade]) -> [AgentID] {
        let candidates = grades.compactMap { agent, grade in
            grade.report?.rollsToNextTier.map { (rolls: $0, agent: agent) }
        }
        return candidates.sorted { ($0.rolls, $0.agent) < ($1.rolls, $1.agent) }.prefix(3).map(\.agent)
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
        case zero = "ZERO"

        @inline(__always)
        public init(score: Double) {
            if score >= 0.88 { self = .zero }
            else if score >= 0.80 { self = .god }
            else if score >= 0.71 { self = .sss }
            else if score >= 0.62 { self = .ss }
            else if score >= 0.52 { self = .s }
            else if score >= 0.40 { self = .a }
            else { self = .b }
        }

        @inline(__always)
        public var minimumScore: Double {
            switch self {
            case .zero: 0.88
            case .god: 0.80
            case .sss: 0.71
            case .ss: 0.62
            case .s: 0.52
            case .a: 0.40
            case .b: 0
            }
        }

        @inline(__always)
        public var rank: Int {
            switch self {
            case .b: 0
            case .a: 1
            case .s: 2
            case .ss: 3
            case .sss: 4
            case .god: 5
            case .zero: 6
            }
        }

        public static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.rank < rhs.rank }
    }

    public enum SetFit: String, Codable, Sendable {
        case preferred
        case unguided
        case offProfile
        case missing
    }

    public struct KitTarget: Hashable, Sendable {
        public let requirement: KitRequirement
        public let current: Double
        public let target: Double
        public let remaining: Double
        public let progress: Double

        public var isMet: Bool { remaining == 0 }
        public var stat: StatKind { requirement.stat }
        public var reason: String { requirement.label }

        public init(requirement: KitRequirement, evaluation: KitRequirement.Evaluation) {
            self.requirement = requirement
            current = evaluation.total
            target = evaluation.target
            remaining = evaluation.remaining
            progress = evaluation.progress
        }
    }

    public struct Slot: Hashable, Sendable {
        public let slot: DiscSlot
        public let main: StatAmount
        public let reading: DiscRollSteps.Reading
        /// Credited effective rolls toward the agent build total (after any build-wide overcap/diminishing).
        public let effectiveRolls: Double
        /// Set-agnostic weighted S-rank rolls strictly against the wearing agent's stat weights.
        public let discEffectiveRolls: Double
        /// Four starting lines at the highest eligible weights, plus five upgrades to the best line.
        /// A disc's main stat is ineligible as a substat.
        public let theoreticalMaxWeightedRolls: Double
        public var calibratedCeiling: Double { theoreticalMaxWeightedRolls }

        /// Set-agnostic completion score (0...1) for this individual disc.
        public let score: Double
        /// Set-agnostic grade for this individual disc against the wearing agent's weights.
        public let tier: Tier

        public var headroom: Double { calibratedCeiling - effectiveRolls }

        public init(slot: DiscSlot, main: StatAmount, reading: DiscRollSteps.Reading,
                    effectiveRolls: Double, discEffectiveRolls: Double? = nil,
                    theoreticalMaxWeightedRolls: Double) {
            self.slot = slot
            self.main = main
            self.reading = reading
            self.effectiveRolls = effectiveRolls
            let raw = discEffectiveRolls ?? effectiveRolls
            self.discEffectiveRolls = raw
            self.theoreticalMaxWeightedRolls = theoreticalMaxWeightedRolls
            let ratio = theoreticalMaxWeightedRolls > 0 ? raw / theoreticalMaxWeightedRolls : 0
            score = ratio.isFinite ? min(1, max(0, ratio)) : 0
            tier = Tier(score: score)
        }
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
        case kitRequirementMet(KitRequirement, total: Double)
        case offRoleMainStat(DiscSlot, StatKind, optimal: Set<StatKind>)
        case fourPieceDocked(equippedSetID: Int?, fit: SetFit, preferred: Set<Int>, undockedTier: Tier, dockedTier: Tier)
    }

    public struct Report: Hashable, Sendable {
        public let roleClass: RoleClass
        public let precision: RollPrecision
        public let slots: [Slot]
        public let adjustments: [Adjustment]
        public let diagnostics: [Diagnostic]
        public let coreStats: [StatKind]
        public let kitTargets: [KitTarget]
        public let effectiveRolls: Double
        /// Sum of the six level-15 S-rank slot maxima, before overcaps and build-fit adjustments.
        public let theoreticalMaxWeightedRolls: Double
        public var calibratedCeiling: Double { theoreticalMaxWeightedRolls }
        /// Pure disc roll + main-stat + 2pc stat-diff score (0...1), before kit attainment floor or 4pc dock.
        public let discScore: Double
        /// True when hitting kit threshold(s) lifted the build to the healthy floor.
        public let kitFloorApplied: Bool
        public let fourPieceFit: SetFit
        /// True when a missing or off-profile 4-piece set docked the overall agent letter grade.
        public let fourPieceDocked: Bool
        /// Overall tier earned by disc rolls + kit attainment before any 4-piece set dock.
        public let undockedTier: Tier
        /// Final agent completion score (0...1), aligned with `tier`.
        public let score: Double
        public let tier: Tier

        init(roleClass: RoleClass, slots: [Slot], adjustments: [Adjustment], diagnostics: [Diagnostic],
             coreStats: [StatKind] = [], kitTargets: [KitTarget] = [],
             fourPieceSetID: Int? = nil, fourPieceFit: SetFit = .unguided,
             preferredFourPiece: Set<Int> = [], offRoleMainPenalty: Double = 0) {
            self.roleClass = roleClass
            self.slots = slots
            self.adjustments = adjustments
            self.coreStats = coreStats
            self.kitTargets = kitTargets
            self.fourPieceFit = fourPieceFit
            var minPrecision: RollPrecision?
            var totalEffective = 0.0
            var totalCeiling = 0.0
            for slot in slots {
                let p = slot.reading.precision
                if let current = minPrecision {
                    if p < current { minPrecision = p }
                } else {
                    minPrecision = p
                }
                totalEffective += slot.effectiveRolls
                totalCeiling += slot.theoreticalMaxWeightedRolls
            }
            precision = minPrecision ?? .ungradedHoYoLABOnly
            effectiveRolls = totalEffective
            theoreticalMaxWeightedRolls = totalCeiling

            var totalAdjustment = 0.0
            for adj in adjustments { totalAdjustment += adj.effectiveRolls }
            let rawScore = totalCeiling > 0 ? (totalEffective + totalAdjustment) / totalCeiling : 0
            discScore = rawScore.isFinite ? min(1, max(0, rawScore)) : 0

            let kitFloor: Double
            if !kitTargets.isEmpty {
                var anyMet = false
                var progressSum = 0.0
                for target in kitTargets {
                    if target.isMet { anyMet = true }
                    progressSum += target.progress
                }
                if anyMet {
                    let attainment = progressSum / Double(kitTargets.count)
                    kitFloor = max(0, GradingCalibration.kitMetFloor * attainment - offRoleMainPenalty)
                } else {
                    kitFloor = 0
                }
            } else {
                kitFloor = 0
            }
            kitFloorApplied = kitFloor > discScore
            let preDockScore = max(discScore, kitFloor)
            let preDockTier = Tier(score: preDockScore)
            undockedTier = preDockTier

            let isDocked = fourPieceFit == .missing || fourPieceFit == .offProfile
            fourPieceDocked = isDocked
            if isDocked {
                let docked: Tier = preDockTier <= .a ? .b : .a
                tier = docked
                score = min(preDockScore, GradingCalibration.dockedScoreCap(for: docked))
                var finalDiagnostics = diagnostics
                finalDiagnostics.append(
                    .fourPieceDocked(equippedSetID: fourPieceSetID, fit: fourPieceFit,
                                     preferred: preferredFourPiece, undockedTier: preDockTier, dockedTier: docked)
                )
                self.diagnostics = finalDiagnostics
            } else {
                tier = preDockTier
                score = preDockScore
                self.diagnostics = diagnostics
            }
        }

        public var rollsToNextTier: Double? {
            guard !fourPieceDocked, calibratedCeiling > 0,
                  let nextFloor = GradingCalibration.tierFloors.last(where: { $0.0 > tier })?.1 else { return nil }
            return (nextFloor - discScore) * calibratedCeiling
        }

        public var allKitTargetsMet: Bool {
            !kitTargets.isEmpty && kitTargets.allSatisfy(\.isMet)
        }

        public var weakestSlot: Slot {
            guard let first = slots.first else {
                return Slot(slot: .one, main: StatAmount(.flatHP, 0),
                            reading: .ungraded(.missingSubstats),
                            effectiveRolls: 0, theoreticalMaxWeightedRolls: 0)
            }
            return slots.dropFirst().reduce(first) { $1.headroom > $0.headroom ? $1 : $0 }
        }

        public var badges: [String] {
            diagnostics.compactMap {
                guard case .kitRequirementMet(let requirement, _) = $0, requirement.aboveTargetCredit != nil else { return nil }
                return "\(requirement.stat.rawValue.uppercased()) cap reached"
            }
        }

        public var ceilingLabel: String {
            "\(GradingFormat.oneDecimal(effectiveRolls)) / \(GradingFormat.oneDecimal(calibratedCeiling)) eff. rolls · "
                + "\(roleClass.displayName) ceiling"
        }
    }
}
