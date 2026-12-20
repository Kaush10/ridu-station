import Foundation

public enum DiscGradingEngine {
    /// Grades a single disc strictly against the wearing agent's stat weights and the legal 9-roll
    /// S-rank max for its main stat. Completely set-agnostic.
    public static func gradeDisc(_ disc: DriveDisc, from source: BuildSource,
                                 profile: AgentBuildProfile) -> BuildGrade.Slot? {
        let reading = DiscRollSteps.reading(for: disc, from: source)
        guard reading.precision != .ungradedHoYoLABOnly else { return nil }
        let rolls = sRankEquivalentRolls(disc, reading)
        let rawEffective = rolls.sorted { $0.key.rawValue < $1.key.rawValue }.reduce(0.0) { total, entry in
            total + profile.weight(of: entry.key) * entry.value
        }
        let eligibleWeights = DiscSlot.substatPool.subtracting([disc.main.stat]).map(profile.weight(of:))
        return BuildGrade.Slot(
            slot: disc.slot, main: disc.main, reading: reading,
            effectiveRolls: rawEffective, discEffectiveRolls: rawEffective,
            theoreticalMaxWeightedRolls: GradingCalibration.slotCeiling(eligibleWeights))
    }

    static func hasCompleteSlots(_ discs: [DriveDisc]) -> Bool {
        discs.count == DiscSlot.allCases.count && Set(discs.map(\.slot)).count == DiscSlot.allCases.count
    }

    public static func grade(_ build: AgentBuild, profile: AgentBuildProfile?) -> BuildGrade {
        let discs = build.discs
        guard hasCompleteSlots(discs), build.level > 1 else {
            return .unbuilt(discCount: discs.count, agentLevel: build.level)
        }
        guard let profile else { return .noProfile }
        let readings = discs.map { DiscRollSteps.reading(for: $0, from: build.source) }
        guard !readings.contains(where: { $0.precision == .ungradedHoYoLABOnly }) else {
            return .ungraded(Dictionary(zip(discs.map(\.slot), readings), uniquingKeysWith: { _, latest in latest }))
        }
        let sRankRolls = zip(discs, readings).map(sRankEquivalentRolls)
        let credit = GradingCredit(build: build, profile: profile, sRankRolls: sRankRolls)
        let slots = discs.indices.map { index in
            slot(discs[index], reading: readings[index], sRankRolls: sRankRolls[index], profile: profile, credit: credit)
        }
        let ceiling = slots.map(\.calibratedCeiling).reduce(0, +)
        let mainStats = mainStatAdjustments(discs, profile: profile, ceiling: ceiling)
        let offRoleMainPenalty = mainStats.reduce(0.0) { total, entry in
            if case .mainStat(_, _, .offRole) = entry.adjustment.reason {
                return total + GradingCalibration.penalty(.offRole)
            }
            return total
        }
        let sets = setEvaluation(discs, profile: profile)
        return .graded(BuildGrade.Report(
            roleClass: profile.roleClass, slots: slots,
            adjustments: mainStats.map(\.adjustment) + sets.adjustments,
            diagnostics: credit.diagnostics + mainStats.compactMap(\.diagnostic),
            coreStats: profile.coreStats, kitTargets: credit.kitTargets,
            fourPieceSetID: sets.fourPieceSetID, fourPieceFit: sets.fourPieceFit,
            preferredFourPiece: profile.preferredFourPiece, offRoleMainPenalty: offRoleMainPenalty))
    }

    private static func sRankEquivalentRolls(_ disc: DriveDisc, _ reading: DiscRollSteps.Reading) -> [StatKind: Double] {
        guard let rarity = disc.rarity else { return [:] }
        return Dictionary(reading.rolls.map { stat, count in
            (stat, Double(count) * DiscRollSteps.sRankEquivalent(stat, rarity: rarity))
        }, uniquingKeysWith: { _, latest in latest })
    }

