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
                .publicHeadReadout(board.headStatus.map(PublicHeadReadout.endgame))
        } expanded: {
            EndgameInstrument(board: board, format: format, region: inputs.region, expanded: true, present: present)
        } content: {
            EndgameBody(board: board, format: format, region: inputs.region,
                        hasSelectableBuffs: !(inputs.companion.currentAssaultBrief?.selectableBuffs.isEmpty ?? true),
                        present: present, presentCodex: presentCodex)
        }
        .toolbar {
            if board.shareable != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button("Share this cycle", systemImage: "square.and.arrow.up") { present(.share(nil)) }
                }
            }
        }
        .sheet(item: presentedSheet) { sheet in
            switch sheet {
            case .publicRoute(let route):
                switch route {
                case .cycle(let ref): EndgameCycleSheet(ref: ref ?? board.shareable)
                case .season(let mode): EndgameSeasonSheet(mode: mode ?? .shiyu)
                case .teams(let mode): EndgameTeamsSheet(mode: mode ?? .assault)
                case .share(let ref): EndgameShareSheet(ref: ref ?? board.shareable)
                case .day, .event, .codes, .account, .accountPage, .build, .buildHistory, .compare, .bangboo, .discDomains,
                     .shareBuild, .pulls:
                    EmptyView()
                }
            case .companion(let route):
                CodexPresentedSheet(route: route, root: .endgame)
            }
        }
        .task {
            if station.inputs.companion.currentAssaultBrief == nil {
                await station.loadAssaultBriefs()
            }
        }
        .background {
            TimelineView(.everyMinute) { context in
                Color.clear.onChange(of: context.date) { station.tick() }
            }
        }
    }

    private var presentedSheet: Binding<EndgamePresentedSheet?> {
        Binding(
            get: {
                if let codex = navigation.codexSheet(of: .endgame) {
                    return .companion(codex)
                }
                if let route = navigation.sheet(of: .endgame), !route.isAccount {
                    return .publicRoute(route)
                }
                return nil
            },
            set: { next in
                switch next {
                case .publicRoute(let route):
                    navigation.present(route, on: .endgame)
                case .companion(let route):
                    navigation.present(route, on: .endgame)
                case nil:
                    if navigation.codexSheet(of: .endgame) != nil {
                        navigation.present(nil as CodexSheetRoute?, on: .endgame)
                    } else if let route = navigation.sheet(of: .endgame), !route.isAccount {
                        navigation.present(nil as PublicSheetRoute?, on: .endgame)
                    }
                }
            }
        )
    }

    private func present(_ route: PublicSheetRoute) {
        navigation.present(route, on: .endgame)
    }

    private func presentCodex(_ route: CodexSheetRoute) {
        navigation.present(route, on: .endgame)
    }
}

private enum EndgamePresentedSheet: Hashable, Identifiable {
    case publicRoute(PublicSheetRoute)
    case companion(CodexSheetRoute)

    var id: String {
        switch self {
        case .publicRoute(let route): "public:\(route.id)"
        case .companion(let route): "companion:\(route.id)"
        }
    }
}
