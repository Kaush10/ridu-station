import StationCore
import StationDesignKit
import SwiftUI

struct TodayScreen: View {
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    private var deckChoice: TodayDeckChoice { navigation.todayDeck }
    @State private var claim = TodayClaimStage()

    #if DEBUG || TESTFLIGHT
    private static let enablePendingTracking: Void = {
        PublicRemoteImagePending.isTracking = true
    }()
    #endif

    var body: some View {
        let inputs = station.inputs
        let projection = station.todayScreen
        let board = projection.board
        let cards = projection.cards
        let channels = projection.channels
        let codes = projection.codes
        let instrument = projection.instrument
        let broadcastBattery = projection.broadcastBattery
        let headReadout = projection.headReadout
        #if DEBUG || TESTFLIGHT
        let _ = Self.enablePendingTracking
        // Read in the same pass as the board: readiness and the inputs it vouches for change together.
        let firstScreen = TodayFirstScreen(board: board, cards: cards, channels: channels, codes: codes,
                                           inputs: inputs, ready: station.launchReadiness.isReady)
        #endif
        let wordmark = BrushWordmark.Name.today
        PublicHead(detent: navigation.detentBinding(for: .today), lip: board.lip, readout: TodayFormat.readout(board.readout),
                   pips: TodayFormat.pips(board.readout), title: wordmark.title, pageScrollIdentifier: "today.scroll",
                   pageContentOwnsLayout: true) {
            BrushWordmark(wordmark)
        } medium: {
            TodayInstrument(board: board, instrument: instrument, history: false).equatable()
                .modifier(TodayHeadReadout(base: headReadout, hasPass: cards.pass != nil, choice: deckChoice))
        } expanded: {
            if board.activity != nil {
                TodayInstrument(board: board, instrument: instrument, history: true).equatable()
            }
        } content: {
            TodayBody(board: board, accountCards: cards, channels: channels, broadcastBattery: broadcastBattery,
                      codes: codes, now: inputs.now, uid: inputs.uid, isReading: inputs.isReading, deckChoice: deckChoice)
        }
        #if DEBUG || TESTFLIGHT
        // Each pass reports what it laid out, with the art still loading in it, so the launch hatch opens onto a
        // drawn first screen. The closure reads only what this pass captured, never the station afresh.
        .overlayPreferenceValue(PublicRemoteImagePending.self) { pending in
            Color.clear
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .onChange(of: firstScreen.loading(pending), initial: true) { _, screen in
                    station.todayDrew(screen)
                }
        }
        #endif
        .toolbar {
            StationDrawerItem { TodayActions(board: board) }
        }
        .sheet(item: navigation.sheet(of: .today, where: { !$0.isAccount })) { route in
            switch route {
            case .day(let day): TodayDaySheet(day: day)
            case .event(let query): TodayEventSheet(query: query)
            case .codes: EventsCodesSheet()
            case .account, .accountPage, .cycle, .season, .teams, .share, .build, .bangboo,
                 .discDomains, .shareBuild, .pulls:
                EmptyView()
            }
        }
        .environment(\.todayClaim, claim)
        // Leaving Today mid-ceremony puts the ticket straight into its slot, so the stage never outlives the page.
        .onDisappear {
            claim.land()
            deckChoice.endVisit()
            #if DEBUG || TESTFLIGHT
            claim.rearm()
            #endif
        }
    }
}

struct TodayScreenProjection {
    let board: TodayBoard
    let cards: TodayAccountCards
    let channels: [TodayBroadcastChannel]
    let codes: TodayCodesCard?
    let instrument: TodayBatteryInstrument?
    let broadcastBattery: TodayBroadcastBattery?
    let headReadout: PublicHeadReadout

    @MainActor final class Memo {
        private struct CardsKey: Equatable {
            let slowGeneration: UInt64
            let membership: InterKnotMembershipHistory
            let blocked: HoYoLABError?
            let remoteArt: Bool
            let passDaysLeft: Int?
        }

        private struct ChannelsKey: Equatable {
            let slowGeneration: UInt64
            let banners: [SignalBanner]?
            let remoteArt: Bool
            let assaultRevision: UInt64
        }

        private struct CodesKey: Equatable {
            let slowGeneration: UInt64
            let hasNewCodes: Bool
            let redemptions: [CodeRedemption.Code: CodeRedemption]
            let canRedeemCodes: Bool
        }

