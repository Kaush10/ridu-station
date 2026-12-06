import Foundation
import StationCore
import StationDesignKit

struct PullsBoard: Hashable, Sendable {
    enum Tone: Hashable, Sendable {
        case green, text, amber, faint
    }

    let readout: String
    let lip: LipTone
    let head: Head?
    let income: Income
    let wallet: Wallet
    let pitySource: String
    let dials: [Dial]
    let bangboo: Bangboo
    let alert: Alert?
    let pityNote: PityNote?
    let shortfall: Shortfall?
    let targets: [Target]
    let targetHint: String?
    let onNow: OnNow?
    let next: NextPhase?
    let history: History?

    static let closingWindow: TimeInterval = 48 * 3600

    struct Memo {
        private var presentation = StationLiveMemo<PullsContext.Input, PullsBoard>()
        private var analysis = StationLiveMemo<Analysis.Input, Analysis>()

        var buildCount: Int { analysis.buildCount }

        mutating func value(for inputs: PublicInputs, horizon: GameDay?) -> PullsBoard {
            let input = PullsContext.Input(inputs, horizon: horizon)
            return presentation.value(for: input) {
                let context = PullsContext(input, engine: GachaProbabilityEngine())
                let budget = PullsForecast.Budget(context)
                let key = Analysis.Input(planner: context.planner, history: context.history,
                                         standardPool: context.catalog.standardPool, byHorizon: budget.byHorizon)
                let prepared = analysis.value(for: key) {
                    StationPerf.boardBuild.withIntervalSignpost("PullsBoard") {
                        Analysis(context, byHorizon: budget.byHorizon)
                    }
                }
                return PullsBoard(context, budget: budget, analysis: prepared)
            }
        }
    }

    private struct Analysis {
        struct Input: Equatable {
            let planner: PullPlanner
            let history: PullHistory
            let standardPool: StandardPool
            let byHorizon: Int
        }

        let oddsByHorizon: [PullTargetOdds]
        let oddsNow: [PullTargetOdds]
        let dials: [Dial]
        let bangboo: Bangboo
        let history: History?

        init(_ context: PullsContext, byHorizon: Int) {
            oddsByHorizon = context.odds(budget: byHorizon)
            oddsNow = context.odds(budget: context.walletNow)
            dials = [SignalChannel.exclusive, .wEngine].map { Dial(context, channel: $0) }
            bangboo = Bangboo(context)
            history = History(context)
        }
    }

    init(_ inputs: PublicInputs, engine: GachaProbabilityEngine = GachaProbabilityEngine()) {
        let context = PullsContext(inputs, engine: engine)
        let budget = PullsForecast.Budget(context)
        self.init(context, budget: budget, analysis: Analysis(context, byHorizon: budget.byHorizon))
    }

    private init(_ context: PullsContext, budget: PullsForecast.Budget, analysis: Analysis) {
        let forecast = PullsForecast(context, budget: budget, oddsByHorizon: analysis.oddsByHorizon)
        let targets = forecast.targets
        let urgent = targets.first { $0.banner.closes(within: Self.closingWindow, at: context.now) }

        readout = "\(context.walletNow) PULLS · PITY \(context.planner.pity(on: .exclusive).pulls) · "
            + (context.planner.pity(on: .exclusive).guaranteed ? "GUAR." : "50/50")
        head = Head(context, forecast: forecast)
        income = forecast.income
        wallet = forecast.wallet
        pitySource = Self.source(context)
        dials = analysis.dials
        bangboo = analysis.bangboo
        alert = urgent.map { Alert($0, context: context, oddsNow: analysis.oddsNow) }
        pityNote = PityNote(context, dials: dials, targets: targets)
        shortfall = forecast.shortfall
        self.targets = targets
        let featured = context.schedule.current?.banners.filter { $0.channel == .exclusive }
            .compactMap { $0.featuredS.first.flatMap(context.catalog.agent(named:))?.name } ?? []
        targetHint = targets.isEmpty && !featured.isEmpty ? featured.joined(separator: ", ") + " on now" : nil
        onNow = OnNow(context, targets: targets)
        next = NextPhase(context, targets: targets)
        history = analysis.history
        lip = urgent != nil || dials.contains { $0.verdict != .calm } || forecast.shortfall?.covered == false
            ? .amber : .unlit
    }

