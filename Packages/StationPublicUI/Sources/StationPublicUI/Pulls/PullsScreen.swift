import StationCore
import StationDesignKit
import SwiftUI

struct PullsScreen: View {
    private enum Mode: String, CaseIterable { case plan = "Plan", history = "History" }

    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @State private var mode = Mode.plan
    @State private var channel = SignalChannel.exclusive
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var panel: PullsPanel?
    @State private var completion: SavedPullPlan?
    @State private var preview: PullsBoard.Simulation?
    @State private var retry = 0
    @State private var unavailable: PullsBoard.Simulation?

    var body: some View {
        let board = station.pullsBoard()
        PublicHead(detent: navigation.detentBinding(for: .pulls),
                   lip: board.lip == .amber && mode == .plan ? .amber : .green,
                   readout: board.readout, title: "Pulls", pageContentOwnsLayout: true, interactiveTitle: true) {
            if navigation.detentBinding(for: .pulls).wrappedValue == .compact {
                modeSwitch
            } else {
                Button { navigation.setDetent(.compact, of: .pulls) } label: {
                    BrushWordmark(.pulls)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close Pulls drawer")
            }
        } medium: {
            PullsInstrument(overview: board.overview, expanded: false, open: open)
        } expanded: {
            PullsInstrument(overview: board.overview, expanded: true, open: open)
        } content: {
            Group {
                switch mode {
                case .plan:
                    PullsBody(board: board, oddsUnavailable: unavailable == board.simulation, preview: preview,
                              present: present, show: { panel = $0 }, retry: { retry += 1 })
                case .history:
                    PullsHistoryPage(channel: $channel, importHistory: { present(.importHistory) })
                        .padding(.horizontal, PublicMetric.gutter)
                        .padding(.bottom, 32)
                }
            }
            .animation(PublicMotion.reducedToFade(PublicMotion.channelSwitch, reduceMotion), value: mode)
        } pinned: {
            EmptyView()
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                actions.stationToolbarGlass()
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .sheet(item: $panel, onDismiss: showCompletion) { panel in
            switch panel {
            case .library, .actions:
                PullsLibrarySheet(board: board, actions: panel == .actions)
            case .pity(let channel):
                PullsPitySheet(PullsPityDraft(station.inputs, channel: channel))
            case .odds:
                PullsOddsSheet(board: board)
            case .transfer:
                PullsPityTransferSheet()
            case .completion(let plan):
                PullsCompletionSheet(plan: plan)
            }
        }
        .onChange(of: board.plans.active) { previous, current in
            guard let previous, previous.id != current?.id, previous.goals.count == 1,
                  let archived = board.plans.archived.first(where: { $0.id == previous.id }),
                  archived.goals.isEmpty, archived.archiveReceipt?.landedPity ?? 0 > 0 else { return }
            completion = archived
            if navigation.sheet(of: .pulls) == nil && panel == nil { showCompletion() }
        }
        .task(id: Calculation(input: board.simulation, retry: retry)) {
            unavailable = nil
            guard !board.simulation.planner.activeGoals.isEmpty, board.odds == nil else { return }
            await station.preparePullsOdds(board.simulation)
            guard !Task.isCancelled else { return }
            unavailable = station.pullsBoard().odds == nil ? board.simulation : nil
        }
        .sheet(item: navigation.sheet(of: .pulls, where: Self.presentsSheet), onDismiss: showCompletion) { route in
            if case .pulls(let sheet) = route {
                let current = station.pullsBoard()
                PullsSheetView(sheet: sheet, board: current, oddsUnavailable: unavailable == current.simulation,
                               preview: { preview = $0 })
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

    private struct Calculation: Equatable {
        let input: PullsBoard.Simulation
        let retry: Int
    }

    private func showCompletion() {
        guard let completion else { return }
        self.completion = nil
        panel = .completion(completion)
    }

    private var modeSwitch: some View {
        HStack(spacing: 2) {
            ForEach(Mode.allCases, id: \.self) { item in
                let selected = item == mode
                Button {
                    navigation.setDetent(.compact, of: .pulls)
                    mode = item
                } label: {
                    Text(item.rawValue)
                        .publicText(PublicTextStyle(14, selected ? .semibold : .medium, maxScale: 1.25),
                                    color: selected ? PublicColor.lcdInk : PublicColor.detail)
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .background(selected ? PublicColor.lcdInk.opacity(0.13) : .clear,
                                    in: .rect(cornerRadius: PublicRadius.iconWell))
                        .publicHitOutset(vertical: 9)
                }
                .buttonStyle(EventsPressStyle(feel: nil))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("pulls." + item.rawValue.lowercased())
            }
        }
        .padding(3)
        .publicSurface(.well(radius: PublicRadius.lcd))
        .sensoryFeedback(PublicHaptics.segment, trigger: mode)
        .animation(PublicMotion.reducedToFade(PublicMotion.tabSnap, reduceMotion), value: mode)
    }

    @ViewBuilder private var actions: some View {
        if mode == .plan {
            Button {
                panel = station.pullsBoard().plans.active == nil ? .library : .actions
            } label: { more }
                .accessibilityLabel("Manage plans")
        } else {
            Menu {
                Button("Import history", systemImage: "square.and.arrow.down") { present(.importHistory) }
                Button("Copy pity to Plan", systemImage: "arrow.right.circle") { panel = .transfer }
            } label: { more }
                .accessibilityLabel("History actions")
        }
    }

    private var more: some View {
        Image(systemName: "ellipsis")
            .fixedPublicFont(.symbol(19, .semibold))
            .frame(width: PublicMetric.tap, height: PublicMetric.tap)
            .contentShape(.circle)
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
    let preview: (PullsBoard.Simulation?) -> Void

    var body: some View {
        switch sheet {
        case .history: EmptyView()
        case .importHistory: PullsImportSheet()
        case .markPulled(let target):
            PullsMarkPulledSheet(target: target, goalID: target == nil ? board.plans.active?.goals.first?.id : nil)
        case .markGoal(let id): PullsMarkPulledSheet(target: nil, goalID: id)
        case .addTarget: PullsAddTargetSheet()
        case .wallet: PullsWalletSheet(preview: preview)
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
        case .forecast: PullsFarmingSheet(preview: preview)
        case .archivedPlans: PullsArchiveSheet(plans: board.plans.archived)
        case .archivedPlan(let id): PullsArchiveSheet(plans: board.plans.archived, receiptID: id)
        case .liveBanners:
            StationDrawer(.heroPeek) {
                if board.onNow == nil { StationDrawerHeader("No live banners") }
                PullsBanners(board: board)
            }
        }
    }
}

enum PullsPanel: Hashable, Identifiable {
    case library, actions, odds, transfer
    case pity(SignalChannel)
    case completion(SavedPullPlan)
    var id: Self { self }
}