        private struct BatteryKey: Equatable {
            let boardGeneration: UInt64
            let zone: TimeZone
        }

        private var cachedCards: (key: CardsKey, value: TodayAccountCards)?
        private var cachedChannels: (key: ChannelsKey, validFrom: Date, validUntil: Date, value: [TodayBroadcastChannel])?
        private var cachedCodes: (key: CodesKey, validFrom: Date, validUntil: Date, value: TodayCodesCard?)?
        private var cachedBattery: (
            key: BatteryKey,
            validFrom: Date,
            validUntil: Date,
            instrument: TodayBatteryInstrument?,
            broadcastBattery: TodayBroadcastBattery?,
            headReadout: PublicHeadReadout
        )?

        func value(board: TodayBoard, slowGeneration: UInt64, boardGeneration: UInt64,
                   inputs: PublicInputs) -> TodayScreenProjection {
            let now = inputs.now
            let clock = inputs.clock

            let blocked: HoYoLABError? = switch inputs.gate {
            case .paused(let error, _): error
            case .retryLater(let error, let date) where date > now: error
            default: nil
            }
            let cardsKey = CardsKey(
                slowGeneration: slowGeneration,
                membership: inputs.archive.membership,
                blocked: blocked,
                remoteArt: inputs.remoteArt,
                passDaysLeft: inputs.account.isLinked ? inputs.today?.interKnotPass.daysLeft(at: now) : nil
            )
            let cards: TodayAccountCards
            if let cachedCards, cachedCards.key == cardsKey {
                cards = cachedCards.value
            } else {
                let built = TodayAccountCards(in: inputs)
                cachedCards = (cardsKey, built)
                cards = built
            }

            let channelsKey = ChannelsKey(
                slowGeneration: slowGeneration,
                banners: inputs.banners?.content,
                remoteArt: inputs.remoteArt,
                assaultRevision: inputs.companion.assaultRevision
            )
            let channels: [TodayBroadcastChannel]
            if let cachedChannels, cachedChannels.key == channelsKey,
               now >= cachedChannels.validFrom, now < cachedChannels.validUntil {
                channels = cachedChannels.value
            } else {
                let built = TodayBroadcastChannel.channels(in: inputs)
                let (vf, vu) = Self.channelsValidityWindow(for: inputs)
                cachedChannels = (channelsKey, vf, vu, built)
                channels = built
            }

            let codesKey = CodesKey(
                slowGeneration: slowGeneration,
                hasNewCodes: board.activeNow.codes != nil,
                redemptions: inputs.redemptions,
                canRedeemCodes: inputs.canRedeemCodes
            )
            let codes: TodayCodesCard?
            if let cachedCodes, cachedCodes.key == codesKey,
               now >= cachedCodes.validFrom, now < cachedCodes.validUntil {
                codes = cachedCodes.value
            } else {
                let built = TodayCodesCard.resolve(board: board, inputs: inputs)
                let (vf, vu) = Self.codesValidityWindow(for: inputs)
                cachedCodes = (codesKey, vf, vu, built)
                codes = built
            }

            let batteryKey = BatteryKey(
                boardGeneration: boardGeneration,
                zone: NSTimeZone.default
            )
            let instrument: TodayBatteryInstrument?
            let broadcastBattery: TodayBroadcastBattery?
            let headReadout: PublicHeadReadout
            if let cachedBattery, cachedBattery.key == batteryKey,
               now >= cachedBattery.validFrom, now < cachedBattery.validUntil {
                instrument = cachedBattery.instrument
                broadcastBattery = cachedBattery.broadcastBattery
                headReadout = cachedBattery.headReadout
            } else {
                let nextReset = clock.nextDailyReset(after: now)
                let builtInstrument = TodayBatteryInstrument(board, in: inputs)
                let builtBroadcast = builtInstrument.map {
                    TodayBroadcastBattery(instrument: $0, dailies: board.bulbs, nextDailyReset: nextReset)
                }
                let builtReadout = TodayFormat().headReadout(board, mode: .battery, in: inputs, instrument: builtInstrument)
                let (vf, vu) = Self.batteryValidityWindow(instrument: builtInstrument, now: now)
                cachedBattery = (batteryKey, vf, vu, builtInstrument, builtBroadcast, builtReadout)
                instrument = builtInstrument
                broadcastBattery = builtBroadcast
                headReadout = builtReadout
            }

            return TodayScreenProjection(
                board: board,
                cards: cards,
                channels: channels,
                codes: codes,
                instrument: instrument,
                broadcastBattery: broadcastBattery,
                headReadout: headReadout
            )
        }

