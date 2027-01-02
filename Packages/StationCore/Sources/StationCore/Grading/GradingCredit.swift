import Foundation

struct GradingCredit {
    private var scaledMask: UInt32 = 0
    private var mFlatHP = 1.0
    private var mHPPercent = 1.0
    private var mFlatATK = 1.0
    private var mATKPercent = 1.0
    private var mFlatDEF = 1.0
    private var mDEFPercent = 1.0
    private var mCritRate = 1.0
    private var mCritDMG = 1.0
    private var mPen = 1.0
    private var mAnomalyProficiency = 1.0
    private(set) var diagnostics: [BuildGrade.Diagnostic] = []
    private(set) var kitTargets: [BuildGrade.KitTarget] = []

    init(build: AgentBuild, profile: AgentBuildProfile, readings: [DiscRollSteps.Reading]) {
        for overcap in profile.overcaps {
            applyOvercap(overcap, total: build.stats[overcap.stat] ?? 0, discs: build.discs, readings: readings)
        }
        applyKitRequirements(build: build, profile: profile)
    }

    init(enkaExactBuild build: AgentBuild, profile: AgentBuildProfile) {
        for overcap in profile.overcaps {
            applyOvercapEnkaExact(overcap, total: build.stats[overcap.stat] ?? 0, discs: build.discs)
        }
        applyKitRequirements(build: build, profile: profile)
    }

    private mutating func applyOvercapEnkaExact(_ overcap: AgentBuildProfile.Overcap, total: Double, discs: [DriveDisc]) {
        guard total.isFinite, overcap.limit.isFinite, total > overcap.limit,
              let step = DiscRollSteps.sRankStep(overcap.stat), step.isFinite, step > 0 else { return }
        var rolls = 0.0
        for disc in discs {
            guard let rarity = disc.rarity else { continue }
            for sub in disc.subs where sub.amount.stat == overcap.stat {
                if case .exact(let count) = sub.rolls {
                    rolls += Double(count) * DiscRollSteps.sRankEquivalent(overcap.stat, rarity: rarity)
                }
            }
        }
        finishOvercap(overcap, total: total, step: step, rolls: rolls)
    }

    private mutating func applyKitRequirements(build: AgentBuild, profile: AgentBuildProfile) {
        for requirement in profile.kitRequirements {
            guard let evaluation = requirement.evaluate(build) else { continue }
            kitTargets.append(BuildGrade.KitTarget(requirement: requirement, evaluation: evaluation))
            guard evaluation.isMet else { continue }
            diagnostics.append(.kitRequirementMet(requirement, total: evaluation.total))
            applyBreakpoint(requirement, total: evaluation.total, discs: build.discs)
        }
    }

    @inline(__always)
    func multiplier(for stat: StatKind) -> Double {
        guard scaledMask != 0, (scaledMask & stat.bitMask) != 0 else { return 1 }
        switch stat {
        case .flatHP: return mFlatHP
        case .hpPercent: return mHPPercent
        case .flatATK: return mFlatATK
        case .atkPercent: return mATKPercent
        case .flatDEF: return mFlatDEF
        case .defPercent: return mDEFPercent
        case .critRate: return mCritRate
        case .critDMG: return mCritDMG
        case .pen: return mPen
        case .anomalyProficiency: return mAnomalyProficiency
        default: return 1
        }
    }

    private mutating func applyOvercap(_ overcap: AgentBuildProfile.Overcap, total: Double,
                                       discs: [DriveDisc], readings: [DiscRollSteps.Reading]) {
        guard total.isFinite, overcap.limit.isFinite, total > overcap.limit,
              let step = DiscRollSteps.sRankStep(overcap.stat), step.isFinite, step > 0 else { return }
        var rolls = 0.0
        for index in discs.indices {
            guard index < readings.count,
                  let rarity = discs[index].rarity, let count = readings[index].rolls[overcap.stat] else { continue }
            rolls += Double(count) * DiscRollSteps.sRankEquivalent(overcap.stat, rarity: rarity)
        }
        finishOvercap(overcap, total: total, step: step, rolls: rolls)
    }

    private mutating func finishOvercap(_ overcap: AgentBuildProfile.Overcap, total: Double,
                                        step: Double, rolls: Double) {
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
        var flat = 0.0
        var percent = 0.0
        var subFlat = 0.0
        var subPercent = 0.0
        for disc in discs {
            if disc.main.stat == stat.flat {
                flat += disc.main.value
            } else if disc.main.stat == stat.percent {
                percent += disc.main.value
            }
            for sub in disc.subs {
                if sub.amount.stat == stat.flat {
                    flat += sub.amount.value
                    subFlat += sub.amount.value
                } else if sub.amount.stat == stat.percent {
                    percent += sub.amount.value
                    subPercent += sub.amount.value
                }
            }
        }
        let denominator = 1 + percent / 100
        guard flat.isFinite, denominator.isFinite, denominator > 0 else { return }
        let base = (total - flat) / denominator
        guard base.isFinite else { return }
        let fromSubstats = subFlat + subPercent / 100 * base
        guard fromSubstats.isFinite, fromSubstats > 0 else { return }
        let aboveCapShare = min(1, max(0, (total - requirement.target) / fromSubstats))
        let factor = 1 - aboveCapShare * (1 - credit)
        scale(stat.flat, by: factor)
        scale(stat.percent, by: factor)
    }

    private mutating func scale(_ stat: StatKind, by factor: Double) {
        guard factor.isFinite else { return }
        scaledMask |= stat.bitMask
        switch stat {
        case .flatHP: mFlatHP *= factor
        case .hpPercent: mHPPercent *= factor
        case .flatATK: mFlatATK *= factor
        case .atkPercent: mATKPercent *= factor
        case .flatDEF: mFlatDEF *= factor
        case .defPercent: mDEFPercent *= factor
        case .critRate: mCritRate *= factor
        case .critDMG: mCritDMG *= factor
        case .pen: mPen *= factor
        case .anomalyProficiency: mAnomalyProficiency *= factor
        default: break
        }
    }
}