    private static func source(_ context: PullsContext) -> String {
        guard let set = context.planner.pity[.exclusive] else { return "Set by hand" }
        let day = set.setAt.map { " · " + context.format.day($0) } ?? ""
        switch set.source {
        case .signalSearch: return "Signal Search" + day
        case .manual: return "Set by hand" + day
        }
    }

    struct Dial: Hashable, Sendable {
        enum Verdict: Hashable, Sendable {
            case calm, soft, hard
        }

        let channel: SignalChannel
        let pity: Int
        let hardPity: Int
        let softPityStart: Int
        let guaranteed: Bool
        let odds: String

        init(_ context: PullsContext, channel: SignalChannel) {
            let model = context.engine.model(for: channel)
            let pity = context.planner.pity(on: channel)
            self.channel = channel
            self.pity = pity.pulls
            hardPity = model.hardPity
            softPityStart = model.softPityStart
            guaranteed = pity.guaranteed
            let featured = Int((model.featuredRate * 100).rounded())
            odds = "\(featured)/\(100 - featured)"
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
            boopons > 0 ? "\(boopons) Boopons reach \(min(hardPity, pity + boopons))" : "No Boopons yet"
        }

        var tone: Tone { percent >= 100 ? .green : boopons == 0 ? .faint : .text }
        var pityFraction: Double { Double(pity) / Double(hardPity) }
        var booponFraction: Double { Double(min(boopons, max(0, hardPity - pity))) / Double(hardPity) }
    }

    struct Alert: Hashable, Sendable {
        let target: Target
        let title: String
        let detail: String

        init(_ target: Target, context: PullsContext, oddsNow: [PullTargetOdds]) {
            self.target = target
            let left = target.banner.end.map { $0.timeIntervalSince(context.now) } ?? 0
            title = "\(target.name)'s banner ends in \(PullsFormat.span(left))"
            let now = context.walletNow
            let odds = oddsNow.first { $0.target == target.target }?.probability ?? 0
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

    struct History: Hashable, Sendable {
        let kept: Int
        let won: Int
        let played: Int
        let average: Double?
        let percentile: Int?

        init?(_ context: PullsContext) {
            guard !context.history.isEmpty else { return nil }
            let luck = PullLuck(history: context.history, channel: .exclusive,
                                standardPool: context.catalog.standardPool.itemIDs, engine: context.engine)
            kept = context.history.records.count
            won = luck.summary.fiftyFiftyWins
            played = luck.summary.fiftyFiftyWins + luck.summary.fiftyFiftyLosses
            average = luck.summary.averagePullsPerS
            percentile = luck.percentile.map { Int($0.rounded()) }
        }

        var keptLabel: String { "\(PullsFormat.number(kept)) pulls kept" }
    }
}

struct PullsContext {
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

        init(_ inputs: PublicInputs, horizon: GameDay? = nil) {
            now = inputs.now
            region = inputs.region
            catalog = inputs.catalog
            var planner = inputs.archive.plans.planner(of: inputs.uid)
            if let horizon { planner.horizon = horizon }
            self.planner = planner
            history = inputs.uid.map { inputs.archive.pulls.history(of: $0) } ?? PullHistory()
            banners = inputs.banners?.content ?? []
            remoteArt = inputs.remoteArt
            isLinked = inputs.account.isLinked
            lastAssaultOpens = catalog.endgame.assaultLineups.lazy.map(\.opens).filter { $0 <= inputs.now }.max()
                ?? inputs.activeAssaultBrief?.startsAt
                ?? inputs.companion.recentAssaultBriefs.lazy.map(\.startsAt).filter { $0 <= inputs.now }.max()
            claimed = Self.alreadyInWallet(inputs, planner: planner)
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

    func odds(budget: Int) -> [PullTargetOdds] {
        (try? planner.plan.solve(budget: budget, engine: engine)) ?? []
    }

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
