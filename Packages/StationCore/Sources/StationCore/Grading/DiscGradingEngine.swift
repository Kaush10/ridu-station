import Foundation

public enum DiscGradingEngine {
    public static func grade(_ build: AgentBuild, profile: AgentBuildProfile?) -> BuildGrade {
        let discs = build.discs
        guard discs.count == DiscSlot.allCases.count, build.level > 1 else {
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
        return .graded(BuildGrade.Report(
            roleClass: profile.roleClass, slots: slots,
            adjustments: mainStats.map(\.adjustment) + setAdjustments(discs, profile: profile, ceiling: ceiling),
            diagnostics: credit.diagnostics + mainStats.compactMap(\.diagnostic)))
    }

    private static func sRankEquivalentRolls(_ disc: DriveDisc, _ reading: DiscRollSteps.Reading) -> [StatKind: Double] {
        guard let rarity = disc.rarity else { return [:] }
        return Dictionary(reading.rolls.map { stat, count in
            (stat, Double(count) * DiscRollSteps.sRankEquivalent(stat, rarity: rarity))
        }, uniquingKeysWith: { _, latest in latest })
    }

    private static func slot(_ disc: DriveDisc, reading: DiscRollSteps.Reading, sRankRolls: [StatKind: Double],
                             profile: AgentBuildProfile, credit: GradingCredit) -> BuildGrade.Slot {
        let effective = sRankRolls.reduce(0.0) { total, entry in
            total + profile.weight(of: entry.key) * credit.multiplier(for: entry.key) * entry.value
        }
        let ranked = DiscSlot.substatPool.subtracting([disc.main.stat]).map(profile.weight(of:)).sorted(by: >)
        let topFour = Array(ranked.prefix(4))
        let best = topFour.first ?? 0
        return BuildGrade.Slot(
            slot: disc.slot, main: disc.main, reading: reading, effectiveRolls: effective,
            theoreticalMaxWeightedRolls: 6 * best + topFour.dropFirst().reduce(0, +),
            calibratedCeiling: topFour.reduce(0, +) * GradingCalibration.ceilingFactor)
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

    private static func setAdjustments(_ discs: [DriveDisc], profile: AgentBuildProfile, ceiling: Double)
        -> [BuildGrade.Adjustment] {
        let counts = Dictionary(grouping: discs, by: \.setID).mapValues(\.count)
        let fourPieceSet = counts.first { $0.value >= 4 }?.key
        let fourPieceFit: BuildGrade.SetFit = switch fourPieceSet {
        case nil: .missing
        case .some where profile.preferredFourPiece.isEmpty: .unguided
        case .some(let id) where profile.preferredFourPiece.contains(id): .preferred
        case .some: .offProfile
        }
        let twoPieceSets = counts.filter { $0.value >= 2 && $0.key != fourPieceSet }.keys.sorted()
        let valued = twoPieceSets.first(where: profile.preferredTwoPiece.contains)
        let twoPiece: (Int?, BuildGrade.SetFit) = valued.map { ($0, .preferred) }
            ?? twoPieceSets.first.map { ($0, .offProfile) } ?? (nil, .missing)
        return [
            BuildGrade.Adjustment(reason: .fourPiece(setID: fourPieceSet, fourPieceFit),
                                  effectiveRolls: 0 - GradingCalibration.fourPiecePenalty(fourPieceFit) * ceiling),
            BuildGrade.Adjustment(reason: .twoPiece(setID: twoPiece.0, twoPiece.1),
                                  effectiveRolls: 0 - GradingCalibration.twoPiecePenalty(twoPiece.1) * ceiling),
        ]
    }
}
