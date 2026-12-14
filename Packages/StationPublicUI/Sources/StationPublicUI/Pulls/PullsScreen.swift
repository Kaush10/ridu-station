import StationCore
import StationDesignKit
import SwiftUI

struct PullsScreen: View {
    private enum Mode: String, CaseIterable { case plan = "Plan", history = "History" }

    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @State private var mode = Mode.plan
    @State private var channel = SignalChannel.exclusive
    @State private var picks = 0
    @State private var unavailable: PullsBoard.Simulation?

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
            Picker("Pulls mode", selection: Binding(get: { mode }, set: { selection in
                guard selection != mode else { return }
                mode = selection
                picks += 1
            })) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(PublicHaptics.segment, trigger: picks)
            .padding(.horizontal, PublicMetric.gutter)
            .padding(.vertical, 12)

            Group {
                switch mode {
                case .plan:
                    PullsBody(board: board, oddsUnavailable: unavailable == board.simulation, present: present) { open(.history) }
                case .history:
                    PullsHistoryPage(channel: $channel) { present(.importHistory) }
                }
            }
            .padding(.horizontal, PublicMetric.gutter)
            .padding(.bottom, 32)
        }
        .task(id: board.simulation) {
            guard !board.simulation.planner.activeGoals.isEmpty, board.odds == nil else { return }
            await station.preparePullsOdds(board.simulation)
            guard !Task.isCancelled else { return }
            unavailable = station.pullsBoard().odds == nil ? board.simulation : nil
        }
        .sheet(item: navigation.sheet(of: .pulls, where: Self.presentsSheet)) { route in
            if case .pulls(let sheet) = route {
                let current = station.pullsBoard()
                PullsSheetView(sheet: sheet, board: current, oddsUnavailable: unavailable == current.simulation)
            }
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
    let oddsUnavailable: Bool

    var body: some View {
        switch sheet {
        case .history: EmptyView()
        case .importHistory: PullsImportSheet()
        case .markPulled(let target):
            PullsMarkPulledSheet(target: target, goalID: target == nil ? board.plans.active?.goals.first?.id : nil)
        case .markGoal(let id): PullsMarkPulledSheet(target: nil, goalID: id)
        case .addTarget: PullsAddTargetSheet()
        case .wallet: PullsWalletSheet()
        case .editTargets:
            PullsEditTargetsSheet(board: board, oddsUnavailable: oddsUnavailable)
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
                if board.onNow == nil { StationDrawerHeader("No live banners") }
                PullsBanners(board: board)
            }
        }
    }
}
