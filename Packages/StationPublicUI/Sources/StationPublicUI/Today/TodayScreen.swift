import StationCore
import StationDesignKit
import SwiftUI

struct TodayScreen: View {
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @State private var redeemQueue = EventsRedeemQueue()
    @State private var deckMode: PublicHeadTodayStatus.Mode = .battery
    @State private var claim = TodayClaimStage()

    var body: some View {
        let inputs = station.inputs
        let board = station.todayBoard
        let cards = TodayAccountCards(in: inputs)
        let channels = TodayBroadcastChannel.channels(in: inputs, activeNow: board.activeNow)
        let codes = TodayCodesCard.resolve(board: board, inputs: inputs)
        let instrument = TodayBatteryInstrument(board, in: inputs)
        let broadcastBattery = instrument.map {
            TodayBroadcastBattery(instrument: $0, dailies: board.bulbs,
                                  nextDailyReset: inputs.clock.nextDailyReset(after: inputs.now))
        }
        let headReadout = TodayFormat().headReadout(board, mode: .battery, in: inputs)
        #if DEBUG || TESTFLIGHT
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
                .modifier(TodayHeadReadout(base: headReadout, hasPass: cards.pass != nil, mode: $deckMode))
        } expanded: {
            if board.activity != nil {
                TodayInstrument(board: board, instrument: instrument, history: true).equatable()
            }
        } content: {
            TodayBody(board: board, accountCards: cards, channels: channels, broadcastBattery: broadcastBattery,
                      codes: codes, now: inputs.now, uid: inputs.uid, isReading: inputs.isReading, deckMode: $deckMode)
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
        .onChange(of: cards.pass == nil) { _, gone in
            if gone { deckMode = .battery }
        }
        #if DEBUG
        .modifier(TodayDebugDeckRoute(mode: $deckMode))
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) { TodayActions(board: board).stationToolbarGlass() }
                .sharedBackgroundVisibility(.hidden)
        }
        .sheet(item: navigation.sheet(of: .today, where: { !$0.isAccount })) { route in
            switch route {
            case .day(let day): TodayDaySheet(day: day)
            case .event(let query): TodayEventSheet(query: query)
            case .codes: EventsCodesSheet()
            case .account, .accountPage, .cycle, .season, .teams, .share, .build, .buildHistory, .compare, .bangboo,
                 .discDomains, .shareBuild, .pulls:
                EmptyView()
            }
        }
        .environment(redeemQueue)
        .environment(\.todayClaim, claim)
        // Leaving Today mid-ceremony puts the ticket straight into its slot, so the stage never outlives the page.
        .onDisappear {
            claim.land()
            #if DEBUG || TESTFLIGHT
            claim.rearm()
            #endif
        }
    }
}

#if DEBUG
private struct TodayDebugDeckRoute: ViewModifier {
    @Binding var mode: PublicHeadTodayStatus.Mode
    @Environment(PublicNavigation.self) private var navigation

    func body(content: Content) -> some View {
        content.onChange(of: navigation.extras(of: .today), initial: true) { _, extras in
            if extras["deck"] == "pass" { mode = .pass }
        }
    }
}
#endif

/// Read the binding here so a mode switch reuses the formatted battery readout without rebuilding the instrument or
/// activity history.
struct TodayHeadReadout: ViewModifier {
    let base: PublicHeadReadout
    let hasPass: Bool
    @Binding var mode: PublicHeadTodayStatus.Mode

    func body(content: Content) -> some View {
        content.publicHeadReadout(Self.resolved(base: base, hasPass: hasPass, mode: mode))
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
                Button("Sign in with HoYoLAB", systemImage: "person.crop.circle") { account() }
            case .sessionExpired:
                Button("Sign in again", systemImage: "person.crop.circle") { account() }
            case .verify, .chroniclePrivate:
                Button("Read again", systemImage: "arrow.clockwise") { read(retry: true) }
                Button("Account", systemImage: "person.crop.circle") { account() }
            case .reading, .fresh, .maintenance, .offline, .unavailable:
                if board.bulbs.contains(where: { $0.daily == .checkIn && !$0.isDone }) {
                    Button("Check in", systemImage: "calendar.badge.checkmark") { Task { await station.signCheckIn() } }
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
            if retry { await station.retryReads() } else { await station.refresh() }
            guard !Task.isCancelled, account == station.inputs.uid else { return }
            if station.inputs.gate != .open || station.writeError != nil {
                interrupted += 1
            } else if let stamp = station.inputs.today?.readAt, stamp != previous {
                completed += 1
            }
        }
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
                  channels: TodayBroadcastChannel.channels(in: inputs, activeNow: board.activeNow),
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
