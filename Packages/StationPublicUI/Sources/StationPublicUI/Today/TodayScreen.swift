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
        .onChange(of: cards.pass == nil) { _, gone in
            if gone { deckMode = .battery }
        }
        .onChange(of: navigation.extras(of: .today), initial: true) { _, extras in
            openDeckRoute(extras)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { TodayActions(board: board) }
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
