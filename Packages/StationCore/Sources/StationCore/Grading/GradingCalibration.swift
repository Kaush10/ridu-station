import Foundation

enum GradingCalibration {
    static let tierFloors: [(BuildGrade.Tier, Double)] = [
        (.zero, 0.88), (.god, 0.80), (.sss, 0.71), (.ss, 0.62), (.s, 0.52), (.a, 0.40),
    ]

    /// Hitting an agent's active kit thresholds establishes a healthy A-tier floor without lifting
    /// weak rolls into S or above.
    static let kitMetFloor = 0.44

    /// Every stat-bearing 2-piece set bonus in ZZZ equals 10/3 S-rank substat rolls
    /// (e.g., 8% CRIT Rate / 2.4%, 16% CRIT DMG / 4.8%, 10% ATK / 3%, 30 AP / 9).
    static let twoPieceRollEquivalent = 10.0 / 3.0

    static func slotCeiling(_ weights: [Double]) -> Double {
        var top1 = 0.0, top2 = 0.0, top3 = 0.0, top4 = 0.0
        for w in weights where w.isFinite && w > 0 {
            if w >= top1 {
                top4 = top3; top3 = top2; top2 = top1; top1 = w
            } else if w >= top2 {
                top4 = top3; top3 = top2; top2 = w
            } else if w >= top3 {
                top4 = top3; top3 = w
            } else if w > top4 {
                top4 = w
            }
        }
        let upgrades = Double(DiscRollSteps.maximumLevel(of: .s) / 3)
        return (top1 + top2 + top3 + top4) + upgrades * top1
    }

    /// Precomputes the top-5 substat weights for a profile once so all 6 disc slots compute their ceiling in O(1).
    struct SlotCeilingTable {
        private let s1: StatKind?; private let w1: Double
        private let s2: StatKind?; private let w2: Double
        private let s3: StatKind?; private let w3: Double
        private let s4: StatKind?; private let w4: Double
        private let w5: Double

        init(profile: AgentBuildProfile) {
            var k1: StatKind? = nil, v1 = 0.0
            var k2: StatKind? = nil, v2 = 0.0
            var k3: StatKind? = nil, v3 = 0.0
            var k4: StatKind? = nil, v4 = 0.0
            var v5 = 0.0
            for (stat, w) in profile.substatWeights where w.isFinite && w > 0 && DiscSlot.substatPool.contains(stat) {
                if w >= v1 {
                    v5 = v4; k4 = k3; v4 = v3; k3 = k2; v3 = v2; k2 = k1; v2 = v1; k1 = stat; v1 = w
                } else if w >= v2 {
                    v5 = v4; k4 = k3; v4 = v3; k3 = k2; v3 = v2; k2 = stat; v2 = w
                } else if w >= v3 {
                    v5 = v4; k4 = k3; v4 = v3; k3 = stat; v3 = w
                } else if w >= v4 {
                    v5 = v4; k4 = stat; v4 = w
                } else if w > v5 {
                    v5 = w
                }
            }
            s1 = k1; w1 = v1; s2 = k2; w2 = v2; s3 = k3; w3 = v3; s4 = k4; w4 = v4; w5 = v5
        }

        @inline(__always)
        func ceiling(excluding mainStat: StatKind) -> Double {
            let t1: Double, t2: Double, t3: Double, t4: Double
            if mainStat == s1 {
                t1 = w2; t2 = w3; t3 = w4; t4 = w5
            } else if mainStat == s2 {
                t1 = w1; t2 = w3; t3 = w4; t4 = w5
            } else if mainStat == s3 {
                t1 = w1; t2 = w2; t3 = w4; t4 = w5
            } else if mainStat == s4 {
                t1 = w1; t2 = w2; t3 = w3; t4 = w5
            } else {
                t1 = w1; t2 = w2; t3 = w3; t4 = w4
            }
            return (t1 + t2 + t3 + t4) + 5.0 * t1
        }
    }

    static func slotCeiling(excluding mainStat: StatKind, profile: AgentBuildProfile) -> Double {
        var top1 = 0.0, top2 = 0.0, top3 = 0.0, top4 = 0.0
        for (stat, w) in profile.substatWeights where stat != mainStat && w.isFinite && w > 0 && DiscSlot.substatPool.contains(stat) {
            if w >= top1 {
                top4 = top3; top3 = top2; top2 = top1; top1 = w
            } else if w >= top2 {
                top4 = top3; top3 = top2; top2 = w
            } else if w >= top3 {
                top4 = top3; top3 = w
            } else if w > top4 {
                top4 = w
            }
        }
        return (top1 + top2 + top3 + top4) + 5.0 * top1
    }

