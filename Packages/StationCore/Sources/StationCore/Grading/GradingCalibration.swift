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
        let topFour = weights.filter { $0.isFinite && $0 > 0 }.sorted(by: >).prefix(4)
        let upgrades = Double(DiscRollSteps.maximumLevel(of: .s) / 3)
        return topFour.reduce(0, +) + upgrades * (topFour.first ?? 0)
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
        let substatMax = profile.substatWeights.values.filter { $0.isFinite && $0 > 0 }.max() ?? 0
        let optimalMains = profile.slotFour.optimal.union(profile.slotFive.optimal).union(profile.slotSix.optimal)
        let valuedMainOnly = optimalMains.contains(where: isMainOnlyTwoPieceStat)
            || profile.coreStats.contains(where: hasMainOnlyTwoPieceStat)
            || profile.kitRequirements.contains { hasMainOnlyTwoPieceStat($0.stat) }
        return valuedMainOnly ? max(substatMax, 1.0) : substatMax
    }

    static func twoPieceStatWeight(setID: Int, profile: AgentBuildProfile) -> Double {
        let ideal = idealTwoPieceWeight(for: profile)
        if let bonusStat = EnkaTables.bundled.twoPieceStats[setID] {
            if DiscSlot.substatPool.contains(bonusStat) {
                return min(ideal, profile.weight(of: bonusStat))
            }
            let optimalMains = profile.slotFour.optimal.union(profile.slotFive.optimal).union(profile.slotSix.optimal)
            let allowedMains = profile.slotFour.allowed.union(profile.slotFive.allowed).union(profile.slotSix.allowed)
            let sheetStat = mainStatSheetEquivalent(bonusStat)
            let isCoreOrKit = sheetStat.map { stat in
                profile.coreStats.contains(stat) || profile.kitRequirements.contains { $0.stat == stat }
            } ?? false
            if optimalMains.contains(bonusStat) || isCoreOrKit {
                return ideal
            }
            if allowedMains.contains(bonusStat) {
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
    static func twoPieceRollDiff(setID: Int?, profile: AgentBuildProfile) -> Double {
        let ideal = idealTwoPieceWeight(for: profile)
        guard ideal > 0 else { return 0 }
        guard let setID else { return -ideal * twoPieceRollEquivalent }
        let equipped = twoPieceStatWeight(setID: setID, profile: profile)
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
