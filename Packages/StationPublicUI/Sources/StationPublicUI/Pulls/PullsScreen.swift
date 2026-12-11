import StationCore
import StationDesignKit
import SwiftUI

struct PullsScreen: View {
    private enum Mode: String, CaseIterable { case plan = "Plan", history = "History" }

    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @State private var mode = Mode.plan
    @State private var channel = SignalChannel.exclusive

    var body: some View {
        let board = station.pullsBoard()
        let wordmark = BrushWordmark.Name.pulls
        PublicHead(detent: navigation.detentBinding(for: .pulls), lip: board.lip, readout: board.readout, title: wordmark.title) {
            BrushWordmark(wordmark)
        } medium: {
            PullsInstrument(overview: board.overview, expanded: false, open: open)
        } expanded: {
            PullsInstrument(overview: board.overview, expanded: true, open: open)
        } content: {
            HStack(spacing: 12) {
                StationSegments(title: "Pulls mode", options: Mode.allCases.map { .init(value: $0, title: $0.rawValue) },
                                selection: $mode)
                    .frame(width: 150)
                Spacer(minLength: 0)
                if mode == .plan { PullsPlanMenu(plans: board.plans, present: present) }
            }
            // Paper puts the 32 pt switch 23 pt under the drawer and 13 pt above the scope. The row keeps the menu's 44 pt
            // tap height in both modes, which adds 6 pt each side.
            .frame(minHeight: PublicMetric.tap)
            .padding(.horizontal, PublicMetric.gutter)
            .padding(.top, mode == .plan ? 17 : 12)
            .padding(.bottom, mode == .plan ? 7 : 6)
            .background(PullsStyle.ground)

            Group {
                switch mode {
                case .plan:
                    PullsBody(board: board, present: present) { open(.history) }
                case .history:
                    PullsHistoryPage(channel: $channel, bangboo: board.bangboo) { present(.importHistory) }
                }
            }
            .padding(.horizontal, PublicMetric.gutter)
            .padding(.bottom, 32)
            .background(PullsStyle.ground)
        }
        .task(id: board.simulation) { await station.preparePullsOdds(board.simulation) }
        .sheet(item: navigation.sheet(of: .pulls, where: Self.presentsSheet)) { route in
            if case .pulls(let sheet) = route { PullsSheetView(sheet: sheet, board: station.pullsBoard()) }
        }
        .onChange(of: navigation.sheet(of: .pulls), initial: true) { _, route in
            switch route {
            case .pulls(.history(let requested)):
                channel = requested ?? .exclusive
                open(.history)
                navigation.present(nil as PublicSheetRoute?, on: .pulls)
            case .pulls(.importHistory):
                open(.history)
            default:
                break
            }
        }
        .onChange(of: navigation.extras(of: .pulls), initial: true) { _, extras in
            #if DEBUG
            if let name = extras["paste"], let link = PublicFixture.pullsLink(named: name) {
                station.importPulls(link)
            }
            #endif
        }
    }

    private static func presentsSheet(_ route: PublicSheetRoute) -> Bool {
        if case .pulls(.history) = route { return false }
        return !route.isAccount
    }

    private func present(_ sheet: PullsSheet) {
        navigation.present(.pulls(sheet), on: .pulls)
    }

    private func open(_ destination: PullsBoard.Destination) {
        navigation.setDetent(.compact, of: .pulls)
        switch destination {
        case .history: mode = .history
        case .archivedPlans: present(.archivedPlans)
        case .liveBanners: present(.liveBanners)
        }
    }
}

private struct PullsSheetView: View {
    let sheet: PullsSheet
    let board: PullsBoard

    var body: some View {
        switch sheet {
        case .history: EmptyView()
        case .importHistory: PullsImportSheet()
        case .markPulled(let target): PullsMarkPulledSheet(target: target, goalID: target == nil ? board.odds?.goals.first?.id : nil)
        case .markGoal(let id): PullsMarkPulledSheet(target: nil, goalID: id)
        case .addTarget: PullsAddTargetSheet()
        case .wallet: PullsWalletSheet()
        case .editTargets: PullsEditTargetsSheet(targets: board.targets)
        case .planEditor(let entry):
            if case .edit(let id) = entry {
                if let plan = board.plans.available.first(where: { $0.id == id }) {
                    PullsPlanEditor(entry: entry, plan: plan)
                } else {
                    StationDrawer(.heroPeek) { StationDrawerHeader("Plan unavailable") }
                }
            } else {
                PullsPlanEditor(entry: entry, plan: nil)
            }
        case .forecast: PullsFarmingSheet()
        case .archivedPlans: PullsArchiveSheet(plans: board.plans.archived)
        case .archivedPlan(let id): PullsArchiveSheet(plans: board.plans.archived.filter { $0.id == id })
        case .liveBanners:
            StationDrawer(.heroPeek) {
                if board.onNow == nil && board.next == nil { StationDrawerHeader("No live banners") }
                PullsBanners(board: board)
            }
        }
    }
}