        private static func channelsValidityWindow(for inputs: PublicInputs) -> (Date, Date) {
            let now = inputs.now
            let region = inputs.region
            var validFrom = Date.distantPast
            var validUntil = Date.distantFuture
            @inline(__always) func bound(_ date: Date) {
                if date <= now {
                    if date > validFrom { validFrom = date }
                } else if date < validUntil {
                    validUntil = date
                }
            }
            if let feed = inputs.events?.content {
                let interval = feed.versionWindow.interval(on: region)
                bound(interval.start); bound(interval.end)
            }
            for banner in inputs.banners?.content ?? [] {
                let interval = banner.window.interval(on: region)
                bound(interval.start); bound(interval.end)
            }
            if let uid = inputs.uid {
                for listed in inputs.archive.endgame.shiyuCycles(of: uid) {
                    bound(listed.cycle.opens); bound(listed.cycle.closes)
                }
                for listed in inputs.archive.endgame.assaultCycles(of: uid) {
                    bound(listed.cycle.opens); bound(listed.cycle.closes)
                }
            }
            let catalogEndgame = inputs.catalog.endgame
            for window in catalogEndgame.shiyuWindows {
                bound(window.opens); bound(window.closes)
            }
            let scheduled = CatalogEndgame.scheduledShiyuWindow(at: now, on: region)
            bound(scheduled.opens); bound(scheduled.closes); bound(scheduled.closes.addingTimeInterval(1))
            for lineup in catalogEndgame.assaultLineups {
                bound(lineup.opens); bound(lineup.closes)
            }
            for lineup in PublicCatalog.bundled.endgame.assaultLineups {
                bound(lineup.opens); bound(lineup.closes)
            }
            if let brief = inputs.companion.currentAssaultBrief {
                bound(brief.startsAt); bound(brief.endsAt)
            }
            for brief in inputs.companion.recentAssaultBriefs {
                bound(brief.startsAt); bound(brief.endsAt)
            }
            return (validFrom, validUntil)
        }

        private static func codesValidityWindow(for inputs: PublicInputs) -> (Date, Date) {
            let now = inputs.now
            let region = inputs.region
            var validFrom = Date.distantPast
            var validUntil = Date.distantFuture
            for entry in inputs.catalog.codes where entry.regions.contains(region) {
                guard let expires = entry.expires else { continue }
                if expires <= now {
                    if expires > validFrom { validFrom = expires }
                } else if expires < validUntil {
                    validUntil = expires
                }
            }
            return (validFrom, validUntil)
        }

        private static func batteryValidityWindow(instrument: TodayBatteryInstrument?, now: Date) -> (Date, Date) {
            guard let instrument else { return (.distantPast, .distantFuture) }
            switch instrument.battery.state {
            case .charging(_, let fullAt):
                if instrument.reading.state == .amber {
                    return (now, now)
                }
                let amberEdge = fullAt.addingTimeInterval(-4 * 3600)
                if now < amberEdge {
                    return (.distantPast, amberEdge)
                }
                return (now, now)
            case .capped:
                if instrument.reading.backup != nil {
                    return (now, now)
                }
                return (.distantPast, .distantFuture)
            }
        }
    }
}

/// Read the choice here so a mode switch reuses the formatted battery readout without rebuilding the instrument or
/// activity history.
struct TodayHeadReadout: ViewModifier {
    let base: PublicHeadReadout
    let hasPass: Bool
    let choice: TodayDeckChoice

    func body(content: Content) -> some View {
        content.publicHeadReadout(Self.resolved(base: base, hasPass: hasPass, mode: choice.mode))
    }

    static func resolved(base: PublicHeadReadout, hasPass: Bool, mode: PublicHeadTodayStatus.Mode) -> PublicHeadReadout {
        guard hasPass, mode == .pass, case .today(let status) = base else { return base }
        return .today(PublicHeadTodayStatus(mode: .pass, reading: status.reading, fact: status.fact,
                                            history: status.history, dailiesDone: status.dailiesDone, lip: status.lip))
    }
}

struct TodayActions: View {
    let board: TodayBoard
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    @State private var refreshing = false
    @State private var completed = 0
    @State private var interrupted = 0

