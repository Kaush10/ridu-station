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
    @State private var completionID: UUID?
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
            Picker("Pulls mode", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(PublicHaptics.segment, trigger: mode)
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
            .animation(PublicMotion.reducedToFade(PublicMotion.channelSwitch, reduceMotion), value: mode)
        }
        .onChange(of: board.plans.active) { previous, current in
            guard let previous, previous.id != current?.id, previous.goals.count == 1,
                  let archived = board.plans.archived.first(where: { $0.id == previous.id }),
                  archived.goals.isEmpty, archived.archiveReceipt?.landedPity ?? 0 > 0 else { return }
            completionID = archived.id
        }
        .overlay(alignment: .bottom) {
            if let completionID, let plan = board.plans.archived.first(where: { $0.id == completionID }),
               let receipt = plan.archiveReceipt {
                Button {
                    self.completionID = nil
                    present(.archivedPlan(plan.id))
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.seal.fill")
                            .fixedPublicFont(.symbol(32, .bold))
                            .foregroundStyle(PublicColor.liveGreen)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(plan.name) complete").publicText(PullsStyle.rowTitle).lineLimit(2)
                            Text("\(receipt.pullsSpent) pulls · Landed at \(receipt.landedPity) pity")
                                .publicText(PullsStyle.detail)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(PublicColor.detail)
                    }
                    .padding(16)
                    .publicSurface(.slab(contact: true))
                }
                .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                .padding(PublicMetric.gutter)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .move(edge: .bottom).combined(with: .scale(scale: 0.94)), removal: .opacity))
                .task(id: completionID) {
                    do { try await TodayMotion.sleep(4) } catch { return }
                    self.completionID = nil
                }
            }
        }
        .animation(PublicMotion.reducedToFade(TodayMotion.pace(PublicMotion.claimRise), reduceMotion),
                   value: completionID)
        .sensoryFeedback(PublicHaptics.claimLand, trigger: completionID) { _, id in id != nil }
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
