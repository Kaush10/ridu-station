import StationCore
import StationDesignKit
import SwiftUI

struct TodayBroadcastChannel: Identifiable {
    enum ID: String {
        case version = "CH 01"
        case featured = "CH 02"
        case banners = "CH 03"
    }

    enum Destination: Equatable {
        case event(String)
        case events
    }

    let id: ID
    let label: String
    let kicker: String
    let title: String
    let ends: Date
    let artwork: [URL]
    let destination: Destination

    static func channels(in inputs: PublicInputs, activeNow: TodayBoard.ActiveNow) -> [Self] {
        var channels: [Self] = []
        var primaryID: String?
        if let feed = inputs.events?.content, feed.versionWindow.status(at: inputs.now, on: inputs.region) == .active {
            channels.append(Self(id: .version, label: "Version", kicker: "Version \(feed.version)", title: feed.versionName,
                                 ends: feed.versionWindow.interval(on: inputs.region).end,
                                 artwork: inputs.remoteArt ? [feed.versionCover].compactMap(\.self) : [], destination: .events))
        } else if let primary = activeNow.rail.first {
            channels.append(event(primary, id: .version, label: "Version", kicker: "Active event", remoteArt: inputs.remoteArt))
            primaryID = primary.id
        }
        if let featured = activeNow.rail.first(where: { $0.id != primaryID }) {
            channels.append(event(featured, id: .featured, label: featured.name,
                                  kicker: "Featured event", remoteArt: inputs.remoteArt))
        }
        if let banners = bannerChannel(in: inputs) {
            channels.append(banners)
        }
        return channels
    }

    private static func event(_ event: PublicEventRow, id: ID, label: String, kicker: String, remoteArt: Bool) -> Self {
        Self(id: id, label: label, kicker: kicker, title: event.name, ends: event.ends,
             artwork: remoteArt ? [event.cover].compactMap(\.self) : [], destination: .event(event.id))
    }

    private static func bannerChannel(in inputs: PublicInputs) -> Self? {
        let active = (inputs.banners?.content ?? []).filter { $0.window.status(at: inputs.now, on: inputs.region) == .active }
        let exclusive = active.filter { $0.channel == .exclusive }
        let banners = exclusive.isEmpty ? active : exclusive
        guard let ends = banners.map({ $0.window.interval(on: inputs.region).end }).min() else { return nil }
        let names = banners.flatMap(\.featuredS)
        let titles = names.map { inputs.catalog.agent(named: $0)?.name ?? $0 }
        let title = (titles.isEmpty ? banners.map(\.name) : titles).joined(separator: " · ")
        let portraits = inputs.remoteArt ? names.compactMap { name in
            inputs.catalog.agent(named: name)?.portrait
                ?? inputs.catalog.wEngines.first { $0.name == name }?.icon
        } : []
        let artwork = portraits.reduce(into: [URL]()) { urls, portrait in
            if urls.count < 2, !urls.contains(portrait) { urls.append(portrait) }
        }
        return Self(id: .banners, label: "Banners", kicker: "Limited banners", title: title,
                    ends: ends, artwork: artwork, destination: .events)
    }
}

struct TodayBroadcastDeck: View {
    let channels: [TodayBroadcastChannel]
    @State private var selected: TodayBroadcastChannel.ID?
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.openURL) private var openURL
    @Environment(\.publicLinkScheme) private var linkScheme

    var body: some View {
        if let channel = channels.first(where: { $0.id == selected }) ?? channels.first {
            VStack(spacing: 12) {
                Button {
                    switch channel.destination {
                    case .event(let id): navigation.present(.event(id), on: .today)
                    case .events: openURL(PublicLink.url(to: .events, scheme: linkScheme))
                    }
                } label: {
                    viewport(channel)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(channel.kicker), \(channel.title)")
                .accessibilityValue("\(TodayFormat.span(channel.ends.timeIntervalSince(station.inputs.now))) left")
                .accessibilityHint(channel.destination == .events ? "Opens Events" : "Opens the event")

                HStack(spacing: 6) {
                    ForEach(channels) { item in
                        tile(item, isSelected: item.id == channel.id)
                    }
                }
            }
            .padding(12)
            .publicSurface(.slab(shape: .continuous(28)))
        }
    }

    private func viewport(_ channel: TodayBroadcastChannel) -> some View {
        PublicColor.artGround
            .overlay { artwork(for: channel) }
            .overlay {
                LinearGradient(stops: [
                    .init(color: PublicColor.black.opacity(0.78), location: 0),
                    .init(color: .clear, location: 0.28),
                    .init(color: .clear, location: 0.42),
                    .init(color: PublicColor.black.opacity(0.95), location: 1),
                ], startPoint: .top, endPoint: .bottom)
            }
            .crtGlass(radius: 10, depth: .hero)
            .overlay {
                VStack {
                    HStack(spacing: 6) {
                        Circle().fill(PublicColor.up)
                            .frame(width: 6, height: 6)
                            .shadow(color: PublicColor.up.opacity(0.6), radius: 4)
                        Text("ON AIR")
                        Spacer()
                        Text(channel.id.rawValue)
                    }
                    .fixedPublicFont(.lcd(10, .semibold))
                    .tracking(1.1)
                    .foregroundStyle(PublicColor.text)
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(channel.kicker.uppercased())
                            .publicText(PublicTextStyle(11, .bold, tracking: 0.08, color: PublicColor.figureDim, maxScale: 1.2))
                        HStack(alignment: .bottom, spacing: 10) {
                            Text(channel.title.uppercased())
                                .publicText(PublicTextStyle(25, .heavy, expanded: true, tracking: -0.025, maxScale: 1.25))
                                .lineLimit(3)
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            countdown(ends: channel.ends)
                        }
                    }
                }
                .padding(14)
            }
            .frame(height: 222)
            .clipShape(.rect(cornerRadius: 10))
            .contentShape(.rect(cornerRadius: 10))
    }

    private func artwork(for channel: TodayBroadcastChannel) -> some View {
        HStack(spacing: 1) {
            ForEach(channel.artwork, id: \.self) { url in
                PublicRemoteImage(url, focus: channel.id == .banners ? .top : .center)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func countdown(ends: Date) -> some View {
        TimelineView(.everyMinute) { _ in
            let left = TodayFormat.closesIn(ends.timeIntervalSince(station.now()))
            VStack(alignment: .trailing, spacing: 1) {
                Text(left.value).publicText(PublicTextStyle(25, .bold, expanded: true, tabular: true, maxScale: 1.15))
                Text("\(left.unit.trimmingCharacters(in: .whitespaces)) left")
                    .publicText(PublicTextStyle(11, .medium, color: PublicColor.figureDim, maxScale: 1.15))
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func tile(_ channel: TodayBroadcastChannel, isSelected: Bool) -> some View {
        Button {
            selected = channel.id
        } label: {
            HStack(spacing: 5) {
                if isSelected {
                    Circle().fill(PublicColor.white).frame(width: 5, height: 5)
                }
                Text(channel.label)
                    .publicText(PublicTextStyle(12, .semibold, color: isSelected ? PublicColor.text : PublicColor.muted, maxScale: 1.25))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background {
                artwork(for: channel)
                    .opacity(0.24)
                    .clipShape(.rect(cornerRadius: 10))
            }
            .publicSurface(isSelected ? .metalKey(shape: .rounded(10)) : .well(radius: 10))
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .opacity(isSelected ? 1 : 0.62)
        .accessibilityLabel("\(channel.id.rawValue), \(channel.label)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
