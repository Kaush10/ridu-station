import Foundation
import Observation
import StationCore
import StationDesignKit

struct PullsBoard: Hashable, Sendable {
    enum Tone: Hashable, Sendable {
        case green, text, amber, faint
    }

    var readout: String { overview.readout }
    let overview: Overview
    let plans: Plans
    let odds: Odds?
    let farming: PullsForecast.Budget
    let lip: LipTone
    let income: Income
    let wallet: Wallet
    let dials: [Dial]
    let bangboo: Bangboo
    let alert: Alert?
    let pityNote: PityNote?
    let targets: [Target]
    let targetHint: String?
    let onNow: OnNow?
    let next: NextPhase?

    static let closingWindow: TimeInterval = 48 * 3600

    nonisolated struct Simulation: Hashable, Sendable {
        let planner: PullPlanner
        let currentBudget: Int
        let projectedBudget: Int

        struct Reports: Sendable {
            let current: PullSimulationReport
            let future: PullSimulationReport?
        }

        @concurrent func run(engine: GachaProbabilityEngine = .init()) async -> Reports? {
            StationPerf.boardBuild.withIntervalSignpost("PullsBoard") {
                guard !Task.isCancelled, !planner.activeGoals.isEmpty,
                      let current = try? planner.simulate(budget: currentBudget, engine: engine),
                      !Task.isCancelled else { return nil }
                let future = projectedBudget == currentBudget ? current
                    : try? planner.simulate(budget: projectedBudget, engine: engine)
                return Reports(current: current, future: future)
            }
        }
    }

    let simulation: Simulation

    @Observable final class Memo {
        @ObservationIgnored private var cached: (
            core: PullsContext.CoreInput,
            reportsMatch: Simulation.Reports?,
            board: PullsBoard,
            validFrom: Date,
            validUntil: Date
        )?
        private var completed: (input: Simulation, reports: Simulation.Reports?)?
        private(set) var buildCount = 0

        func value(for inputs: PublicInputs, horizon: GameDay?) -> PullsBoard {
            let core = PullsContext.CoreInput(inputs, horizon: horizon)
            let now = inputs.now
            let completed = completed
            if let cached, cached.core == core,
               now >= cached.validFrom, now < cached.validUntil {
                let wantReports = completed?.input == cached.board.simulation ? completed?.reports : nil
                if (cached.reportsMatch == nil) == (wantReports == nil) {
                    return cached.board
                }
            }
            let input = PullsContext.Input(core: core, now: now, inputs: inputs)
            let context = PullsContext(input, engine: GachaProbabilityEngine())
            let budget = PullsForecast.Budget(context)
            let simulation = Simulation(planner: context.planner, currentBudget: context.walletNow,
                                        projectedBudget: budget.byHorizon)
            let reports = completed?.input == simulation ? completed?.reports : nil
            let board = PullsBoard(context, budget: budget, simulation: simulation, reports: reports)
            let (validFrom, validUntil) = PullsBoard.validityWindow(for: inputs, context: context, board: board)
            cached = (core, reports, board, validFrom, validUntil)
            return board
        }

        func prepare(_ input: Simulation, isCurrent: () -> Bool) async {
            guard (completed?.input != input || completed?.reports == nil), !input.planner.activeGoals.isEmpty else { return }
            let reports = await input.run()
            guard !Task.isCancelled, isCurrent(), completed?.input != input || completed?.reports == nil else { return }
            cached = nil
            completed = (input, reports)
            buildCount += 1
        }
    }

