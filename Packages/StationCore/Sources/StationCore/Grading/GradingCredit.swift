import Foundation

struct GradingCredit {
    private(set) var multipliers: [StatKind: Double] = [:]
    private(set) var diagnostics: [BuildGrade.Diagnostic] = []
    private(set) var kitTargets: [BuildGrade.KitTarget] = []

    init(build: AgentBuild, profile: AgentBuildProfile, sRankRolls: [[StatKind: Double]]) {
        for overcap in profile.overcaps {
            applyOvercap(overcap, total: build.stats[overcap.stat] ?? 0, sRankRolls: sRankRolls)
        }
        for requirement in profile.kitRequirements {
            guard let evaluation = requirement.evaluate(build) else { continue }
            kitTargets.append(BuildGrade.KitTarget(requirement: requirement, evaluation: evaluation))
            guard evaluation.isMet else { continue }
            diagnostics.append(.kitRequirementMet(requirement, total: evaluation.total))
            applyBreakpoint(requirement, total: evaluation.total, discs: build.discs)
        }
    }

    func multiplier(for stat: StatKind) -> Double { multipliers[stat] ?? 1 }

    private mutating func applyOvercap(_ overcap: AgentBuildProfile.Overcap, total: Double,
                                       sRankRolls: [[StatKind: Double]]) {
        guard total.isFinite, overcap.limit.isFinite, total > overcap.limit,
              let step = DiscRollSteps.sRank[overcap.stat], step.isFinite, step > 0 else { return }
        let rolls = sRankRolls.compactMap { $0[overcap.stat] }.reduce(0, +)
        guard rolls.isFinite else { return }
        let dead = min(rolls, max(0, (total - overcap.limit) / step))
        if rolls > 0 { scale(overcap.stat, by: (rolls - dead) / rolls) }
        diagnostics.append(.overcapped(overcap.stat, total: total, limit: overcap.limit, deadRolls: dead))
    }

    private mutating func applyBreakpoint(_ requirement: KitRequirement, total: Double, discs: [DriveDisc]) {
        guard let credit = requirement.aboveTargetCredit,
              credit.isFinite,
              total.isFinite,
              requirement.target.isFinite,
              let stat = KitRequirement.scalingStats[requirement.stat] else { return }
        let amounts = discs.flatMap { [$0.main] + $0.subs.map(\.amount) }
        let flat = amounts.filter { $0.stat == stat.flat }.map(\.value).reduce(0, +)
        let percent = amounts.filter { $0.stat == stat.percent }.map(\.value).reduce(0, +)
        let denominator = 1 + percent / 100
        guard flat.isFinite, denominator.isFinite, denominator > 0 else { return }
        let base = (total - flat) / denominator
        guard base.isFinite else { return }
        let fromSubstats = discs.flatMap(\.subs).map(\.amount).reduce(0.0) { points, amount in
            switch amount.stat {
            case stat.flat: points + amount.value
            case stat.percent: points + amount.value / 100 * base
            default: points
            }
        }
        guard fromSubstats.isFinite, fromSubstats > 0 else { return }
        let aboveCapShare = min(1, max(0, (total - requirement.target) / fromSubstats))
        let factor = 1 - aboveCapShare * (1 - credit)
        scale(stat.flat, by: factor)
        scale(stat.percent, by: factor)
    }

    private mutating func scale(_ stat: StatKind, by factor: Double) {
        guard factor.isFinite else { return }
        multipliers[stat, default: 1] *= factor
    }
}
