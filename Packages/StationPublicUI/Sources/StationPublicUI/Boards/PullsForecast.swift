import Foundation
import StationCore

enum PullsForecast {
    struct Budget: Hashable, Sendable {
        let today: GameDay
        let phaseTwo: GameDay?
        let patchEnd: GameDay?
        let horizon: GameDay
        let byHorizon: Int
        let byPlan: [PatchIncomeCalculator.Plan: Int]
        let projection: PatchIncomeCalculator.Projection?

        init(_ context: PullsContext) {
            let planner = context.planner
            let clock = context.clock
            today = context.today
            patchEnd = context.schedule.versionEnds.map {
                clock.day(containing: $0.addingTimeInterval(-1))
            }
            let versionEndDay = context.schedule.versionEnds.map { clock.day(containing: $0) }
            if let current = context.schedule.current, let next = context.schedule.next,
               next.version == current.version, next.number == 2 {
                phaseTwo = clock.day(containing: next.interval.start)
            } else if context.schedule.current?.number == 2 {
                phaseTwo = today
            } else {
                phaseTwo = nil
            }
            let fallback = context.today.adding(days: PatchIncomeCalculator.Rates().patchDays)
            horizon = max(context.today, planner.effectiveHorizon ?? versionEndDay ?? fallback)
            let until = clock.start(of: horizon.adding(days: 1)).addingTimeInterval(-1)
            let endgame = context.catalog.endgame
            let lastShiyuOpens = endgame.shiyuWindows.map(\.opens).filter { $0 <= context.now }.max()
                ?? endgame.shiyuWindow(at: context.now, on: context.input.region).opens
            let schedule = PatchIncomeCalculator.Schedule(
                at: context.now, endgame: endgame, lastShiyuOpens: lastShiyuOpens,
                lastAssaultOpens: context.input.lastAssaultOpens, banners: context.schedule)
            let calculator = PatchIncomeCalculator(region: context.input.region)
            let wallet = planner.wallet ?? .empty
            var byPlan: [PatchIncomeCalculator.Plan: Int] = [:]
            var selectedProjection: PatchIncomeCalculator.Projection?
            for plan in PatchIncomeCalculator.Plan.allCases {
                guard let schedule, horizon > today else { byPlan[plan] = wallet.limitedPulls; continue }
                let projection = calculator.project(plan, from: context.now, until: until, schedule: schedule,
                                                    alreadyClaimed: context.input.claimed)
                if plan == planner.income { selectedProjection = projection }
                byPlan[plan] = projection.limitedPulls(startingFrom: wallet)
            }
            byHorizon = byPlan[planner.income] ?? wallet.limitedPulls
            self.byPlan = byPlan
            projection = selectedProjection
        }
    }
}

extension PullsBoard {
    struct Target: Hashable, Sendable, Identifiable {
        let target: PullTarget
        let number: Int
        let name: String
        let art: URL?
        let attribute: Attribute?
        let probability: Double
        let detail: String
        let banner: BannerSlot
        let canMarkPulled: Bool
        let bannerNote: String?

        var id: PullTarget { target }
        var percent: Int { PullsFormat.percent(probability) }
        var tone: Tone { percent >= 100 ? .green : percent < 50 ? .amber : .text }

        init(_ context: PullsContext, goal: Goal, target: PullTarget, number: Int, describesChannel: Bool) {
            let agent = context.catalog.agent(target.agent)
            self.target = target
            self.number = number
            name = context.name(of: target)
            switch target.copy {
            case .mindscape: art = context.art(agent?.portrait)
            case .wEngine: art = context.art(context.catalog.signatureWEngine(of: target.agent)?.icon)
            }
            attribute = agent?.attribute
            probability = goal.probability
            banner = context.banner(for: target)
            var parts: [String] = []
            if case .later(let phase, _, _) = banner { parts.append("Phase \(phase)") }
            parts.append("50% by \(goal.milestones.p50)")
            parts.append("95% by \(goal.milestones.p95)")
            if describesChannel {
                let pity = context.planner.pity(on: target.channel)
                let model = context.engine.model(for: target.channel)
                let featured = Int((model.featuredRate * 100).rounded())
                if model.featuredRate < 1 {
                    parts.append(pity.guaranteed ? "guaranteed" : "\(featured)/\(100 - featured)")
                }
            }
            detail = parts.joined(separator: " · ")
            canMarkPulled = goal.canMarkPulled
            switch banner {
            case .onNow(_, let ends): bannerNote = "On banner · \(PullsFormat.span(ends.timeIntervalSince(context.now)))"
            case .later(_, let opens, _): bannerNote = "Opens \(context.format.day(opens))"
            case .unknown: bannerNote = nil
            }
        }
    }