    static func validityWindow(for inputs: PublicInputs, context: PullsContext, board: PullsBoard)
        -> (validFrom: Date, validUntil: Date)
    {
        let now = context.now
        let region = context.input.region
        var validFrom = Date.distantPast
        var validUntil = Date.distantFuture
        func bound(_ date: Date) {
            if date <= now {
                if date > validFrom { validFrom = date }
            } else if date < validUntil {
                validUntil = date
            }
        }
        func boundStrictlyAfter(_ date: Date) {
            if date < now {
                let after = Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate.nextUp)
                if after <= now, after > validFrom { validFrom = after }
            } else {
                validFrom = now
            }
        }
        func boundSpanCountdown(until end: Date) {
            bound(end)
            let rem = end.timeIntervalSince(now)
            if rem <= 0 { return }
            if rem >= 3600 {
                let h = Int(rem) / 3600
                let lower = end.addingTimeInterval(-Double(h + 1) * 3600)
                let upper = end.addingTimeInterval(-Double(h) * 3600)
                boundStrictlyAfter(lower)
                if upper > now { bound(upper) } else { validUntil = now }
            } else {
                let m = max(1, Int((rem / 60).rounded(.up)))
                let lower = end.addingTimeInterval(-Double(m) * 60)
                let upper = end.addingTimeInterval(-Double(m - 1) * 60)
                boundStrictlyAfter(lower)
                if upper > now { bound(upper) } else { validUntil = now }
            }
        }
        func boundAge(since synced: Date) {
            let elapsed = now.timeIntervalSince(synced)
            if elapsed < 60 {
                bound(synced)
                bound(synced.addingTimeInterval(60))
            } else if elapsed >= 3600 {
                let h = Int(elapsed) / 3600
                bound(synced.addingTimeInterval(Double(h) * 3600))
                bound(synced.addingTimeInterval(Double(h + 1) * 3600))
            } else {
                let m = max(1, Int((elapsed / 60).rounded(.up)))
                let lower = synced.addingTimeInterval(Double(max(1, m - 1)) * 60)
                let upper = synced.addingTimeInterval(Double(m) * 60)
                boundStrictlyAfter(lower)
                if upper > now { bound(upper) } else { validUntil = now }
            }
        }

        // Daily reset boundaries (today, alreadyInWallet, horizon).
        let todayStart = context.clock.start(of: context.today)
        bound(todayStart)
        bound(context.clock.nextDailyReset(after: now))

        // Banner windows & 48h closing window.
        for banner in context.input.banners {
            let interval = banner.window.interval(on: region)
            bound(interval.start)
            bound(interval.end)
            bound(interval.end.addingTimeInterval(-Self.closingWindow))
        }

        // Endgame schedule boundaries used by PatchIncomeCalculator.Schedule & lastAssaultOpens.
        let endgame = context.catalog.endgame
        for window in endgame.shiyuWindows { bound(window.opens); bound(window.closes) }
        let scheduled = CatalogEndgame.scheduledShiyuWindow(at: now, on: region)
        bound(scheduled.opens); bound(scheduled.closes); bound(scheduled.closes.addingTimeInterval(1))
        for lineup in endgame.assaultLineups { bound(lineup.opens); bound(lineup.closes) }
        if let brief = inputs.companion.currentAssaultBrief { bound(brief.startsAt); bound(brief.endsAt) }
        for brief in inputs.companion.recentAssaultBriefs { bound(brief.startsAt); bound(brief.endsAt) }
        let lastShiyuOpens = endgame.shiyuWindows.map(\.opens).filter { $0 <= now }.max()
            ?? endgame.shiyuWindow(at: now, on: region).opens
        if let schedule = PatchIncomeCalculator.Schedule(
            at: now, endgame: endgame, lastShiyuOpens: lastShiyuOpens,
            lastAssaultOpens: context.input.lastAssaultOpens, banners: context.schedule
        ) {
            let rates = PatchIncomeCalculator.Rates()
            // A rewind can cross a projected cycle after the last published opening.
            for reset in [schedule.nextShiyuDefenseReset, schedule.nextDeadlyAssaultReset] {
                bound(reset)
                bound(reset.addingTimeInterval(-Double(rates.endgameCycleDays * 86_400)))
            }
            bound(schedule.nextPatchStart)
            bound(schedule.nextPatchStart.addingTimeInterval(-Double(rates.livestreamLeadDays * 86_400)))
            if let membership = schedule.nextMembershipPurchase {
                bound(membership)
            } else {
                // Purchases anchored on now count through the inclusive last second of the horizon.
                let cutoff = context.clock.nextDailyReset(after: now).addingTimeInterval(-1)
                bound(Date(timeIntervalSinceReferenceDate: cutoff.timeIntervalSinceReferenceDate.nextUp))
            }
        }

        // Synced pity age strings on Agent / W-Engine dials.
        for channel in [SignalChannel.exclusive, .wEngine] {
            if let entry = context.planner.pity[channel], entry.source == .signalSearch, let synced = entry.setAt {
                boundAge(since: synced)
            }
        }