    var body: some View {
        Menu {
            switch board.connection {
            case .noAccount, .uidOnly:
                Button("Sign in with HoYoLAB", systemImage: "person.crop.circle") { signIn() }
            case .sessionExpired:
                Button("Sign in again", systemImage: "person.crop.circle") { signIn() }
            case .verify, .chroniclePrivate:
                Button("Read again", systemImage: "arrow.clockwise") { read(retry: true) }
                Button("Account", systemImage: "person.crop.circle") { account() }
            case .reading, .fresh, .maintenance, .offline, .unavailable:
                if board.bulbs.contains(where: { $0.daily == .checkIn && !$0.isDone }) {
                    Button("Check in", systemImage: "calendar.badge.checkmark") { Task { await station.signCheckIn() } }
                        .disabled(!station.inputs.gate.allowsBackgroundRead(at: station.inputs.now))
                }
                Button("Read now", systemImage: "arrow.clockwise") { read(retry: false) }
                Button("Account", systemImage: "person.crop.circle") { account() }
            }
        } label: {
            if station.checkInAction == .signing {
                PublicLoadingIndicator("Checking in")
            } else if refreshing {
                PublicLoadingIndicator("Refreshing Today")
            } else {
                Label("Actions", systemImage: "bolt.fill")
            }
        }
        .frame(width: PublicMetric.tap, height: PublicMetric.tap)
        .disabled(refreshing || station.checkInAction == .signing)
        .sensoryFeedback(PublicHaptics.success, trigger: completed)
        .sensoryFeedback(PublicHaptics.warning, trigger: interrupted)
    }

    private func read(retry: Bool) {
        guard !refreshing else { return }
        refreshing = true
        Task {
            defer { refreshing = false }
            let account = station.inputs.uid
            let previous = station.inputs.today?.readAt
            if retry { await station.retryReads() } else { await station.retryConnection() }
            guard !Task.isCancelled, account == station.inputs.uid else { return }
            if station.inputs.gate != .open || station.writeError != nil {
                interrupted += 1
            } else if let stamp = station.inputs.today?.readAt, stamp != previous {
                completed += 1
            }
        }
    }

    private func signIn() {
        navigation.present(.accountPage(.signIn), on: .today)
    }

    private func account() {
        navigation.present(.account, on: .today)
    }
}

#if DEBUG || TESTFLIGHT
/// What one pass of Today laid out: the launch hatch's proof that the first screen is drawn. `ready` says the station's
/// launch readiness was in when the pass ran, so the sections drew from everything the readiness promised.
struct TodayFirstScreen: Equatable {
    let ready: Bool
    let sections: [String]
    /// Remote images in the pass still loading.
    private(set) var artPending = 0

    init(board: TodayBoard, cards: TodayAccountCards, inputs: PublicInputs, ready: Bool) {
        self.init(board: board, cards: cards,
                  channels: TodayBroadcastChannel.channels(in: inputs),
                  codes: TodayCodesCard.resolve(board: board, inputs: inputs), inputs: inputs, ready: ready)
    }

    init(board: TodayBoard, cards: TodayAccountCards, channels: [TodayBroadcastChannel], codes: TodayCodesCard?,
         inputs: PublicInputs, ready: Bool) {
        self.ready = ready
        var sections: [String] = []
        if case .battery = board.readout { sections.append("head-battery") } else { sections.append("head-catalog") }
        if !board.slabs.isEmpty { sections.append("slabs:\(board.slabs.count)") }
        if board.connection == .noAccount || board.connection == .uidOnly { sections.append("link") }
        if !channels.isEmpty { sections.append("broadcast:" + channels.map(\.label).joined(separator: "+")) }
        if inputs.account.isLinked, board.battery != nil, inputs.today?.battery != nil { sections.append("battery") }
        if cards.pass != nil { sections.append("pass") }
        if cards.checkIn != nil { sections.append("check-in") }
        if !board.needsYou.isEmpty { sections.append("needs-you:\(board.needsYou.count)") }
        if board.thisWeek != nil { sections.append("this-week") }
        if !board.activeNow.rail.isEmpty { sections.append("active-now:\(board.activeNow.rail.count)") }
        if board.activeNow.doubleDrop != nil { sections.append("double-drop") }
        if let codes { sections.append("codes:\(codes.count)") }
        self.sections = sections
    }

    func loading(_ art: Int) -> Self {
        var screen = self
        screen.artPending = art
        return screen
    }
}
#endif
