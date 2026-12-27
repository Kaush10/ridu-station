import Foundation

public enum DiscGradingEngine {
    /// Grades a single disc strictly against the wearing agent's stat weights and the legal 9-roll
    /// S-rank max for its main stat. Completely set-agnostic.
    public static func gradeDisc(_ disc: DriveDisc, from source: BuildSource,
                                 profile: AgentBuildProfile) -> BuildGrade.Slot? {
        let reading = DiscRollSteps.reading(for: disc, from: source)
        guard reading.precision != .ungradedHoYoLABOnly else { return nil }
        let rawEffective = weightedRolls(for: disc, reading: reading, profile: profile, credit: nil).discEffective
        return BuildGrade.Slot(
            slot: disc.slot, main: disc.main, reading: reading,
            effectiveRolls: rawEffective, discEffectiveRolls: rawEffective,
            theoreticalMaxWeightedRolls: GradingCalibration.slotCeiling(excluding: disc.main.stat, profile: profile))
    }

    static func hasCompleteSlots(_ discs: [DriveDisc]) -> Bool {
        guard discs.count == 6 else { return false }
        var mask: UInt8 = 0
        for disc in discs {
            mask |= 1 << disc.slot.rawValue
        }
        return mask == 0b0111_1110
    }

    public static func grade(_ build: AgentBuild, profile: AgentBuildProfile?) -> BuildGrade {
        let discs = build.discs
        guard hasCompleteSlots(discs), build.level > 1 else {
            return .unbuilt(discCount: discs.count, agentLevel: build.level)
        }
        guard let profile else { return .noProfile }
        var readings: [DiscRollSteps.Reading] = []
        readings.reserveCapacity(discs.count)
        var anyUngraded = false
        for disc in discs {
            let r = DiscRollSteps.reading(for: disc, from: build.source)
            if r.precision == .ungradedHoYoLABOnly { anyUngraded = true }
            readings.append(r)
        }
        if anyUngraded {
            var map: [DiscSlot: DiscRollSteps.Reading] = [:]
            map.reserveCapacity(discs.count)
            for idx in discs.indices { map[discs[idx].slot] = readings[idx] }
            return .ungraded(map)
        }
        let credit = GradingCredit(build: build, profile: profile, readings: readings)
        let ceilingTable = GradingCalibration.SlotCeilingTable(profile: profile)
        var slots: [BuildGrade.Slot] = []
        slots.reserveCapacity(discs.count)
        var ceiling = 0.0
        for index in discs.indices {
            let built = slot(discs[index], reading: readings[index], profile: profile, credit: credit,
                             ceilingTable: ceilingTable)
            ceiling += built.calibratedCeiling
            slots.append(built)
        }
        let mainStats = mainStatAdjustments(discs, profile: profile, ceiling: ceiling)
        var offRoleMainPenalty = 0.0
        var adjustments: [BuildGrade.Adjustment] = []
        adjustments.reserveCapacity(mainStats.count + 2)
        var diagnostics = credit.diagnostics
        for entry in mainStats {
            adjustments.append(entry.adjustment)
            if let diag = entry.diagnostic { diagnostics.append(diag) }
            if case .mainStat(_, _, .offRole) = entry.adjustment.reason {
                offRoleMainPenalty += GradingCalibration.penalty(.offRole)
            }
        }
        let sets = setEvaluation(discs, profile: profile)
        adjustments.append(contentsOf: sets.adjustments)
        return .graded(BuildGrade.Report(
            roleClass: profile.roleClass, slots: slots,
            adjustments: adjustments,
            diagnostics: diagnostics,
            coreStats: profile.coreStats, kitTargets: credit.kitTargets,
            fourPieceSetID: sets.fourPieceSetID, fourPieceFit: sets.fourPieceFit,
            preferredFourPiece: profile.preferredFourPiece, offRoleMainPenalty: offRoleMainPenalty))
    }

