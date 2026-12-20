import Foundation
import StationCore
import StationDesignKit

extension PullsBoard {
    enum Destination: Hashable, Sendable {
        case history, archivedPlans, liveBanners

        var title: String {
            switch self {
            case .history: "History & Sync"
            case .archivedPlans: "Archived Plans"
            case .liveBanners: "Live Banners"
            }
        }
    }

    struct NavigationRow: Hashable, Sendable, Identifiable {
        let destination: Destination
        let count: Int
        var id: Destination { destination }
    }

    struct Overview: Hashable, Sendable {
        let now: Odds.Marker?
        let horizon: Odds.Marker?
        let budget: Int
        let pity: String
        let navigation: [NavigationRow]

        func rows(expanded: Bool) -> [NavigationRow] { expanded ? navigation : [] }

        var readout: String {
            guard let now else { return "\(budget) PULLS" }
            return "\(now.budgetLabel) · \(PullsFormat.odds(now.probability))"
        }
    }

    struct Avatar: Hashable, Sendable {
        let kind: PlanAvatar
        let title: String
        let art: URL?

        init(_ kind: PlanAvatar, catalog: PublicCatalog, stickers: RiduStrollCatalog?, remoteArt: Bool) {
            self.kind = kind
            let url: URL?
            switch kind {
            case .none:
                title = "Empty avatar"
                url = nil
            case .agent(let id):
                let agent = catalog.agent(id)
                title = agent?.name ?? "Agent \(id.rawValue)"
                url = agent?.circleIcon
            case .riduStroll(let id, let name):
                title = name ?? "Ridu Stroll chibi"
                url = id.flatMap { stickers?.sticker(id: $0)?.imageURL }
            }
            art = remoteArt ? url : nil
        }
    }

    struct Goal: Hashable, Sendable, Identifiable {
        let id: UUID
        let target: PullTarget?
        let name: String
        let copy: String
        let probability: Double
        let nowProbability: Double
        let milestones: PullMilestones
        let canMarkPulled: Bool

        var lip: LipTone {
            switch probability {
            case ..<0.40: .red
            case ..<0.75: .amber
            default: .green
            }
        }

        init(_ breakdown: PullGoalBreakdown, now: PullGoalBreakdown, context: PullsContext, copies: [PullGoal],
             includeCashback: Bool) {
            let goal = breakdown.goal
            target = goal.namedTarget
            id = goal.id
            name = target.map(context.name(of:)) ?? goal.displayTitle
            probability = includeCashback ? breakdown.cashbackProbability : breakdown.rawProbability
            nowProbability = includeCashback ? now.cashbackProbability : now.rawProbability
            milestones = includeCashback ? breakdown.cashbackMilestones : breakdown.rawMilestones
            copy = copies.levelLabel(for: goal)
            let banner = target.map(context.banner(for:)) ?? .unknown
            canMarkPulled = breakdown.goalIndex == 0 && (banner == .unknown || banner.isOn)
        }
    }

    struct Odds: Hashable, Sendable {
        struct Marker: Hashable, Sendable {
            let title: String
            let budget: Int
            let bonus: Int
            let probability: Double
            let verdict: PullOddsVerdict

            var budgetLabel: String { "\(budget)" + (bonus > 0 ? "+\(bonus)" : "") }

            init(title: String, report: PullSimulationReport, includeCashback: Bool) {
                self.title = title
                budget = report.budget
                bonus = includeCashback ? report.refundDistribution.medianRefundedPulls : 0
                probability = includeCashback ? report.summary.cashbackProbability : report.summary.rawProbability
                verdict = report.summary.verdict(includeCashback: includeCashback)
            }
        }

        struct Refunds: Hashable, Sendable {
            struct Bar: Hashable, Sendable {
                let pulls: Int
                let probability: Double
            }

            let median: Int
            let low: Int
            let high: Int
            let bars: [Bar]

            var signal: Int {
                let (signal, overflow) = median.multipliedReportingOverflow(by: ResidualSignalPayout.perTape)
                return overflow ? .max : signal
            }

            init(_ distribution: RefundDistribution) {
                median = distribution.medianRefundedPulls
                low = distribution.pullsNeeded(confidence: 0.1)
                high = distribution.pullsNeeded(confidence: 0.9)
                let first = max(0, min(median - 4, Int.max - 8))
                bars = (first...(first + 8)).map { pulls in
                    Bar(pulls: pulls, probability: distribution.probabilities.indices.contains(pulls)
                        ? distribution.probabilities[pulls] : 0)
                }
            }
        }

        let refunds: Refunds
        let now: Marker
        let horizon: Marker?
        let includesCashback: Bool
        let raw: [Double]
        let cashback: [Double]
        let outcome: PullOutcomeStats
        let initialTapeRange: ClosedRange<Int>
        let goals: [Goal]

        var selectedCurve: [Double] { includesCashback ? cashback : raw }

        func probability(at budget: Int) -> Double {
            selectedCurve[min(max(budget, 0), selectedCurve.count - 1)]
        }

        init(context: PullsContext, budget: PullsForecast.Budget, current: PullSimulationReport,
             future: PullSimulationReport?, draft: PullPlanner? = nil) {
            let planner = draft ?? context.planner
            includesCashback = planner.cashbackEnabled
            now = Marker(title: "NOW", report: current, includeCashback: includesCashback)
            let day = draft?.effectiveHorizon ?? budget.horizon
            horizon = day > context.today ? future.map {
                Marker(title: "BY \(context.format.dayCaps(day))", report: $0,
                       includeCashback: planner.cashbackEnabled)
            } : nil
            raw = current.rawCDF
            cashback = current.cashbackCDF
            outcome = includesCashback ? current.cashbackOutcome : current.rawOutcome
            let milestones = includesCashback ? current.summary.cashbackMilestones : current.summary.rawMilestones
            initialTapeRange = milestones.p25...milestones.p75
            refunds = Refunds(current.refundDistribution)
            let copies = (planner.activePlan?.completedGoals ?? []) + current.goals
            goals = zip((future ?? current).goalBreakdowns, current.goalBreakdowns).map {
                Goal($0, now: $1, context: context, copies: copies, includeCashback: planner.cashbackEnabled)
            }
        }
    }

    struct Plans: Hashable, Sendable {
        let active: SavedPullPlan?
        let available: [SavedPullPlan]
        let archived: [SavedPullPlan]
        var isColdStart: Bool { active == nil }

        init(_ planner: PullPlanner) {
            active = planner.activePlan
            available = planner.activePlans
            archived = planner.archivedPlans
        }
    }
}