    static func penalty(_ fit: AgentBuildProfile.MainStatFit) -> Double {
        switch fit {
        case .optimal: 0
        case .allowed: 0.03
        case .offRole: 0.10
        }
    }

    static func dockedScoreCap(for tier: BuildGrade.Tier) -> Double {
        switch tier {
        case .a: 0.51
        case .b: 0.39
        default: 1.0
        }
    }

    static func idealTwoPieceWeight(for profile: AgentBuildProfile) -> Double {
        var substatMax = 0.0
        for w in profile.substatWeights.values where w.isFinite && w > substatMax {
            substatMax = w
        }
        let valuedMainOnly = profile.slotFour.optimal.contains(where: isMainOnlyTwoPieceStat)
            || profile.slotFive.optimal.contains(where: isMainOnlyTwoPieceStat)
            || profile.slotSix.optimal.contains(where: isMainOnlyTwoPieceStat)
            || profile.coreStats.contains(where: hasMainOnlyTwoPieceStat)
            || profile.kitRequirements.contains { hasMainOnlyTwoPieceStat($0.stat) }
        return valuedMainOnly ? max(substatMax, 1.0) : substatMax
    }

    static func twoPieceStatWeight(setID: Int, profile: AgentBuildProfile, ideal: Double? = nil) -> Double {
        let ideal = ideal ?? idealTwoPieceWeight(for: profile)
        if let bonusStat = EnkaTables.bundled.twoPieceStats[setID] {
            if DiscSlot.substatPool.contains(bonusStat) {
                return min(ideal, profile.weight(of: bonusStat))
            }
            let isOptimalMain = profile.slotFour.optimal.contains(bonusStat)
                || profile.slotFive.optimal.contains(bonusStat)
                || profile.slotSix.optimal.contains(bonusStat)
            let isCoreOrKit = mainStatSheetEquivalent(bonusStat).map { stat in
                profile.coreStats.contains(stat) || profile.kitRequirements.contains { $0.stat == stat }
            } ?? false
            if isOptimalMain || isCoreOrKit {
                return ideal
            }
            if profile.slotFour.allowed.contains(bonusStat)
                || profile.slotFive.allowed.contains(bonusStat)
                || profile.slotSix.allowed.contains(bonusStat) {
                return 0.75 * ideal
            }
            return 0
        }
        // Utility 2pc sets without a direct sheet stat (e.g., King of the Summit +6% Daze, Proto Punk +15% Shield).
        if profile.preferredTwoPiece.contains(setID) { return ideal }
        switch (setID, profile.roleClass) {
        case (33200, .stun), (31900, .defense): return ideal
        default: return 0
        }
    }

    /// Real stat diff (in weighted S-rank rolls) between the equipped 2-piece set and the agent's ideal 2-piece.
    /// Zero arbitrary penalty: any ideal 2-piece swap (AP vs AM vs ER vs Crit) scores 0.0 diff.
    static func twoPieceRollDiff(setID: Int?, profile: AgentBuildProfile, ideal: Double? = nil) -> Double {
        let ideal = ideal ?? idealTwoPieceWeight(for: profile)
        guard ideal > 0 else { return 0 }
        guard let setID else { return -ideal * twoPieceRollEquivalent }
        let equipped = twoPieceStatWeight(setID: setID, profile: profile, ideal: ideal)
        return (equipped - ideal) * twoPieceRollEquivalent
    }

    private static func isMainOnlyTwoPieceStat(_ stat: StatKind) -> Bool {
        switch stat {
        case .energyRegenPercent, .anomalyMasteryPercent, .impactPercent, .penRatio,
             .physicalDMG, .fireDMG, .iceDMG, .electricDMG, .etherDMG, .windDMG:
            true
        default:
            false
        }
    }

    private static func hasMainOnlyTwoPieceStat(_ sheetStat: StatKind) -> Bool {
        switch sheetStat {
        case .energyRegen, .anomalyMastery, .impact, .penRatio: true
        default: false
        }
    }

    private static func mainStatSheetEquivalent(_ stat: StatKind) -> StatKind? {
        switch stat {
        case .energyRegenPercent: .energyRegen
        case .anomalyMasteryPercent: .anomalyMastery
        case .impactPercent: .impact
        case .penRatio: .penRatio
        default: nil
        }
    }
}
