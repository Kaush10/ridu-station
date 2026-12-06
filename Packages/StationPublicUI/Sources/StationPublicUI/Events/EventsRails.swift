import StationCore
import StationDesignKit
import SwiftUI

struct EventsRunningNowSection: View {
    let events: [PublicEventRow]
    let activeCount: Int
    let now: Date
    let catalog: PublicCatalog
    let companion: PublicCompanionState
    let fallbackCover: URL?
    let remoteArt: Bool
    var onOpen: (PublicEventRow) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            EventsSectionHeader(title: "Running now", count: "\(activeCount) active")
                .padding(.horizontal, PublicMetric.gutter)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(events) { event in
                        Button { onOpen(event) } label: {
                            card(event)
                        }
                        .buttonStyle(EventsPressStyle(feel: PublicHaptics.metalKey))
                        .accessibilityElement(children: .combine)
                        .accessibilityHint("Opens the event")
                    }
                }
                .padding(.horizontal, PublicMetric.gutter)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    private func card(_ event: PublicEventRow) -> some View {
        let left = EventsFormat.remaining(event.ends.timeIntervalSince(now))
        let art = EventsArt(event, catalog: catalog, companion: companion, fallbackCover: fallbackCover)
        return VStack(spacing: 0) {
            EventsScreenArt(art: art, radius: 16, depth: .card, focus: UnitPoint(x: 0.45, y: 0.25), remoteArt: remoteArt)
                .frame(width: 256, height: 150)
                .padding([.top, .horizontal], 6)
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.name)
                        .publicText(PublicType.rowTitle)
                        .lineLimit(1)
                    Text(subtitle(for: event))
                        .publicText(PublicType.detail)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                PublicFigure(left.value, unit: left.unit, style: EventsStyle.railFigure,
                             unitStyle: EventsStyle.rowUnit, color: event.isUrgent ? PublicColor.amber : nil)
                    .frame(minWidth: 40, alignment: .trailing)
            }
            .padding(EdgeInsets(top: 10, leading: 14, bottom: 13, trailing: 14))
        }
        .frame(width: 268)
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
        .publicSurface(EventsStyle.railPosterCard)
    }

    private func subtitle(for event: PublicEventRow) -> String {
        if !event.isClaimable {
            return event.leadReward ?? "Top-up milestones"
        }
        return event.leadReward ?? EventsFormat.shortName(event.name)
    }
}

struct EventsBannersSection: View {
    let active: [EventsBoard.Banner]
    let upcoming: [EventsBoard.Banner]
    let now: Date
    let format: EventsFormat
    let catalog: PublicCatalog
    let remoteArt: Bool

    private var allBanners: [(banner: EventsBoard.Banner, isActive: Bool)] {
        active.map { ($0, true) } + upcoming.map { ($0, false) }
    }

    var body: some View {
        let countLabel = upcoming.first.map { "Phase II \(format.day($0.window.start))" }
        VStack(alignment: .leading, spacing: 12) {
            EventsSectionHeader(title: "Banners", count: countLabel)
                .padding(.horizontal, PublicMetric.gutter)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(allBanners, id: \.banner.id) { item in
                        bannerCard(item.banner, isActive: item.isActive)
                    }
                }
                .padding(.horizontal, PublicMetric.gutter)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    private func bannerCard(_ banner: EventsBoard.Banner, isActive: Bool) -> some View {
        let portraits = remoteArt ? banner.featured.compactMap { catalog.agent(named: $0)?.portrait } : []
        let target = isActive ? banner.window.end : banner.window.start
        let span = EventsFormat.remaining(target.timeIntervalSince(now))
        let featuredText = banner.featured.isEmpty ? nil : banner.featured.joined(separator: " & ")
        let detail = if isActive {
            featuredText.map { "\($0) · now" } ?? "Running now"
        } else {
            featuredText.map { "\($0) · from \(format.weekdayDay(banner.window.start))" }
                ?? "From \(format.weekdayDay(banner.window.start))"
        }
        return VStack(spacing: 0) {
            bannerScreen(portraits: portraits)
                .frame(width: 232, height: 124)
                .overlay(alignment: .bottom) { RarityLine(.s) }
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
                .padding([.top, .horizontal], 6)
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(banner.name)
                        .publicText(PublicType.rowTitle)
                        .lineLimit(1)
                    Text(detail)
                        .publicText(PublicType.detail)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    if !isActive {
                        Text("in ").publicText(EventsStyle.rowUnit)
                    }
                    PublicFigure(span.value, unit: span.unit, style: EventsStyle.railFigure,
                                 unitStyle: EventsStyle.rowUnit)
                }
                .frame(minWidth: 40, alignment: .trailing)
            }
            .padding(EdgeInsets(top: 10, leading: 14, bottom: 12, trailing: 14))
        }
        .frame(width: 244)
        .clipShape(.rect(cornerRadius: 20, style: .continuous))
        .publicSurface(EventsStyle.railBannerCard)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func bannerScreen(portraits: [URL]) -> some View {
        if portraits.count >= 2 {
            HStack(spacing: 2) {
                PublicRemoteImage(portraits[0], focus: .top)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                PublicRemoteImage(portraits[1], focus: .top)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(PublicColor.artGround)
            .crtGlass(radius: 14, depth: .card)
        } else {
            CRTArt(portraits.first, focus: UnitPoint(x: 0.5, y: 0.2), radius: 14, depth: .card)
        }
    }
}

struct EventsComingCardsSection: View {
    let coming: EventsBoard.Coming
    let version: EventsBoard.Version?
    let versionArt: URL?
    let format: EventsFormat
    let catalog: PublicCatalog
    let companion: PublicCompanionState
    let remoteArt: Bool
    var onOpen: (String) -> Void

