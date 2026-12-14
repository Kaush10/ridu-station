import StationCore
import StationDesignKit
import SwiftUI

struct EventsScreen: View {
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var redeemQueue = EventsRedeemQueue()
    @State private var showAllClaimedList = false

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
                if board.allClaimed {
                    EventsAllCaughtUpSlab(
                        board: board,
                        now: inputs.now,
                        format: format,
                        companion: station.inputs.companion,
                        remoteArt: station.inputs.remoteArt,
                        onSelectNextUp: openNextUp,
                        onShowClaimed: {
                            withAnimation(PublicMotion.unlessReduced(PublicMotion.unfold, reduceMotion)) {
                                showAllClaimedList.toggle()
                            }
                        }
                    )
                    .padding(.horizontal, PublicMetric.gutter)
                    .padding(.top, 38)

                    if showAllClaimedList, !board.claimed.isEmpty {
                        claimedUnfold(board: board, now: inputs.now, format: format, catalog: inputs.catalog)
                            .transition(.opacity)
                    }

                    if let lead = board.leadEvent {
                        EventsLeadPosterCard(
                            event: lead,
                            board: board,
                            now: inputs.now,
                            format: format,
                            catalog: inputs.catalog,
                            companion: station.inputs.companion,
                            remoteArt: station.inputs.remoteArt
                        ) {
                            navigation.present(.event(lead.id), on: .events)
                        }
                        .padding(.horizontal, PublicMetric.gutter)
                    }
                } else {
                    if let lead = board.leadEvent {
                        EventsLeadPosterCard(
                            event: lead,
                            board: board,
                            now: inputs.now,
                            format: format,
                            catalog: inputs.catalog,
                            companion: station.inputs.companion,
                            remoteArt: station.inputs.remoteArt
                        ) {
                            navigation.present(.event(lead.id), on: .events)
                        }
                        .padding(.horizontal, PublicMetric.gutter)
                        .padding(.top, 20)
                    }
                    EventsClaimSection(
                        board: board,
                        now: inputs.now,
                        format: format,
                        catalog: inputs.catalog,
                        companion: station.inputs.companion,
                        remoteArt: station.inputs.remoteArt,
                        feedPending: inputs.events == nil
                    ) { row in
                        navigation.present(.event(row.id), on: .events)
                    }
                    .padding(.top, board.leadEvent == nil ? 20 : 0)
                }

                EventsCodesSection(
                    codes: board.codes,
                    now: inputs.now,
                    format: format,
                    onOpen: { navigation.present(.codes, on: .events) },
                    onLink: { navigation.present(.accountPage(.signIn), on: .events) }
                )

                if !board.runningNow.isEmpty {
                    EventsRunningNowSection(
                        events: board.runningNow,
                        activeCount: board.activeCount,
                        now: inputs.now,
                        catalog: inputs.catalog,
                        companion: station.inputs.companion,
                        fallbackCover: versionArt,
                        remoteArt: station.inputs.remoteArt
                    ) { row in
                        navigation.present(.event(row.id), on: .events)
                    }
                }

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
        .environment(redeemQueue)
        .sensoryFeedback(PublicHaptics.selection, trigger: showAllClaimedList)
    }

    private func claimedUnfold(board: EventsBoard, now: Date, format: EventsFormat, catalog: PublicCatalog) -> some View {
        PublicSlab(padding: EdgeInsets()) {
            VStack(spacing: 0) {
                ForEach(Array(board.claimed.enumerated()), id: \.element.id) { index, row in
                    if index > 0 { EventsHairline(leading: 66, color: EventsStyle.hairline) }
                    EventsClaimRow(
                        row: row,
                        now: now,
                        format: format,
                        art: EventsArt(row, catalog: catalog, companion: station.inputs.companion),
                        remoteArt: station.inputs.remoteArt,
                        claimed: true,
                        onOpen: { navigation.present(.event(row.id), on: .events) },
                        onTick: { Task { await station.setClaimed(false, eventID: row.id) } }
                    )
                    .opacity(0.85)
                }
            }
            .clipShape(.rect(cornerRadius: PublicRadius.slab, style: .continuous))
        }
        .padding(.horizontal, PublicMetric.gutter)
    }

    private func openNextUp(_ item: EventsBoard.NextUpItem) {
        switch item.kind {
        case .dailyReset(let eventID): navigation.present(.event(eventID), on: .events)
        case .event(let row): navigation.present(.event(row.id), on: .events)
        case .doubleDrop(let drop): navigation.present(.event(drop.id), on: .events)
        case .banner: break
        }
    }

    private func pick(_ item: PlayheadItem) {
        guard case .event = item.kind else { return }
        navigation.present(.event(item.id), on: .events)
    }
}
