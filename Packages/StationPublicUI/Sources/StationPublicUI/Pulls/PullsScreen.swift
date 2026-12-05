import StationCore
import StationDesignKit
import SwiftUI

struct PullsScreen: View {
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @State private var sliderHorizon: GameDay?

    var body: some View {
        let board = PullsBoard(inputs)
        let wordmark = BrushWordmark.Name.pulls
        PublicHead(detent: navigation.detentBinding(for: .pulls), lip: board.lip, readout: board.readout, title: wordmark.title) {
            BrushWordmark(wordmark)
        } medium: {
            PullsInstrument(board: board, expanded: false, link: link)
        } expanded: {
            PullsInstrument(board: board, expanded: true, link: link)
        } content: {
            PullsBody(board: board, horizon: $sliderHorizon, present: present)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Import history", systemImage: "square.and.arrow.down") { present(.importHistory) }
            }
        }
        .sheet(item: navigation.sheet(of: .pulls, where: { !$0.isAccount })) { route in
            if case .pulls(let sheet) = route { PullsSheetView(sheet: sheet, board: board) }
        }
        .background {
            TimelineView(.everyMinute) { context in
                Color.clear.onChange(of: context.date) { station.tick() }
            }
        }
        .task { open(navigation.extras(of: .pulls)) }
        .onChange(of: navigation.extras(of: .pulls)) { _, extras in open(extras) }
    }

    private var inputs: PublicInputs {
        var inputs = station.inputs
        if let sliderHorizon, let uid = inputs.uid {
            inputs.archive.plans.update(for: uid) { $0.horizon = sliderHorizon }
        }
        return inputs
    }

    private func present(_ sheet: PullsSheet) {
        navigation.present(.pulls(sheet), on: .pulls)
    }

    private func link() {
        navigation.present(.account, on: .pulls)
    }

    private func open(_ extras: [String: String]) {
        #if DEBUG
        if let name = extras["paste"], let link = PublicFixture.pullsLink(named: name) {
            station.importPulls(link)
        }
        #endif
    }
}

private struct PullsSheetView: View {
    let sheet: PullsSheet
    let board: PullsBoard

    var body: some View {
        switch sheet {
        case .history(let channel): PullsHistorySheet(channel: channel ?? .exclusive)
        case .importHistory: PullsImportSheet()
        case .markPulled(let target): PullsMarkPulledSheet(target: target ?? board.targets.first?.target)
        case .addTarget: PullsAddTargetSheet()
        case .wallet: PullsWalletSheet()
        case .editTargets: PullsEditTargetsSheet(targets: board.targets)
        }
    }
}