    private static func slot(_ disc: DriveDisc, reading: DiscRollSteps.Reading, sRankRolls: [StatKind: Double],
                             profile: AgentBuildProfile, credit: GradingCredit) -> BuildGrade.Slot {
        let orderedRolls = sRankRolls.sorted { $0.key.rawValue < $1.key.rawValue }
        let discEffective = orderedRolls.reduce(0.0) { total, entry in
            total + profile.weight(of: entry.key) * entry.value
        }
        let effective = orderedRolls.reduce(0.0) { total, entry in
            total + profile.weight(of: entry.key) * credit.multiplier(for: entry.key) * entry.value
        }
        let eligibleWeights = DiscSlot.substatPool.subtracting([disc.main.stat]).map(profile.weight(of:))
        return BuildGrade.Slot(
            slot: disc.slot, main: disc.main, reading: reading,
            effectiveRolls: effective, discEffectiveRolls: discEffective,
            theoreticalMaxWeightedRolls: GradingCalibration.slotCeiling(eligibleWeights))
    }

    private static func mainStatAdjustments(_ discs: [DriveDisc], profile: AgentBuildProfile, ceiling: Double)
        -> [(adjustment: BuildGrade.Adjustment, diagnostic: BuildGrade.Diagnostic?)] {
        discs.compactMap { disc in
            guard let rule = profile.mainStatRule(for: disc.slot) else { return nil }
            let fit = rule.fit(disc.main.stat)
            let adjustment = BuildGrade.Adjustment(reason: .mainStat(disc.slot, disc.main.stat, fit),
                                                   effectiveRolls: 0 - GradingCalibration.penalty(fit) * ceiling)
            let diagnostic: BuildGrade.Diagnostic? = fit == .offRole
                ? .offRoleMainStat(disc.slot, disc.main.stat, optimal: rule.optimal) : nil
            return (adjustment, diagnostic)
        }
    }

    private static func setEvaluation(_ discs: [DriveDisc], profile: AgentBuildProfile)
        -> (fourPieceSetID: Int?, fourPieceFit: BuildGrade.SetFit, adjustments: [BuildGrade.Adjustment]) {
        let counts = Dictionary(grouping: discs, by: \.setID).mapValues(\.count)
        let fourPieceSet = counts.first { $0.value >= 4 }?.key
        let fourPieceFit: BuildGrade.SetFit = switch fourPieceSet {
        case nil: .missing
        case .some where profile.preferredFourPiece.isEmpty: .unguided
        case .some(let id) where profile.preferredFourPiece.contains(id): .preferred
        case .some: .offProfile
        }

        let twoPieceSets = counts.filter { $0.value >= 2 && $0.key != fourPieceSet }.keys.sorted()
        let bestTwoPieceID = twoPieceSets.max { lhs, rhs in
            let leftWeight = GradingCalibration.twoPieceStatWeight(setID: lhs, profile: profile)
            let rightWeight = GradingCalibration.twoPieceStatWeight(setID: rhs, profile: profile)
            return leftWeight != rightWeight ? leftWeight < rightWeight : lhs > rhs
        }
        let idealTwoPiece = GradingCalibration.idealTwoPieceWeight(for: profile)
        let twoPieceFit: BuildGrade.SetFit = switch bestTwoPieceID {
        case nil: .missing
        case .some(let id):
            if GradingCalibration.twoPieceStatWeight(setID: id, profile: profile) >= idealTwoPiece - 1e-9
                || profile.preferredTwoPiece.contains(id) {
                .preferred
            } else if profile.preferredTwoPiece.isEmpty {
                .unguided
            } else {
                .offProfile
            }
        }
        let twoPieceDiff = GradingCalibration.twoPieceRollDiff(setID: bestTwoPieceID, profile: profile)

        // 4pc docks the agent letter grade directly (no fake roll deduction); 2pc is scored purely by real stat diff.
        return (
            fourPieceSetID: fourPieceSet,
            fourPieceFit: fourPieceFit,
            adjustments: [
                BuildGrade.Adjustment(reason: .fourPiece(setID: fourPieceSet, fourPieceFit), effectiveRolls: 0),
                BuildGrade.Adjustment(reason: .twoPiece(setID: bestTwoPieceID, twoPieceFit), effectiveRolls: twoPieceDiff),
            ]
        )
    }
}
