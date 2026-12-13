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
        let board = TodayBoard(station.inputs)
        let cards = TodayAccountCards(in: station.inputs)
        #if DEBUG || TESTFLIGHT
        // Read in the same pass as the board: readiness and the inputs it vouches for change together.
        let firstScreen = TodayFirstScreen(board: board, cards: cards, inputs: station.inputs,
                                           ready: station.launchReadiness.isReady)
        #endif
        let wordmark = BrushWordmark.Name.today
        PublicHead(detent: navigation.detentBinding(for: .today), lip: board.lip, readout: TodayFormat.readout(board.readout),
                   pips: TodayFormat.pips(board.readout), title: wordmark.title, pageScrollIdentifier: "today.scroll",
                   pageContentOwnsLayout: true) {
            BrushWordmark(wordmark)
        } medium: {
            TodayInstrument(board: board, history: false, openDay: openDay, pick: pick)
                .publicHeadReadout(TodayFormat().headReadout(board, mode: cards.mode(deckMode), in: station.inputs))
        } expanded: {
            if board.activity != nil {
                TodayInstrument(board: board, history: true, openDay: openDay, pick: pick)
            }
        } content: {
            TodayBody(board: board, accountCards: cards, deckMode: $deckMode)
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
        .onChange(of: navigation.extras(of: .today), initial: true) { _, extras in
            openDeckRoute(extras)
        }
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

    private func openDeckRoute(_ extras: [String: String]) {
        #if DEBUG
        if extras["deck"] == "pass" { deckMode = .pass }
        #endif
    }

    private var openDay: String? {
        guard case .day(let day) = navigation.sheet(of: .today) else { return nil }
        return (day ?? station.inputs.clock.day(containing: station.inputs.now)).description
    }

    private func pick(_ day: ActivityDay) {
        navigation.present(.day(GameDay(day.id)), on: .today)
    }
}

struct TodayActions: View {
    let board: TodayBoard
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        Menu("Actions", systemImage: "bolt.fill") {
            switch board.connection {
            case .noAccount, .uidOnly:
                Button("Sign in with HoYoLAB", systemImage: "person.crop.circle") { account() }
            case .sessionExpired:
                Button("Sign in again", systemImage: "person.crop.circle") { account() }
            case .verify, .chroniclePrivate:
                Button("Read again", systemImage: "arrow.clockwise") { Task { await station.retryReads() } }
                Button("Account", systemImage: "person.crop.circle") { account() }
            case .reading, .fresh, .maintenance, .offline, .unavailable:
                if board.bulbs.contains(where: { $0.daily == .checkIn && !$0.isDone }) {
                    Button("Check in", systemImage: "calendar.badge.checkmark") { Task { await station.signCheckIn() } }
                }
                Button("Read now", systemImage: "arrow.clockwise") { Task { await station.refresh() } }
                Button("Account", systemImage: "person.crop.circle") { account() }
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
        self.ready = ready
        var sections: [String] = []
        if case .battery = board.readout { sections.append("head-battery") } else { sections.append("head-catalog") }
        if !board.slabs.isEmpty { sections.append("slabs:\(board.slabs.count)") }
        if board.connection == .noAccount || board.connection == .uidOnly { sections.append("link") }
        let channels = TodayBroadcastChannel.channels(in: inputs, activeNow: board.activeNow)
        if !channels.isEmpty { sections.append("broadcast:" + channels.map(\.label).joined(separator: "+")) }
        if inputs.account.isLinked, board.battery != nil, inputs.today?.battery != nil { sections.append("battery") }
        if cards.pass != nil { sections.append("pass") }
        if cards.checkIn != nil { sections.append("check-in") }
        switch board.needsYou {
        case .rows(let rows): sections.append("needs-you:\(rows.count)")
        case .calm: sections.append("calm")
        case .hidden: break
        }
        if board.thisWeek != nil { sections.append("this-week") }
        if !board.activeNow.rail.isEmpty { sections.append("active-now:\(board.activeNow.rail.count)") }
        if board.activeNow.doubleDrop != nil { sections.append("double-drop") }
        if let codes = TodayCodesCard(EventsBoard.codes(inputs)) { sections.append("codes:\(codes.count)") }
        self.sections = sections
    }

    func loading(_ art: Int) -> Self {
        var screen = self
        screen.artPending = art
        return screen
    }
}
#endif
