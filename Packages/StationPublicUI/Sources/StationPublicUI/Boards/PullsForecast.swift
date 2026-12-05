import Foundation
import StationCore

struct PullsForecast {
    let horizon: GameDay
    let byHorizon: Int
    let byPlan: [PatchIncomeCalculator.Plan: Int]
    let projection: PatchIncomeCalculator.Projection?
    let oddsByHorizon: [PullTargetOdds]
    let oddsNow: [PullTargetOdds]
    let income: PullsBoard.Income
    let wallet: PullsBoard.Wallet
    let shortfall: PullsBoard.Shortfall?
    let targets: [PullsBoard.Target]

    init(_ context: PullsContext) {
        let planner = context.planner
        let clock = context.clock
        let versionEndDay = context.schedule.versionEnds.map { clock.day(containing: $0) }
        let fallback = context.today.adding(days: PatchIncomeCalculator.Rates().patchDays)
        let horizon = max(context.today, planner.horizon ?? versionEndDay ?? fallback)
        let until = clock.start(of: horizon.adding(days: 1)).addingTimeInterval(-1)
        let endgame = context.catalog.endgame
        let lastShiyuOpens = endgame.shiyuWindows.map(\.opens).filter { $0 <= context.now }.max()
            ?? endgame.shiyuWindow(at: context.now, on: context.inputs.region).opens
        let lastAssaultOpens = endgame.assaultLineups.map(\.opens).filter { $0 <= context.now }.max()
            ?? context.inputs.activeAssaultBrief?.startsAt
            ?? context.inputs.companion.recentAssaultBriefs.map(\.startsAt).filter { $0 <= context.now }.max()
        let schedule = PatchIncomeCalculator.Schedule(
            at: context.now, endgame: endgame,
            lastShiyuOpens: lastShiyuOpens,
            lastAssaultOpens: lastAssaultOpens,
            banners: context.schedule)
        let calculator = PatchIncomeCalculator(region: context.inputs.region)
        let claimed = Self.alreadyInWallet(context)
        let wallet = planner.wallet ?? .empty
        var byPlan: [PatchIncomeCalculator.Plan: Int] = [:]
        var projections: [PatchIncomeCalculator.Plan: PatchIncomeCalculator.Projection] = [:]
        for plan in PatchIncomeCalculator.Plan.allCases {
            guard let schedule else { byPlan[plan] = wallet.limitedPulls; continue }
            let projection = calculator.project(plan, from: context.now, until: until, schedule: schedule,
                                                alreadyClaimed: claimed)
            projections[plan] = projection
            byPlan[plan] = projection.limitedPulls(startingFrom: wallet)
        }
        let byHorizon = byPlan[planner.income] ?? wallet.limitedPulls
        self.horizon = horizon
        self.byHorizon = byHorizon
        self.byPlan = byPlan
        projection = projections[planner.income]
        oddsByHorizon = (try? planner.plan.solve(budget: byHorizon, engine: context.engine)) ?? []
        oddsNow = (try? planner.plan.solve(budget: wallet.limitedPulls, engine: context.engine)) ?? []
        let targets = Self.targets(context, odds: oddsByHorizon)
        self.targets = targets
        income = PullsBoard.Income(context, horizon: horizon, projection: projection, byHorizon: byHorizon)
        self.wallet = PullsBoard.Wallet(context, horizon: horizon, byHorizon: byHorizon,
                                        lastDay: max(horizon, versionEndDay ?? horizon))
        shortfall = PullsBoard.Shortfall(context, horizon: horizon, until: until, odds: oddsByHorizon, targets: targets,
                                         byPlan: byPlan)
    }

    static func alreadyInWallet(_ context: PullsContext) -> Set<PatchIncomeCalculator.Source> {
        guard context.inputs.account.isLinked, let snapshot = context.inputs.today,
              context.clock.day(containing: snapshot.readAt) == context.today,
              let setAt = context.planner.walletSetAt, setAt >= snapshot.readAt
        else { return [] }
        var claimed: Set<PatchIncomeCalculator.Source> = []
        if snapshot.engagement.current >= snapshot.engagement.max { claimed.insert(.dailies) }
        if snapshot.scratchCard == .scratched { claimed.insert(.scratchCard) }
        if context.inputs.checkIn?.signedToday == true { claimed.insert(.checkIn) }
        return claimed
    }

