import StationCore
import StationDesignKit
import SwiftUI

struct EndgameScreen: View {
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        let inputs = station.inputs
        let board = EndgameBoard(inputs)
        let format = EndgameFormat(region: inputs.region)
        let wordmark = BrushWordmark.Name.endgame
        PublicHead(detent: navigation.detentBinding(for: .endgame), lip: board.lip, readout: board.readout, title: wordmark.title) {
            BrushWordmark(wordmark)
        } medium: {
            EndgameInstrument(board: board, format: format, region: inputs.region, expanded: false, present: present)
        } expanded: {
            EndgameInstrument(board: board, format: format, region: inputs.region, expanded: true, present: present)
        } content: {
            EndgameBody(board: board, format: format, region: inputs.region, present: present)
        }
        .toolbar {
            if board.shareable != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button("Share this cycle", systemImage: "square.and.arrow.up") { present(.share(nil)) }
                }
            }
        }
        .sheet(item: navigation.sheet(of: .endgame, where: { !$0.isAccount })) { route in
            switch route {
            case .cycle(let ref): EndgameCycleSheet(ref: ref ?? board.shareable)
            case .season(let mode): EndgameSeasonSheet(mode: mode ?? .shiyu)
            case .teams(let mode): EndgameTeamsSheet(mode: mode ?? .assault)
            case .share(let ref): EndgameShareSheet(ref: ref ?? board.shareable)
            case .day, .event, .codes, .account, .accountPage, .build, .buildHistory, .compare, .bangboo, .discDomains,
                 .shareBuild, .pulls:
                EmptyView()
            }
        }
        .background {
            TimelineView(.everyMinute) { context in
                Color.clear.onChange(of: context.date) { station.tick() }
            }
        }
    }

    private func present(_ route: PublicSheetRoute) {
        navigation.present(route, on: .endgame)
    }
}
