import StationCore
import StationDesignKit
import SwiftUI

struct EventsScreen: View {
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @State private var redeemQueue = EventsRedeemQueue()

    var body: some View {
        let inputs = station.inputs
        let board = EventsBoard(inputs)
        let format = EventsFormat(region: inputs.region)
        let timeline = board.timeline.map {
            EventsTimeline($0, now: inputs.now, format: format) { banner in
                banner.featured.first.flatMap { inputs.catalog.agent(named: $0)?.portrait }
            }
        }
        let versionArt = EventsArt.version(board)
        let wordmark = BrushWordmark.Name.events
        PublicHead(detent: navigation.detentBinding(for: .events), lip: board.lip, readout: format.readout(board, now: inputs.now), title: wordmark.title) {
            BrushWordmark(wordmark)
        } medium: {
            EventsInstrument(board: board, now: inputs.now, format: format, timeline: timeline, versionArt: versionArt,
                             expanded: false)
                .publicHeadReadout(format.headStatus(board, now: inputs.now).map(PublicHeadReadout.events))
        } expanded: {
            EventsInstrument(board: board, now: inputs.now, format: format, timeline: timeline, versionArt: versionArt,
                             expanded: true, onPick: pick)
        } content: {
            EventsClaimSection(board: board, now: inputs.now, format: format, catalog: inputs.catalog) { row in
                navigation.present(.event(row.id), on: .events)
            }
            if !board.doubleDrops.isEmpty {
                EventsDoubleDropsSection(drops: board.doubleDrops, now: inputs.now, format: format)
            }
            EventsCodesSection(codes: board.codes, now: inputs.now, format: format,
                               onOpen: { navigation.present(.codes, on: .events) },
                               onLink: { navigation.present(.account, on: .events) })
            if !board.coming.banners.isEmpty || !board.coming.days.isEmpty || board.coming.unannounced != nil {
                EventsComingSection(coming: board.coming, now: inputs.now, format: format, catalog: inputs.catalog) { id in
                    navigation.present(.event(id), on: .events)
                }
            }
            Color.clear.frame(height: 40)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Redemption codes", systemImage: "gift") { navigation.present(.codes, on: .events) }
            }
        }
        .sheet(item: navigation.sheet(of: .events, where: { !$0.isAccount })) { route in
            switch route {
            case .event(let query): EventDetailSheet(query: query)
            case .codes: EventsCodesSheet()
            case .day, .account, .accountPage, .cycle, .season, .teams, .share, .build, .buildHistory, .compare, .bangboo,
                 .discDomains, .shareBuild, .pulls:
                EmptyView()
            }
        }
        .environment(redeemQueue)
        .background {
            TimelineView(.everyMinute) { context in
                Color.clear.onChange(of: context.date) { station.tick() }
            }
        }
    }

    private func pick(_ item: PlayheadItem) {
        guard case .event = item.kind else { return }
        navigation.present(.event(item.id), on: .events)
    }
}