    private static func targets(_ context: PullsContext, odds: [PullTargetOdds]) -> [PullsBoard.Target] {
        var described: Set<SignalChannel> = []
        return odds.enumerated().map { index, odds in
            let channel = odds.target.channel
            let first = described.insert(channel).inserted
            return PullsBoard.Target(context, odds: odds, number: index + 1, isHead: index == 0,
                                     describesChannel: first)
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

        init(_ context: PullsContext, odds: PullTargetOdds, number: Int, isHead: Bool, describesChannel: Bool) {
            let target = odds.target
            let agent = context.catalog.agent(target.agent)
            self.target = target
            self.number = number
            name = context.name(of: target)
            switch target.copy {
            case .mindscape: art = context.art(agent?.portrait)
            case .wEngine: art = context.art(context.catalog.signatureWEngine(of: target.agent)?.icon)
            }
            attribute = agent?.attribute
            probability = odds.probability
            banner = context.banner(for: target)
            var parts: [String] = []
            if case .later(let phase, _, _) = banner { parts.append("Phase \(phase)") }
            parts.append("50% by \(odds.pullsNeeded.fifty)")
            parts.append("95% by \(odds.pullsNeeded.ninetyFive)")
            if describesChannel {
                let pity = context.planner.pity(on: target.channel)
                let model = context.engine.model(for: target.channel)
                let featured = Int((model.featuredRate * 100).rounded())
                if model.featuredRate < 1 {
                    parts.append(pity.guaranteed ? "guaranteed" : "\(featured)/\(100 - featured)")
                }
            }
            detail = parts.joined(separator: " · ")
            canMarkPulled = isHead && (banner == .unknown || banner.isOn)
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
            asksToLink = !context.inputs.account.isLinked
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
        struct Mark: Hashable, Sendable {
            let text: String
            let day: GameDay
            let strong: Bool
        }

        let polychromes: Int
        let encrypted: Int
        let master: Int
        let boopons: Int
        let setLabel: String
        let isSet: Bool
        let now: Int
        let byHorizon: Int
        let horizonLabel: String
        let plan: PatchIncomeCalculator.Plan
        let firstDay: GameDay
        let lastDay: GameDay
        let horizon: GameDay
        let marks: [Mark]
        let ratesNote: String

        init(_ context: PullsContext, horizon: GameDay, byHorizon: Int, lastDay: GameDay) {
            let wallet = context.planner.wallet ?? .empty
            polychromes = wallet.polychromes
            encrypted = wallet.encryptedMasterTapes
            master = wallet.masterTapes
            boopons = wallet.boopons
            isSet = context.planner.wallet != nil
            setLabel = context.planner.walletSetAt.map { "You set it · " + context.format.day($0) } ?? "Not set"
            now = wallet.limitedPulls
            self.byHorizon = byHorizon
            horizonLabel = context.format.day(horizon)
            plan = context.planner.income
            firstDay = context.today
            self.lastDay = lastDay
            self.horizon = horizon
            var marks = [Mark(text: "Today", day: context.today, strong: false)]
            if let next = context.schedule.next, next.version == context.schedule.current?.version {
                let day = context.clock.day(containing: next.interval.start)
                if day > context.today, day <= lastDay {
                    marks.append(Mark(text: "Phase \(next.number)", day: day, strong: false))
                }
            }
            marks.append(Mark(text: horizonLabel, day: horizon, strong: true))
            self.marks = marks
            ratesNote = "Game income rates · \(context.inputs.region.pullsTitle) server"
        }

        var added: Int { byHorizon - now }
    }

    struct Shortfall: Hashable, Sendable {
        struct Suggestion: Hashable, Sendable {
            let title: String
            let figure: String
            let included: Bool
        }

        let covered: Bool
        let title: String
        let detail: String
        let figure: String
        let unit: String
        let fraction: Double
        let suggestions: [Suggestion]

        init?(_ context: PullsContext, horizon: GameDay, until: Date, odds: [PullTargetOdds], targets: [Target],
              byPlan: [PatchIncomeCalculator.Plan: Int]) {
            guard let last = targets.prefix(odds.count).lastIndex(where: { target in
                target.banner.end.map { $0 <= until } ?? false
            }) else { return nil }
            let chosen = context.planner.income
            let budget = byPlan[chosen] ?? 0, free = byPlan[.f2p] ?? 0
            let need = odds[last].pullsNeeded.eighty
            let short = need > budget
            guard short || (chosen != .f2p && need > free) else { return nil }
            covered = !short
            let day = context.format.day(horizon)
            title = short ? "Short by \(day)" : "Covered by \(day)"
            let due = targets[...last]
            let sure = due.filter { $0.probability >= 1 - 1e-9 }.map { $0.name }
            let likely = due.filter { $0.probability < 1 - 1e-9 }.map { $0.name }
            var clauses: [String] = []
            if !sure.isEmpty { clauses.append(Self.list(sure) + " for sure") }
            if !likely.isEmpty { clauses.append(Self.list(likely) + " at 80% odds") }
            let verb = due.count > 1 ? "take" : "takes"
            detail = clauses.joined(separator: " and ") + " \(verb) \(need)" + (short ? "" : " of \(budget)")
            figure = short ? "+\(need - budget)" : "+\(budget - free)"
            unit = short ? "pulls needed" : "pulls added"
            fraction = short ? Double(budget) / Double(max(1, need)) : Double(need) / Double(max(1, budget))
            let pass = byPlan[.interKnotPass] ?? free, fund = byPlan[.passAndCityFund] ?? pass
            suggestions = [
                Suggestion(title: "Inter-Knot Pass from today", figure: PullsFormat.signed(pass - free),
                           included: chosen != .f2p),
                Suggestion(title: "City Fund, Growth tier", figure: PullsFormat.signed(fund - pass),
                           included: chosen == .passAndCityFund),
            ]
        }

        static func list(_ names: [String]) -> String {
            names.count <= 1 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names.last!
        }
    }
}