        // Live target countdowns, urgent alert, and hard-pity note countdowns.
        for target in board.targets {
            if case .onNow(_, let ends) = target.banner {
                boundSpanCountdown(until: ends)
            }
        }
        if case .hard(let target, _, _) = board.pityNote,
           let end = target?.banner.end ?? context.schedule.current?.interval.end {
            boundSpanCountdown(until: end)
        }
        return (validFrom, validUntil)
    }

    init(_ inputs: PublicInputs, engine: GachaProbabilityEngine = GachaProbabilityEngine()) async {
        let context = PullsContext(inputs, engine: engine)
        let budget = PullsForecast.Budget(context)
        let simulation = Simulation(planner: context.planner, currentBudget: context.walletNow,
                                    projectedBudget: budget.byHorizon)
        self.init(context, budget: budget, simulation: simulation, reports: await simulation.run(engine: engine))
    }

    private init(_ context: PullsContext, budget: PullsForecast.Budget, simulation: Simulation,
                 reports: Simulation.Reports?) {
        self.simulation = simulation
        odds = reports.map { Odds(context: context, budget: budget, current: $0.current, future: $0.future) }
        let goals = odds?.goals ?? []
        var described: Set<SignalChannel> = []
        let targets = goals.enumerated().compactMap { index, goal -> Target? in
            guard let target = goal.target else { return nil }
            return Target(context, goal: goal, target: target, number: index + 1,
                          describesChannel: described.insert(target.channel).inserted)
        }
        let urgent = targets.first { $0.banner.closes(within: Self.closingWindow, at: context.now) }

        plans = Plans(context.planner)
        farming = budget
        let pity = context.planner.pity(on: .exclusive)
        overview = Overview(now: odds?.now, horizon: odds?.horizon, budget: context.walletNow,
                            pity: "Pity \(pity.pulls) · " + (pity.guaranteed ? "Guaranteed" : "50/50"),
                            navigation: [
                                NavigationRow(destination: .history, count: context.history.records.count),
                                NavigationRow(destination: .archivedPlans, count: plans.archived.count),
                                NavigationRow(destination: .liveBanners,
                                              count: context.schedule.current?.banners.count ?? 0),
                            ])
        income = Income(context, horizon: budget.horizon, projection: budget.projection, byHorizon: budget.byHorizon)
        wallet = Wallet(context, horizon: budget.horizon, byHorizon: budget.byHorizon)
        dials = [SignalChannel.exclusive, .wEngine].map { Dial(context, channel: $0) }
        bangboo = Bangboo(context)
        alert = urgent.map { Alert($0, context: context, goals: goals) }
        pityNote = PityNote(context, dials: dials, targets: targets)
        self.targets = targets
        let featured = context.schedule.current?.banners.filter { $0.channel == .exclusive }
            .compactMap { $0.featuredS.first.flatMap(context.catalog.agent(named:))?.name } ?? []
        targetHint = targets.isEmpty && !featured.isEmpty ? featured.joined(separator: ", ") + " on now" : nil
        onNow = OnNow(context, targets: targets)
        next = NextPhase(context, targets: targets)
        lip = urgent != nil || dials.contains { $0.verdict != .calm }
            ? .amber : .unlit
    }

    struct Dial: Hashable, Sendable {
        enum Verdict: Hashable, Sendable {
            case calm, soft, hard
        }

        let channel: SignalChannel
        private(set) var pity: Int
        let hardPity: Int
        let source: String
        let softPityStart: Int
        let guaranteed: Bool
        let odds: String

        init(_ context: PullsContext, channel: SignalChannel) {
            let model = context.engine.model(for: channel)
            let pity = context.planner.pity(on: channel)
            self.channel = channel
            self.pity = pity.pulls
            hardPity = model.hardPity
            if let entry = context.planner.pity[channel], entry.source == .signalSearch, let synced = entry.setAt {
                source = "Synced · " + PullsFormat.age(since: synced, now: context.now)
            } else {
                source = "Manual"
            }
            softPityStart = model.softPityStart
            guaranteed = pity.guaranteed
            let featured = Int((model.featuredRate * 100).rounded())
            odds = "\(featured)/\(100 - featured)"
        }

        func scrubbed(by points: Double) -> Self {
            var preview = self
            let change = Int((points / 3).rounded())
            preview.pity = min(range.upperBound, max(range.lowerBound, pity + change))
            return preview
        }

        var title: String { channel == .exclusive ? "Agent" : "W-Engine" }
        var toGo: Int { max(0, hardPity - pity) }
        var verdict: Verdict { pity >= hardPity - 1 ? .hard : pity >= softPityStart ? .soft : .calm }
        var caption: String { verdict == .hard ? "Next pull" : "\(toGo) to go" }
        var keyTitle: String { guaranteed ? "Guaranteed" : odds }
        var range: ClosedRange<Int> { 0...(hardPity - 1) }
    }

    struct Bangboo: Hashable, Sendable {
        let pity: Int
        let hardPity: Int
        let boopons: Int
        let percent: Int

        init(_ context: PullsContext) {
            let pity = context.planner.pity(on: .bangboo)
            self.pity = pity.pulls
            hardPity = context.engine.model(for: .bangboo).hardPity
            boopons = context.planner.wallet?.boopons ?? 0
            let odds = context.engine.pullsToNextS(on: .bangboo, from: pity)?.probability(within: boopons) ?? 0
            percent = boopons > 0 ? PullsFormat.percent(odds) : 0
        }

        var caption: String {
            boopons > 0 ? "\(boopons) Boopons reach \(pity + min(hardPity - pity, boopons))" : "No Boopons yet"
        }

        var tone: Tone { percent >= 100 ? .green : boopons == 0 ? .faint : .text }
        var pityFraction: Double { Double(pity) / Double(hardPity) }
        var booponFraction: Double { Double(min(boopons, max(0, hardPity - pity))) / Double(hardPity) }
    }

    struct Alert: Hashable, Sendable {
        let target: Target
        let title: String
        let detail: String

        init(_ target: Target, context: PullsContext, goals: [Goal]) {
            self.target = target
            let left = target.banner.end.map { $0.timeIntervalSince(context.now) } ?? 0
            title = "\(target.name)'s banner ends in \(PullsFormat.span(left))"
            let now = context.walletNow
            let odds = goals.first { $0.target == target.target }?.nowProbability ?? 0
            let cover = odds >= 1 - 1e-9 ? "\(now) pulls cover it" : "\(PullsFormat.percent(odds))% with \(now) pulls"
            let ends = target.banner.end.map { " · " + context.format.weekdayDay($0) } ?? ""
            detail = "Target \(target.number) · \(cover)\(ends)"
        }
    }

    enum PityNote: Hashable, Sendable {
        case soft(target: Target?, title: String, detail: String)
        case hard(target: Target?, title: String, detail: String)
        case coldStart

        init?(_ context: PullsContext, dials: [Dial], targets: [Target]) {
            if let dial = dials.first(where: { $0.verdict != .calm }) {
                let target = targets.first { $0.target.channel == dial.channel }
                let name = dial.guaranteed ? target?.name : nil
                if dial.verdict == .hard {
                    let left = target?.banner.end ?? context.schedule.current?.interval.end
                    let time = left.map { " · \(PullsFormat.span($0.timeIntervalSince(context.now))) left" } ?? ""
                    self = .hard(target: target, title: "Next pull is \(name ?? "an S-rank")",
                                 detail: "Hard pity" + time)
                } else {
                    self = .soft(target: target, title: "\(name ?? "An S-rank") within \(dial.toGo) pulls",
                                 detail: "Odds climb every pull past \(dial.softPityStart)")
                }
                return
            }
            guard context.planner.pity.isEmpty, context.history.isEmpty else { return nil }
            self = .coldStart
        }
    }
}

