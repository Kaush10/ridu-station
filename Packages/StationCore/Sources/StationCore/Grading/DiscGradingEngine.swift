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
            theoreticalMaxWeightedRolls: profile.slotCeilingTable.ceiling(excluding: disc.main.stat))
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
        readings.reserveCapacity(6)
        var anyUngraded = false
        var allExact = build.source == .enka
        for disc in discs {
            let r = DiscRollSteps.reading(for: disc, from: build.source)
            switch r {
            case .exact:
                break
            case .inferred:
                allExact = false
            case .ungraded:
                anyUngraded = true
                allExact = false
            }
            readings.append(r)
        }
        if anyUngraded {
            var map = Dictionary<DiscSlot, DiscRollSteps.Reading>(minimumCapacity: discs.count)
            for idx in discs.indices { map[discs[idx].slot] = readings[idx] }
            return .ungraded(map)
        }
        let credit = allExact
            ? GradingCredit(enkaExactBuild: build, profile: profile)
            : GradingCredit(build: build, profile: profile, readings: readings)
        let ceilingTable = profile.slotCeilingTable
        var slots: [BuildGrade.Slot] = []
        slots.reserveCapacity(6)
        var ceiling = 0.0
        for index in discs.indices {
            let built = slot(discs[index], reading: readings[index], profile: profile, credit: credit,
                             ceilingTable: ceilingTable)
            ceiling += built.calibratedCeiling
            slots.append(built)
        }
        var offRoleMainPenalty = 0.0
        var adjustments: [BuildGrade.Adjustment] = []
        adjustments.reserveCapacity(5)
        var diagnostics = credit.diagnostics
        for disc in discs {
            guard let rule = profile.mainStatRule(for: disc.slot) else { continue }
            let fit = rule.fit(disc.main.stat)
            let penalty = GradingCalibration.penalty(fit)
            adjustments.append(BuildGrade.Adjustment(reason: .mainStat(disc.slot, disc.main.stat, fit),
                                                     effectiveRolls: 0 - penalty * ceiling))
            if fit == .offRole {
                diagnostics.append(.offRoleMainStat(disc.slot, disc.main.stat, optimal: rule.optimal))
                offRoleMainPenalty += GradingCalibration.penalty(.offRole)
            }
        }
        let sets = setEvaluation(discs, profile: profile)
        adjustments.append(sets.fourPieceAdjustment)
        adjustments.append(sets.twoPieceAdjustment)
        return .graded(BuildGrade.Report(
            roleClass: profile.roleClass, slots: slots,
            adjustments: adjustments,
            diagnostics: diagnostics,
            coreStats: profile.coreStats, kitTargets: credit.kitTargets,
            fourPieceSetID: sets.fourPieceSetID, fourPieceFit: sets.fourPieceFit,
            preferredFourPiece: profile.preferredFourPiece, offRoleMainPenalty: offRoleMainPenalty))
    }

    static func slotEffectiveRolls(_ build: AgentBuild, profile: AgentBuildProfile?,
                                   slotMask: UInt8 = 0b0111_1110)
        -> (Double?, Double?, Double?, Double?, Double?, Double?) {
        let discs = build.discs
        guard hasCompleteSlots(discs), build.level > 1, let profile else {
            return (nil, nil, nil, nil, nil, nil)
        }
        if build.source == .enka {
            var allValid = true
            for disc in discs {
                if !DiscRollSteps.isValidEnkaExact(disc) {
                    allValid = false
                    break
                }
            }
            if allValid {
                let credit = GradingCredit(enkaExactBuild: build, profile: profile)
                var out: (Double?, Double?, Double?, Double?, Double?, Double?) = (nil, nil, nil, nil, nil, nil)
                for disc in discs {
                    guard (slotMask & (1 &<< disc.slot.rawValue)) != 0 else { continue }
                    let eff = exactWeightedRolls(for: disc, profile: profile, credit: credit).effective
                    switch disc.slot {
                    case .one: out.0 = eff
                    case .two: out.1 = eff
                    case .three: out.2 = eff
                    case .four: out.3 = eff
                    case .five: out.4 = eff
                    case .six: out.5 = eff
                    }
                }
                return out
            }
        }
        guard let report = grade(build, profile: profile).report else {
            return (nil, nil, nil, nil, nil, nil)
        }
        var out: (Double?, Double?, Double?, Double?, Double?, Double?) = (nil, nil, nil, nil, nil, nil)
        for slot in report.slots {
            switch slot.slot {
            case .one: out.0 = slot.effectiveRolls
            case .two: out.1 = slot.effectiveRolls
            case .three: out.2 = slot.effectiveRolls
            case .four: out.3 = slot.effectiveRolls
            case .five: out.4 = slot.effectiveRolls
            case .six: out.5 = slot.effectiveRolls
            }
        }
        return out
    }

    private static func exactWeightedRolls(
        for disc: DriveDisc, profile: AgentBuildProfile, credit: GradingCredit?
    ) -> (effective: Double, discEffective: Double) {
        guard let rarity = disc.rarity else { return (0, 0) }
        let subs = disc.subs
        let n = subs.count
        if n == 0 { return (0, 0) }
        if n <= 4 {
            var k0 = subs[0].amount.stat
            var v0: Int = if case .exact(let c) = subs[0].rolls { c } else { 0 }
            var k1 = StatKind.hp, k2 = StatKind.hp, k3 = StatKind.hp
            var v1 = 0, v2 = 0, v3 = 0
            if n >= 2 {
                k1 = subs[1].amount.stat
                if case .exact(let c) = subs[1].rolls { v1 = c }
                if k1.rawValueOrder < k0.rawValueOrder { swap(&k0, &k1); swap(&v0, &v1) }
            }
            if n >= 3 {
                k2 = subs[2].amount.stat
                if case .exact(let c) = subs[2].rolls { v2 = c }
                if k2.rawValueOrder < k1.rawValueOrder { swap(&k1, &k2); swap(&v1, &v2) }
                if k1.rawValueOrder < k0.rawValueOrder { swap(&k0, &k1); swap(&v0, &v1) }
            }
            if n == 4 {
                k3 = subs[3].amount.stat
                if case .exact(let c) = subs[3].rolls { v3 = c }
                if k3.rawValueOrder < k2.rawValueOrder { swap(&k2, &k3); swap(&v2, &v3) }
                if k2.rawValueOrder < k1.rawValueOrder { swap(&k1, &k2); swap(&v1, &v2) }
                if k1.rawValueOrder < k0.rawValueOrder { swap(&k0, &k1); swap(&v0, &v1) }
            }
            var discEffective = 0.0
            var effective = 0.0
            let hasCredit = credit != nil
            @inline(__always)
            func accum(_ stat: StatKind, _ rollCount: Int) {
                let sRolls = Double(rollCount) * DiscRollSteps.sRankEquivalent(stat, rarity: rarity)
                let weighted = profile.weight(of: stat) * sRolls
                discEffective += weighted
                if hasCredit, let credit {
                    effective += weighted * credit.multiplier(for: stat)
                }
            }
            accum(k0, v0)
            if n >= 2 { accum(k1, v1) }
            if n >= 3 { accum(k2, v2) }
            if n == 4 { accum(k3, v3) }
            return (hasCredit ? effective : discEffective, discEffective)
        }
        var pairs: [(StatKind, Int)] = []
        pairs.reserveCapacity(n)
        for sub in subs {
            if case .exact(let c) = sub.rolls { pairs.append((sub.amount.stat, c)) }
        }
        pairs.sort { $0.0.rawValueOrder < $1.0.rawValueOrder }
        var discEffective = 0.0
        var effective = 0.0
        for (stat, rollCount) in pairs {
            let sRolls = Double(rollCount) * DiscRollSteps.sRankEquivalent(stat, rarity: rarity)
            let weighted = profile.weight(of: stat) * sRolls
            discEffective += weighted
            if let credit { effective += weighted * credit.multiplier(for: stat) }
        }
        return (credit == nil ? discEffective : effective, discEffective)
    }

    private static func weightedRolls(
        for disc: DriveDisc, reading: DiscRollSteps.Reading, profile: AgentBuildProfile, credit: GradingCredit?
    ) -> (effective: Double, discEffective: Double) {
        guard let rarity = disc.rarity else { return (0, 0) }
        // Fast path: when exact rolls are stored on `disc.subs`, avoid iterating the `[StatKind: Int]` dictionary.
        if case .exact = reading, disc.subs.count <= 4 {
            return exactWeightedRolls(for: disc, profile: profile, credit: credit)
        }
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
            if n >= 2 && k1.rawValueOrder < k0.rawValueOrder { swap(&k0, &k1); swap(&v0, &v1) }
            if n >= 3 {
                if k2.rawValueOrder < k1.rawValueOrder { swap(&k1, &k2); swap(&v1, &v2) }
                if k1.rawValueOrder < k0.rawValueOrder { swap(&k0, &k1); swap(&v0, &v1) }
            }
            if n == 4 {
                if k3.rawValueOrder < k2.rawValueOrder { swap(&k2, &k3); swap(&v2, &v3) }
                if k2.rawValueOrder < k1.rawValueOrder { swap(&k1, &k2); swap(&v1, &v2) }
                if k1.rawValueOrder < k0.rawValueOrder { swap(&k0, &k1); swap(&v0, &v1) }
            }
            var discEffective = 0.0
            var effective = 0.0
            let hasCredit = credit != nil
            @inline(__always)
            func accum(_ stat: StatKind, _ rollCount: Int) {
                let sRolls = Double(rollCount) * DiscRollSteps.sRankEquivalent(stat, rarity: rarity)
                let weighted = profile.weight(of: stat) * sRolls
                discEffective += weighted
                if hasCredit, let credit {
                    effective += weighted * credit.multiplier(for: stat)
                }
            }
            accum(k0, v0)
            if n >= 2 { accum(k1, v1) }
            if n >= 3 { accum(k2, v2) }
            if n == 4 { accum(k3, v3) }
            return (hasCredit ? effective : discEffective, discEffective)
        }
        var discEffective = 0.0
        var effective = 0.0
        for (stat, rollCount) in rolls.sorted(by: { $0.key.rawValueOrder < $1.key.rawValueOrder }) {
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

    private static func setEvaluation(_ discs: [DriveDisc], profile: AgentBuildProfile)
        -> (fourPieceSetID: Int?, fourPieceFit: BuildGrade.SetFit,
            fourPieceAdjustment: BuildGrade.Adjustment, twoPieceAdjustment: BuildGrade.Adjustment) {
        var setIDs = (0, 0, 0, 0, 0, 0)
        var setCounts = (0, 0, 0, 0, 0, 0)
        var unique = 0
        for disc in discs {
            let sid = disc.setID
            if unique > 0 && setIDs.0 == sid { setCounts.0 &+= 1 }
            else if unique > 1 && setIDs.1 == sid { setCounts.1 &+= 1 }
            else if unique > 2 && setIDs.2 == sid { setCounts.2 &+= 1 }
            else if unique > 3 && setIDs.3 == sid { setCounts.3 &+= 1 }
            else if unique > 4 && setIDs.4 == sid { setCounts.4 &+= 1 }
            else if unique > 5 && setIDs.5 == sid { setCounts.5 &+= 1 }
            else {
                switch unique {
                case 0: setIDs.0 = sid; setCounts.0 = 1
                case 1: setIDs.1 = sid; setCounts.1 = 1
                case 2: setIDs.2 = sid; setCounts.2 = 1
                case 3: setIDs.3 = sid; setCounts.3 = 1
                case 4: setIDs.4 = sid; setCounts.4 = 1
                default: setIDs.5 = sid; setCounts.5 = 1
                }
                unique &+= 1
            }
        }
        var fourPieceSet: Int?
        for idx in 0..<unique {
            let sid: Int
            let cnt: Int
            switch idx {
            case 0: sid = setIDs.0; cnt = setCounts.0
            case 1: sid = setIDs.1; cnt = setCounts.1
            case 2: sid = setIDs.2; cnt = setCounts.2
            case 3: sid = setIDs.3; cnt = setCounts.3
            case 4: sid = setIDs.4; cnt = setCounts.4
            default: sid = setIDs.5; cnt = setCounts.5
            }
            if cnt >= 4 { fourPieceSet = sid; break }
        }
        let fourPieceFit: BuildGrade.SetFit = switch fourPieceSet {
        case nil: .missing
        case .some where profile.preferredFourPiece.isEmpty: .unguided
        case .some(let id) where profile.preferredFourPiece.contains(id): .preferred
        case .some: .offProfile
        }

        let idealTwoPiece = profile.idealTwoPieceWeight
        var bestTwoPieceID: Int?
        var bestTwoPieceWeight = -Double.infinity
        for idx in 0..<unique {
            let setID: Int
            let count: Int
            switch idx {
            case 0: setID = setIDs.0; count = setCounts.0
            case 1: setID = setIDs.1; count = setCounts.1
            case 2: setID = setIDs.2; count = setCounts.2
            case 3: setID = setIDs.3; count = setCounts.3
            case 4: setID = setIDs.4; count = setCounts.4
            default: setID = setIDs.5; count = setCounts.5
            }
            guard count >= 2, setID != fourPieceSet else { continue }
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
            fourPieceAdjustment: BuildGrade.Adjustment(reason: .fourPiece(setID: fourPieceSet, fourPieceFit), effectiveRolls: 0),
            twoPieceAdjustment: BuildGrade.Adjustment(reason: .twoPiece(setID: bestTwoPieceID, twoPieceFit), effectiveRolls: twoPieceDiff)
        )
    }
}