    struct Income: Hashable, Sendable {
        struct Line: Hashable, Sendable {
            let title: String
            let rule: String
            let amount: String
        }

        let title: String
        let added: Int
        let planLabel: String
        let total: String
        let lines: [Line]
        let asksToLink: Bool

        init(_ context: PullsContext, horizon: GameDay, projection: PatchIncomeCalculator.Projection?,
             byHorizon: Int) {
            title = "BY \(context.format.dayCaps(horizon))"
            added = byHorizon - context.walletNow
            planLabel = context.planner.income.pullsTitle
            if let projection {
                let tapes = projection.encryptedMasterTapes
                total = "\(PullsFormat.number(projection.polychromes)) Polychromes"
                    + (tapes > 0 ? " · \(tapes) Encrypted" : "")
                lines = projection.lines.compactMap(Self.line)
            } else {
                total = "No banner calendar yet"
                lines = []
            }
            asksToLink = !context.input.isLinked
        }

        private static func line(_ line: PatchIncomeCalculator.Line) -> Line? {
            guard line.polychromes > 0 || line.encryptedMasterTapes > 0 else { return nil }
            let each = line.count > 0 ? line.polychromes / line.count : 0
            func times(_ unit: String, _ units: String) -> String {
                "\(line.count) \(line.count == 1 ? unit : units) × \(PullsFormat.number(each))"
            }
            let amount = PullsFormat.number(line.polychromes)
            switch line.source {
            case .dailies: return Line(title: "Dailies", rule: times("day", "days"), amount: amount)
            case .hollowZero: return Line(title: "Hollow Zero", rule: times("week", "weeks"), amount: amount)
            case .shiyuDefense: return Line(title: "Shiyu Defense", rule: times("cycle", "cycles"), amount: amount)
            case .deadlyAssault: return Line(title: "Deadly Assault", rule: times("cycle", "cycles"), amount: amount)
            case .checkIn: return Line(title: "Check-in", rule: times("reward", "rewards"), amount: amount)
            case .scratchCard: return Line(title: "Scratch card", rule: times("day", "days"), amount: amount)
            case .maintenance: return Line(title: "Maintenance", rule: times("patch", "patches"), amount: amount)
            case .livestream: return Line(title: "Livestream", rule: times("code set", "code sets"), amount: amount)
            case .events: return Line(title: "Events", rule: "estimate", amount: "≈ \(amount)")
            case .membershipDaily: return Line(title: "Inter-Knot Pass", rule: times("day", "days"), amount: amount)
            case .membershipMonochrome:
                return Line(title: "Pass Monochrome", rule: times("purchase", "purchases"), amount: amount)
            case .cityFund:
                let tapes = line.encryptedMasterTapes
                return Line(title: "City Fund", rule: tapes > 0 ? "estimate · \(tapes) Encrypted" : "estimate",
                            amount: "≈ \(amount)")
            }
        }
    }

    struct Wallet: Hashable, Sendable {
        let polychromes: Int
        let encrypted: Int
        let master: Int
        let boopons: Int
        let polychromePulls: Int
        let signal: Int
        let signalTapes: Int
        let onHand: Int
        let setLabel: String
        let isSet: Bool
        let now: Int
        let byHorizon: Int
        let horizonLabel: String
        let plan: PatchIncomeCalculator.Plan
        let firstDay: GameDay
        let horizon: GameDay
        let ratesNote: String

        init(_ context: PullsContext, horizon: GameDay, byHorizon: Int) {
            let wallet = context.planner.wallet ?? .empty
            polychromes = wallet.polychromes
            encrypted = wallet.encryptedMasterTapes
            master = wallet.masterTapes
            boopons = wallet.boopons
            polychromePulls = wallet.polychromes / PullWallet.polychromesPerPull
            signal = wallet.residualSignal
            signalTapes = wallet.residualSignalTapes
            onHand = wallet.totalLimitedPullsWithResidualSignal
            isSet = context.planner.wallet != nil
            setLabel = context.planner.walletSetAt.map { "You set it · " + context.format.day($0) } ?? "Not set"
            now = wallet.limitedPulls
            self.byHorizon = byHorizon
            horizonLabel = context.format.day(horizon)
            plan = context.planner.income
            firstDay = context.today
            self.horizon = horizon
            ratesNote = "Game income rates · \(context.input.region.pullsTitle) server"
        }

        var selectedIncome: PatchIncomeCalculator.Plan? { horizon == firstDay ? nil : plan }
        var added: Int { byHorizon - now }
    }
}
