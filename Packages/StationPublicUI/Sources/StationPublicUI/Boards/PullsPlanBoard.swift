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
        let channel: SignalChannel
        let name: String
        let rowName: String
        /// M0, W1: the copy the plan asks for.
        let copy: String?
        /// The first goal's verdict now; each later goal, the pulls that land every goal up to it three times in four.
        let summary: String
        let probability: Double
        let nowProbability: Double
        let nowTone: PullOddsTone
        let milestones: PullMilestones
        let canMarkPulled: Bool

        init(_ breakdown: PullGoalBreakdown, now: PullGoalBreakdown, context: PullsContext, includeCashback: Bool) {
            let goal = breakdown.goal
            target = goal.namedTarget
            channel = goal.channel
            id = goal.id
            name = target.map(context.name(of:)) ?? goal.displayTitle
            let plan = context.planner.activePlan
            let previous = (plan?.completedGoals ?? []) + (plan?.goals.prefix(breakdown.goalIndex) ?? [])
            switch goal.kind {
            case .named(let target):
                let paired = target.channel == .wEngine && previous.contains {
                    $0.namedTarget?.agent == target.agent && $0.channel == .exclusive
                }
                rowName = paired ? "W-Engine" : name
                copy = target.description
            case .generic(.exclusive, .some, let duplicate):
                let prior = previous.count { $0.channel == .exclusive && $0.displayTitle == goal.displayTitle }
                rowName = name
                copy = duplicate && prior == 0 ? nil : "M\(duplicate ? prior : 0)"
            case .generic(.wEngine, let label?, _) where label.hasSuffix("'s W-Engine"):
                rowName = "W-Engine"
                copy = "W\(1 + previous.count { $0.kind == goal.kind })"
            case .generic:
                rowName = name
                copy = nil
            }
            probability = includeCashback ? breakdown.cashbackProbability : breakdown.rawProbability
            nowProbability = includeCashback ? now.cashbackProbability : now.rawProbability
            milestones = includeCashback ? breakdown.cashbackMilestones : breakdown.rawMilestones
            let verdict = now.verdict(atPulls: context.walletNow, includeCashback: includeCashback)
            nowTone = verdict.tone
            let isSignature = target.map { $0.channel == .wEngine && context.catalog.signatureWEngine(of: $0.agent) != nil }
            let kind = isSignature == true ? "Signature" : goal.channel.pullsKind
            summary = breakdown.goalIndex == 0 ? verdict.headline
                : "\(kind) · all targets 75% at \(milestones.p75)"
            let banner = target.map(context.banner(for:)) ?? .unknown
            canMarkPulled = breakdown.goalIndex == 0 && (banner == .unknown || banner.isOn)
        }
    }

    struct Odds: Hashable, Sendable {
        struct Marker: Hashable, Sendable {
            let title: String
            let budget: Int
            /// The median pulls Signal cashback refunds at this budget, whether or not the plan counts it.
            let refund: Int
            let bonus: Int
            let probability: Double
            /// The odds with cashback flipped the other way.
            let alternate: Double
            let verdict: PullOddsVerdict

            var budgetLabel: String { "\(budget)" + (bonus > 0 ? "+\(bonus)" : "") }

            init(title: String, report: PullSimulationReport, includeCashback: Bool) {
                self.title = title
                budget = report.budget
                refund = report.refundDistribution.medianRefundedPulls
                bonus = includeCashback ? refund : 0
                let raw = report.summary.rawProbability, cashback = report.summary.cashbackProbability
                probability = includeCashback ? cashback : raw
                alternate = includeCashback ? raw : cashback
                verdict = report.summary.verdict(includeCashback: includeCashback)
            }
        }

        /// Where a run of pulls stops: every goal landed, the first few, or none.
        struct Stop: Hashable, Sendable {
            let title: String
            let probability: Double
            let isComplete: Bool
            let isEmpty: Bool
        }

        /// The Signal cashback a run of the current wallet refunds: its median, the P10–P90 spread and nine bars around
        /// the median.
        struct Refunds: Hashable, Sendable {
            struct Bar: Hashable, Sendable {
                let pulls: Int
                let probability: Double
            }

            let budget: Int
            let median: Int
            let low: Int
            let high: Int
            let bars: [Bar]

            var signal: Int {
                let (signal, overflow) = median.multipliedReportingOverflow(by: ResidualSignalPayout.perTape)
                return overflow ? .max : signal
            }

            init(_ distribution: RefundDistribution, budget: Int) {
                self.budget = budget
                median = distribution.medianRefundedPulls
                low = distribution.pullsNeeded(confidence: 0.1)
                high = distribution.pullsNeeded(confidence: 0.9)
                let first = max(0, min(median, Int.max - 8) - 4)
                bars = (first...(first + 8)).map { pulls in
                    Bar(pulls: pulls, probability: distribution.probabilities.indices.contains(pulls)
                        ? distribution.probabilities[pulls] : 0)
                }
            }
        }

        let now: Marker
        let horizon: Marker?
        /// The horizon's day as the curve labels it: MAY 12.
        let horizonDay: String
        let includesCashback: Bool
        let raw: [Double]
        let cashback: [Double]
        let outcome: PullOutcomeStats
        let initialTapeRange: ClosedRange<Int>
        let goals: [Goal]
        let stops: [Stop]
        let refunds: Refunds

        /// The x axis ends on a multiple of 50, so its fifths read as round pulls.
        var axisEnd: Int {
            let end = max(raw.count - 1, horizon?.budget ?? now.budget, 1)
            return end.isMultiple(of: 50) || end > Int.max - 50 ? end : (end / 50 + 1) * 50
        }

        var selectedCurve: [Double] { includesCashback ? cashback : raw }

        func budget(at fraction: Double) -> Int {
            guard fraction > 0 else { return 0 }
            guard fraction < 1 else { return axisEnd }
            return Int(exactly: (fraction * Double(axisEnd)).rounded()) ?? axisEnd
        }

        func probability(at budget: Int) -> Double {
            selectedCurve[min(max(budget, 0), selectedCurve.count - 1)]
        }

        init(context: PullsContext, budget: PullsForecast.Budget, current: PullSimulationReport,
             future: PullSimulationReport?) {
            let planner = context.planner
            includesCashback = planner.cashbackEnabled
            now = Marker(title: "NOW", report: current, includeCashback: includesCashback)
            horizon = budget.horizon > context.today ? future.map {
                Marker(title: "BY \(context.format.dayCaps(budget.horizon))", report: $0,
                       includeCashback: planner.cashbackEnabled)
            } : nil
            horizonDay = context.format.dayCaps(budget.horizon)
            raw = current.rawCDF
            cashback = current.cashbackCDF
            outcome = includesCashback ? current.cashbackOutcome : current.rawOutcome
            let milestones = includesCashback ? current.summary.cashbackMilestones : current.summary.rawMilestones
            initialTapeRange = milestones.p25...milestones.p75
            goals = zip((future ?? current).goalBreakdowns, current.goalBreakdowns).map {
                Goal($0, now: $1, context: context, includeCashback: planner.cashbackEnabled)
            }
            stops = Self.stops(outcome.milestoneStopProbabilities, goals: goals)
            refunds = Refunds(current.refundDistribution, budget: current.budget)
        }

        private static func stops(_ probabilities: [Double], goals: [Goal]) -> [Stop] {
            let total = probabilities.count - 1
            return probabilities.enumerated().reversed().map { reached, probability in
                let title = switch reached {
                case total: total == 1 ? "Got it" : total == 2 ? "Both targets" : "All \(total) targets"
                case 0: total == 2 ? "Neither" : "None"
                case 1: "\(goals.first?.name ?? "First") only"
                default: "First \(reached)"
                }
                return Stop(title: title, probability: probability, isComplete: reached == total, isEmpty: reached == 0)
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