struct PullsContext {
    struct CoreInput: Equatable {
        let region: ServerRegion
        let catalog: PublicCatalog
        let planner: PullPlanner
        let history: PullHistory
        let banners: [SignalBanner]
        let remoteArt: Bool
        let isLinked: Bool
        let assaultRevision: UInt64
        let todaySnapshot: TodaySnapshot?
        let checkInSignedToday: Bool?
        let horizon: GameDay?

        init(_ inputs: PublicInputs, horizon: GameDay? = nil) {
            region = inputs.region
            catalog = inputs.catalog
            planner = inputs.archive.plans.planner(of: inputs.uid)
            history = inputs.uid.map { inputs.archive.pulls.history(of: $0) } ?? PullHistory()
            banners = inputs.banners?.content ?? []
            remoteArt = inputs.remoteArt
            isLinked = inputs.account.isLinked
            assaultRevision = inputs.companion.assaultRevision
            todaySnapshot = inputs.today
            checkInSignedToday = inputs.checkIn?.signedToday
            self.horizon = horizon
        }
    }

    struct Input: Equatable {
        let now: Date
        let region: ServerRegion
        let catalog: PublicCatalog
        let planner: PullPlanner
        let history: PullHistory
        let banners: [SignalBanner]
        let remoteArt: Bool
        let isLinked: Bool
        let lastAssaultOpens: Date?
        let claimed: Set<PatchIncomeCalculator.Source>

