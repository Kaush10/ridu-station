import Foundation
import Testing
@testable import StationCore

struct PullOddsAlignmentTests {
    @Test(arguments: [
        (0.0, PullOddsTone.crimson, "Needs serious luck."),
        (0.149, .crimson, "Needs serious luck."),
        (0.15, .crimson, "Long shot — needs an early hit."),
        (0.399, .crimson, "Long shot — needs an early hit."),
        (0.40, .amber, "Just short of a coin flip."),
        (0.499, .amber, "Just short of a coin flip."),
        (0.50, .amber, "Basically a coin flip."),
        (0.629, .amber, "Basically a coin flip."),
        (0.63, .amber, "Leaning your way, not safe yet."),
        (0.749, .amber, "Leaning your way, not safe yet."),
        (0.75, .green, "Solid odds — favored to land."),
        (0.899, .green, "Solid odds — favored to land."),
        (0.90, .green, "Nearly locked in."),
        (0.999, .green, "Nearly locked in."),
        (1.0, .green, "Nearly locked in."),
    ])
    func verdictBoundaries(probability: Double, tone: PullOddsTone, headline: String) {
        let verdict = PullOddsVerdict.evaluate(probability: probability, atPulls: 99, hardCapPulls: 100)
        #expect(verdict.tone == tone)
        #expect(verdict.headline == headline)
    }

    @Test func certaintyRequiresBothHardCapAndProbability() {
        let certain = PullOddsVerdict.evaluate(probability: 1, atPulls: 100, hardCapPulls: 100)
        #expect(certain.tone == .green)
        #expect(certain.headline == "Guaranteed — even at worst luck.")
        #expect(PullOddsVerdict.evaluate(probability: 1 - 1e-12, atPulls: 120, hardCapPulls: 100) == certain)
        #expect(PullOddsVerdict.evaluate(probability: 1 - 2e-12, atPulls: 100, hardCapPulls: 100).headline
            == "Nearly locked in.")
    }

    @Test func verdictsUseEachBudgetAndCumulativeHardCap() throws {
        let report = try paperReport()
        let first = try #require(report.goalBreakdowns.first)
        let second = try #require(report.goalBreakdowns.last)
        #expect(first.hardCapPulls == 172)
        #expect(second.hardCapPulls == 300)
        #expect(report.verdict(atPulls: -1, includeCashback: true).headline == "Needs serious luck.")
        let guaranteed = "Guaranteed — even at worst luck."
        #expect(first.verdict(atPulls: 172, includeCashback: false).headline == guaranteed)
        #expect(second.verdict(atPulls: 172, includeCashback: false).headline != guaranteed)
        #expect(report.verdict(atPulls: 300, includeCashback: true).headline == guaranteed)

        for includeCashback in [false, true] {
            #expect(report.summary.verdict(includeCashback: includeCashback)
                == report.verdict(atPulls: report.budget, includeCashback: includeCashback))
            for budget in [0, 50, 105, 172, 250, 300, 500] {
                #expect(second.verdict(atPulls: budget, includeCashback: includeCashback)
                    == report.verdict(atPulls: budget, includeCashback: includeCashback))
            }
        }
        #expect(report.summary.verdict(includeCashback: false).tone == .crimson)
        #expect(report.summary.verdict(includeCashback: true).tone == .amber)
    }

    @Test func compactSummariesPreserveOrderAndOnlyCollapseConsecutiveCopies() throws {
        let miyabi = AgentID(1091)
        let sunbringer = AgentID(1601)
        let miyabiPlan = try #require(TargetPlan(agent: miyabi, "M2W1"))
        let sunbringerPlan = try #require(TargetPlan(agent: sunbringer, "M0W2"))
        let miyabiGoals = miyabiPlan.targets.map { PullGoal.named($0) }
        let sunbringerGoals = sunbringerPlan.targets.map { PullGoal.named($0) }
        let agent = PullGoal.generic(channel: .exclusive)
        let duplicate = PullGoal.generic(channel: .exclusive, isDuplicate: true)
        let engine = PullGoal.generic(channel: .wEngine)
        let labeled = PullGoal.generic(channel: .wEngine, label: "Signature")
        let name: (AgentID) -> String = { $0 == miyabi ? "Miyabi" : "Sunbringer" }

        #expect(PullGoalSummary.compact([], nameResolver: name) == "")
        #expect(PullGoalSummary.compact(miyabiGoals, nameResolver: name) == "Miyabi M0–M2 + W1")
        #expect(PullGoalSummary.compact(Array(sunbringerGoals.prefix(2)), nameResolver: name) == "Sunbringer M0 + W1")
        #expect(PullGoalSummary.compact(sunbringerGoals, nameResolver: name) == "Sunbringer M0 + W1–W2")
        #expect(PullGoalSummary.compact([agent, duplicate, engine], nameResolver: name) == "2× Agent · 1× W-Engine")
        #expect(PullGoalSummary.compact([agent, labeled, engine, agent], nameResolver: name)
            == "1× Agent · 1× Signature · 1× W-Engine · 1× Agent")
        #expect(PullGoalSummary.compact([miyabiGoals[0], miyabiGoals[2]], nameResolver: name) == "Miyabi M0 + M2")
        #expect(PullGoalSummary.compact([miyabiGoals[0], sunbringerGoals[0], miyabiGoals[1], engine], nameResolver: name)
            == "Miyabi M0 + Sunbringer M0 + Miyabi M1 + 1× W-Engine")
    }

    @Test func printsCanonicalPaperScenario() throws {
        let report = try paperReport()
        let summary = report.summary
        let refund = report.refundDistribution
        let verdict = summary.verdict(includeCashback: true)
        print("Paper Sunbringer M0 + W1, initial 105, Residual Signal 0, mixed")
        print("All Targets | raw % \(summary.rawProbability * 100) | cashback % \(summary.cashbackProbability * 100)"
            + " | expected refunds \(refund.expectedRefundedPulls) | median refunds \(refund.medianRefundedPulls)"
            + " | effective budget \(refund.effectiveBudget) | raw P50/P75/P80/P95 \(quartet(summary.rawMilestones))"
            + " | cashback P50/P75/P80/P95 \(quartet(summary.cashbackMilestones)) | hard cap \(summary.hardCapPulls)"
            + " | \(verdict.tone.rawValue) | \(verdict.headline)")
        for (name, target) in zip(["Sunbringer M0", "W1 cumulative"], report.goalBreakdowns) {
            let verdict = target.verdict(atPulls: report.budget, includeCashback: true)
            print("\(name) | raw % \(target.rawProbability * 100) | cashback % \(target.cashbackProbability * 100)"
                + " | cashback P50/P75/P80/P95 \(quartet(target.cashbackMilestones)) | hard cap \(target.hardCapPulls)"
                + " | \(verdict.tone.rawValue) | \(verdict.headline)")
        }
        #expect(report.goalBreakdowns.count == 2)
    }

    private func paperReport() throws -> PullSimulationReport {
        let plan = try #require(TargetPlan(agent: AgentID(1601), "M0W1"))
        return try PullSimulationEngine().solve(
            goals: plan.targets.map { .named($0) },
            pity: [.exclusive: .init(pulls: 8, guaranteed: false), .wEngine: .init(pulls: 32, guaranteed: false)],
            budget: 105, startingResidualSignal: 0, cashbackProfile: .mixed
        )
    }

    private func quartet(_ milestones: PullMilestones) -> [Int] {
        [milestones.p50, milestones.p75, milestones.p80, milestones.p95]
    }
}