    private var upcomingEvents: [PublicEventRow] {
        coming.days.flatMap(\.events).filter { row in
            if case .doubleDrop = row.kind { false } else { true }
        }
    }

    var body: some View {
        let datedPair = Array(upcomingEvents.prefix(2))
        let laterEvents = Array(upcomingEvents.dropFirst(2))
        if !datedPair.isEmpty || !laterEvents.isEmpty || coming.unannounced != nil {
            VStack(alignment: .leading, spacing: 12) {
                EventsSectionHeader(title: "Coming")
                if !datedPair.isEmpty {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(datedPair) { event in
                            Button { onOpen(event.id) } label: {
                                datedCard(event)
                            }
                            .buttonStyle(EventsPressStyle(feel: PublicHaptics.metalKey))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                if !laterEvents.isEmpty || coming.unannounced != nil {
                    programmeCard(events: laterEvents, unannounced: coming.unannounced)
                }
            }
            .padding(.horizontal, PublicMetric.gutter)
        }
    }

    private func datedCard(_ event: PublicEventRow) -> some View {
        let art = EventsArt(event, catalog: catalog, companion: companion, fallbackCover: versionArt)
        let highlight = EventsFormat.polychromeTotal(event.rewards).map(EventsFormat.polychromes)
        return VStack(alignment: .leading, spacing: 0) {
            EventsScreenArt(art: art, radius: 14, depth: .tile, remoteArt: remoteArt)
                .frame(maxWidth: .infinity)
                .frame(height: 100)
                .padding([.top, .horizontal], 6)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(format.weekday(event.starts).uppercased()) \(format.dayCaps(event.starts))")
                    .publicText(EventsStyle.comingDate)
                    .lineLimit(1)
                Text(event.name)
                    .publicText(PublicType.rowTitle)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let highlight {
                    Text(highlight)
                        .publicText(PublicType.detail)
                        .lineLimit(1)
                        .padding(.top, 1)
                }
            }
            .padding(EdgeInsets(top: 9, leading: 12, bottom: 12, trailing: 12))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, minHeight: 176, maxHeight: .infinity, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: 20, style: .continuous))
        .publicSurface(EventsStyle.railBannerCard)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the upcoming event")
    }

    private func programmeCard(events: [PublicEventRow], unannounced: EventsBoard.Unannounced?) -> some View {
        let kicker = if let version {
            "LATER IN \(version.number) · UPCOMING"
        } else {
            "LATER THIS VERSION"
        }
        return ZStack(alignment: .bottomLeading) {
            CRTArt(remoteArt ? versionArt : nil, focus: UnitPoint(x: 0.85, y: 0.45), radius: 22, depth: .card)
                .frame(maxWidth: .infinity)
                .frame(height: 212)
            LinearGradient(stops: [
                .init(color: PublicColor.ground.opacity(0.9), location: 0),
                .init(color: PublicColor.ground.opacity(0.7), location: 0.55),
                .init(color: PublicColor.ground.opacity(0), location: 1),
            ], startPoint: .leading, endPoint: .trailing)
                .frame(width: 260)
                .frame(maxHeight: .infinity)
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 10) {
                Text(kicker)
                    .publicText(EventsStyle.programmeKicker)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(events.prefix(4))) { event in
                        Button { onOpen(event.id) } label: {
                            Text(event.name)
                                .publicText(PublicType.rowTitle)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                    if let unannounced, events.count < 4 {
                        Text("Version \(unannounced.version) banners · \(format.day(unannounced.at))")
                            .publicText(PublicType.rowTitle, color: PublicColor.figureDim)
                            .lineLimit(1)
                    }
                }
            }
            .padding(18)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 212)
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
        .publicSurface(EventsStyle.railPosterCard)
    }
}