    private static func weightedRolls(
        for disc: DriveDisc, reading: DiscRollSteps.Reading, profile: AgentBuildProfile, credit: GradingCredit?
    ) -> (effective: Double, discEffective: Double) {
        guard let rarity = disc.rarity else { return (0, 0) }
        let rolls = reading.rolls
        let count = rolls.count
        if count == 0 { return (0, 0) }
        // Fast stack-ordered summation for <= 4 substats to preserve deterministic rawValue addition order.
        if count <= 4 {
            var k0 = StatKind.hp, k1 = StatKind.hp, k2 = StatKind.hp, k3 = StatKind.hp
            var v0 = 0, v1 = 0, v2 = 0, v3 = 0
            var n = 0
            for (stat, c) in rolls {
                switch n {
                case 0: k0 = stat; v0 = c
                case 1: k1 = stat; v1 = c
                case 2: k2 = stat; v2 = c
                default: k3 = stat; v3 = c
                }
                n &+= 1
            }
            if n >= 2 && k1.rawValue < k0.rawValue { swap(&k0, &k1); swap(&v0, &v1) }
            if n >= 3 {
                if k2.rawValue < k1.rawValue { swap(&k1, &k2); swap(&v1, &v2) }
                if k1.rawValue < k0.rawValue { swap(&k0, &k1); swap(&v0, &v1) }
            }
            if n == 4 {
                if k3.rawValue < k2.rawValue { swap(&k2, &k3); swap(&v2, &v3) }
                if k2.rawValue < k1.rawValue { swap(&k1, &k2); swap(&v1, &v2) }
                if k1.rawValue < k0.rawValue { swap(&k0, &k1); swap(&v0, &v1) }
            }
            var discEffective = 0.0
            var effective = 0.0
            @inline(__always)
            func accum(_ stat: StatKind, _ rollCount: Int) {
                let sRolls = Double(rollCount) * DiscRollSteps.sRankEquivalent(stat, rarity: rarity)
                let weighted = profile.weight(of: stat) * sRolls
                discEffective += weighted
                if let credit {
                    effective += weighted * credit.multiplier(for: stat)
                }
            }
            accum(k0, v0)
            if n >= 2 { accum(k1, v1) }
            if n >= 3 { accum(k2, v2) }
            if n == 4 { accum(k3, v3) }
            return (credit == nil ? discEffective : effective, discEffective)
        }
        var discEffective = 0.0
        var effective = 0.0
        for (stat, rollCount) in rolls.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            let sRolls = Double(rollCount) * DiscRollSteps.sRankEquivalent(stat, rarity: rarity)
            let weighted = profile.weight(of: stat) * sRolls
            discEffective += weighted
            if let credit {
                effective += weighted * credit.multiplier(for: stat)
            }
        }
        return (credit == nil ? discEffective : effective, discEffective)
    }

    private static func slot(_ disc: DriveDisc, reading: DiscRollSteps.Reading, profile: AgentBuildProfile,
                             credit: GradingCredit, ceilingTable: GradingCalibration.SlotCeilingTable) -> BuildGrade.Slot {
        let totals = weightedRolls(for: disc, reading: reading, profile: profile, credit: credit)
        return BuildGrade.Slot(
            slot: disc.slot, main: disc.main, reading: reading,
            effectiveRolls: totals.effective, discEffectiveRolls: totals.discEffective,
            theoreticalMaxWeightedRolls: ceilingTable.ceiling(excluding: disc.main.stat))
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
        var counts: [Int: Int] = [:]
        counts.reserveCapacity(4)
        for disc in discs { counts[disc.setID, default: 0] += 1 }
        let fourPieceSet = counts.first { $0.value >= 4 }?.key
        let fourPieceFit: BuildGrade.SetFit = switch fourPieceSet {
        case nil: .missing
        case .some where profile.preferredFourPiece.isEmpty: .unguided
        case .some(let id) where profile.preferredFourPiece.contains(id): .preferred
        case .some: .offProfile
        }

        let idealTwoPiece = GradingCalibration.idealTwoPieceWeight(for: profile)
        var bestTwoPieceID: Int?
        var bestTwoPieceWeight = -Double.infinity
        for (setID, count) in counts where count >= 2 && setID != fourPieceSet {
            let weight = GradingCalibration.twoPieceStatWeight(setID: setID, profile: profile, ideal: idealTwoPiece)
            if bestTwoPieceID == nil || weight > bestTwoPieceWeight || (weight == bestTwoPieceWeight && setID < bestTwoPieceID!) {
                bestTwoPieceID = setID
                bestTwoPieceWeight = weight
            }
        }
        let twoPieceFit: BuildGrade.SetFit = switch bestTwoPieceID {
        case nil: .missing
        case .some(let id):
            if bestTwoPieceWeight >= idealTwoPiece - 1e-9 || profile.preferredTwoPiece.contains(id) {
                .preferred
            } else if profile.preferredTwoPiece.isEmpty {
                .unguided
            } else {
                .offProfile
            }
        }
        let twoPieceDiff: Double = if idealTwoPiece <= 0 {
            0
        } else if bestTwoPieceID == nil {
            -idealTwoPiece * GradingCalibration.twoPieceRollEquivalent
        } else {
            (bestTwoPieceWeight - idealTwoPiece) * GradingCalibration.twoPieceRollEquivalent
        }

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
