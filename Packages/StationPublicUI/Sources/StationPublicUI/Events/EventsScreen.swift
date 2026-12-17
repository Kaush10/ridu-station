import StationCore
import StationDesignKit
import SwiftUI

struct EventsScreen: View {
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landing = EventsClaimLanding()

    var body: some View {
        let inputs = station.inputs
        let board = station.eventsBoard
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
            VStack(alignment: .leading, spacing: 36) {
                VStack(alignment: .leading, spacing: 20) {
                    if !board.runningNow.isEmpty {
                        EventsRunningNowSection(
                            events: board.runningNow,
                            now: inputs.now,
                            catalog: inputs.catalog,
                            companion: station.inputs.companion,
                            fallbackCover: versionArt,
                            remoteArt: station.inputs.remoteArt
                        ) { row in
                            navigation.present(.event(row.id), on: .events)
                        }
                        EventsHairline()
                            .padding(.horizontal, PublicMetric.gutter)
                    }

                    EventsClaimSection(
                        board: board,
                        now: inputs.now,
                        format: format,
                        catalog: inputs.catalog,
                        companion: station.inputs.companion,
                        remoteArt: station.inputs.remoteArt,
                        feedPending: inputs.events == nil,
                        landing: landing
                    ) { row in
                        navigation.present(.event(row.id), on: .events)
                    }
                    .zIndex(-1)
                }
                .padding(.top, 20)

                EventsCodesSection(codes: board.codes) { navigation.present(.codes, on: .events) }

                if !board.doubleDrops.isEmpty {
                    EventsDoubleDropsSection(drops: board.doubleDrops, version: board.version, now: inputs.now, format: format)
                }

                if !board.activeBanners.isEmpty || !board.coming.banners.isEmpty {
                    EventsBannersSection(
                        active: board.activeBanners,
                        upcoming: board.coming.banners,
                        now: inputs.now,
                        format: format,
                        catalog: inputs.catalog,
                        remoteArt: station.inputs.remoteArt
                    )
                }

                EventsComingCardsSection(
                    coming: board.coming,
                    version: board.version,
                    versionArt: versionArt,
                    format: format,
                    catalog: inputs.catalog,
                    companion: station.inputs.companion,
                    remoteArt: station.inputs.remoteArt
                ) { id in
                    navigation.present(.event(id), on: .events)
                }
            }
            .animation(landing.isFinishing ? PublicMotion.unlessReduced(PublicMotion.reveal, reduceMotion) : nil,
                       value: board.allClaimed)
            .onChange(of: board.allClaimed) { _, caughtUp in
                if caughtUp { landing.isFinishing = false } else { landing = EventsClaimLanding() }
            }
            Color.clear.frame(height: 40)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Redemption codes", systemImage: "gift") { navigation.present(.codes, on: .events) }
                    .stationToolbarGlass()
            }
            .sharedBackgroundVisibility(.hidden)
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
    }

    private func pick(_ item: PlayheadItem) {
        guard case .event = item.kind else { return }
        navigation.present(.event(item.id), on: .events)
    }
}