        init(core: CoreInput, now: Date, inputs: PublicInputs) {
            self.now = now
            region = core.region
            catalog = core.catalog
            var planner = core.planner
            if let horizon = core.horizon {
                if let id = planner.activePlanID {
                    planner.setHorizonOverride(horizon, for: id, at: planner.activePlan?.updatedAt ?? now)
                } else {
                    planner.horizon = horizon
                }
            }
            self.planner = planner
            history = core.history
            banners = core.banners
            remoteArt = core.remoteArt
            isLinked = core.isLinked
            lastAssaultOpens = catalog.endgame.assaultLineups.lazy.map(\.opens).filter { $0 <= now }.max()
                ?? inputs.activeAssaultBrief?.startsAt
                ?? inputs.companion.recentAssaultBriefs.lazy.map(\.startsAt).filter { $0 <= now }.max()
            claimed = Self.alreadyInWallet(inputs, planner: planner)
        }

        init(_ inputs: PublicInputs, horizon: GameDay? = nil) {
            self.init(core: CoreInput(inputs, horizon: horizon), now: inputs.now, inputs: inputs)
        }

        private static func alreadyInWallet(_ inputs: PublicInputs, planner: PullPlanner)
            -> Set<PatchIncomeCalculator.Source> {
            guard inputs.account.isLinked, let snapshot = inputs.today,
                  inputs.clock.day(containing: snapshot.readAt) == inputs.clock.day(containing: inputs.now),
                  let setAt = planner.walletSetAt, setAt >= snapshot.readAt
            else { return [] }
            var claimed: Set<PatchIncomeCalculator.Source> = []
            if snapshot.engagement.current >= snapshot.engagement.max { claimed.insert(.dailies) }
            if snapshot.scratchCard == .scratched { claimed.insert(.scratchCard) }
            if inputs.checkIn?.signedToday == true { claimed.insert(.checkIn) }
            return claimed
        }
    }

    let input: Input
    let engine: GachaProbabilityEngine
    let format: PullsFormat
    let clock: GameClock
    let today: GameDay
    let schedule: SignalBannerSchedule
    let walletNow: Int

    var now: Date { input.now }
    var catalog: PublicCatalog { input.catalog }
    var planner: PullPlanner { input.planner }
    var history: PullHistory { input.history }

    init(_ inputs: PublicInputs, engine: GachaProbabilityEngine) {
        self.init(Input(inputs), engine: engine)
    }

    init(_ input: Input, engine: GachaProbabilityEngine) {
        self.input = input
        self.engine = engine
        format = PullsFormat(region: input.region)
        clock = input.region.clock
        today = input.region.clock.day(containing: input.now)
        schedule = SignalBannerSchedule(input.banners, region: input.region, at: input.now)
        walletNow = input.planner.wallet?.limitedPulls ?? 0
    }

    func art(_ url: URL?) -> URL? { input.remoteArt ? url : nil }

    func banner(for target: PullTarget) -> PullsBoard.BannerSlot {
        guard let banner = schedule.banner(for: target, in: catalog) else { return .unknown }
        let interval = banner.window.interval(on: input.region)
        return interval.start <= now ? .onNow(banner.phase, ends: interval.end)
            : .later(banner.phase, opens: interval.start, ends: interval.end)
    }

    func name(of target: PullTarget) -> String {
        switch target.copy {
        case .mindscape:
            return catalog.agent(target.agent)?.name ?? "Agent \(target.agent.rawValue)"
        case .wEngine:
            return catalog.signatureWEngine(of: target.agent)?.name
                ?? "\(catalog.agent(target.agent)?.name ?? "Agent \(target.agent.rawValue)")'s W-Engine"
        }
    }
}

extension PullsBoard {
    enum BannerSlot: Hashable, Sendable {
        case onNow(Int, ends: Date)
        case later(Int, opens: Date, ends: Date)
        case unknown

        var end: Date? {
            switch self {
            case .onNow(_, let ends), .later(_, _, let ends): ends
            case .unknown: nil
            }
        }

        var isOn: Bool { if case .onNow = self { true } else { false } }

        func closes(within window: TimeInterval, at now: Date) -> Bool {
            guard case .onNow(_, let ends) = self else { return false }
            return ends.timeIntervalSince(now) < window
        }
    }
}
