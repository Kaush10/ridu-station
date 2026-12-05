import Foundation

struct GradingCredit {
    private(set) var multipliers: [StatKind: Double] = [:]
    private(set) var diagnostics: [BuildGrade.Diagnostic] = []

    init(build: AgentBuild, profile: AgentBuildProfile, sRankRolls: [[StatKind: Double]]) {
        for overcap in profile.overcaps {
            applyOvercap(overcap, total: build.stats[overcap.stat] ?? 0, sRankRolls: sRankRolls)
        }
        for breakpoint in profile.breakpoints {
            applyBreakpoint(breakpoint, build: build)
        }
    }

    func multiplier(for stat: StatKind) -> Double { multipliers[stat] ?? 1 }

    private mutating func applyOvercap(_ overcap: AgentBuildProfile.Overcap, total: Double,
                                       sRankRolls: [[StatKind: Double]]) {
        guard total > overcap.limit, let step = DiscRollSteps.sRank[overcap.stat] else { return }
        let rolls = sRankRolls.compactMap { $0[overcap.stat] }.reduce(0, +)
        let dead = min(rolls, (total - overcap.limit) / step)
        if rolls > 0 { scale(overcap.stat, by: (rolls - dead) / rolls) }
        diagnostics.append(.overcapped(overcap.stat, total: total, limit: overcap.limit, deadRolls: dead))
    }

    private mutating func applyBreakpoint(_ breakpoint: AgentBuildProfile.Breakpoint, build: AgentBuild) {
        let stat = breakpoint.stat
        guard let total = build.stats[stat.total], total >= breakpoint.cap else { return }
        diagnostics.append(.breakpointReached(breakpoint, total: total))
        let amounts = build.discs.flatMap { [$0.main] + $0.subs.map(\.amount) }
        let flat = amounts.filter { $0.stat == stat.flatSubstat }.map(\.value).reduce(0, +)
        let percent = amounts.filter { $0.stat == stat.percentSubstat }.map(\.value).reduce(0, +)
        let base = (total - flat) / (1 + percent / 100)
        let fromSubstats = build.discs.flatMap(\.subs).map(\.amount).reduce(0.0) { points, amount in
            switch amount.stat {
            case stat.flatSubstat: points + amount.value
            case stat.percentSubstat: points + amount.value / 100 * base
            default: points
            }
        }
        guard fromSubstats > 0 else { return }
        let aboveCapShare = min(1, (total - breakpoint.cap) / fromSubstats)
        let factor = 1 - aboveCapShare * (1 - breakpoint.aboveCapCredit)
        scale(stat.flatSubstat, by: factor)
        scale(stat.percentSubstat, by: factor)
    }

    private mutating func scale(_ stat: StatKind, by factor: Double) {
        multipliers[stat, default: 1] *= factor
    }
}
