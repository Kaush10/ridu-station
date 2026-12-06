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
            channels.append(event(featured, id: .featured, label: EventsFormat.capsuleName(featured.name),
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

struct TodayBroadcastBattery {
    let instrument: TodayBatteryInstrument
    let dailies: [TodayBoard.Bulb]
    let nextDailyReset: Date

    var inGameBulbs: [(label: String, isDone: Bool)] {
        let map = Dictionary(dailies.map { ($0.daily, $0.isDone) }, uniquingKeysWith: { _, last in last })
        return [
            ("ENGAGE", map[.engagement] == true),
            ("SCRATCH", map[.scratchCard] == true),
            ("VIDEO", map[.videoStore] == true),
        ]
    }
}

struct TodayBroadcastDeck: View {
    let channels: [TodayBroadcastChannel]
    var battery: TodayBroadcastBattery?
    var onOpenDrawer: (() -> Void)?
    @State private var selected: TodayBroadcastChannel.ID?
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.openURL) private var openURL
    @Environment(\.publicLinkScheme) private var linkScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let channel = channels.first(where: { $0.id == selected }) ?? channels.first
        if channel != nil || battery != nil {
            VStack(spacing: 12) {
                if let channel {
                    Button {
                        switch channel.destination {
                        case .event(let id): navigation.present(.event(id), on: .today)
                        case .events: openURL(PublicLink.url(to: .events, scheme: linkScheme))
                        }
                    } label: {
                        viewport(channel)
                            .padding(6)
                            .publicSurface(Self.tvBezel)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(channel.kicker), \(channel.title)")
                    .accessibilityValue("\(TodayFormat.span(channel.ends.timeIntervalSince(station.inputs.now))) left")
                    .accessibilityHint(channel.destination == .events ? "Opens Events" : "Opens the event")
                }

                if let battery {
                    batteryBay(battery)
                }

                if let channel, !channels.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(channels) { item in
                            tile(item, isSelected: item.id == channel.id)
                        }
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
            .overlay(alignment: .top) {
                LinearGradient(colors: [PublicColor.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 54)
            }
            .overlay(alignment: .bottom) {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: PublicColor.black.opacity(0.65), location: 0.55),
                    .init(color: PublicColor.black.opacity(0.92), location: 1),
                ], startPoint: .top, endPoint: .bottom)
                .frame(height: 124)
            }
            .crtGlass(radius: 10, depth: .hero)
            .overlay {
                VStack {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(PublicColor.up)
                            .frame(width: 7, height: 7)
                            .shadow(color: PublicColor.up.opacity(0.7), radius: 3)
                        Text("ON AIR")
                        Spacer()
                        Text(channel.id.rawValue)
                    }
                    .fixedPublicFont(.lcd(12, .medium))
                    .tracking(0.96)
                    .foregroundStyle(PublicColor.onAirPhosphor)
                    .shadow(color: PublicColor.onAirGlow, radius: 3)
                    .padding(.top, 12)
                    .padding(.horizontal, 14)

                    Spacer(minLength: 0)

                    HStack(alignment: .bottom, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(channel.kicker.uppercased())
                                .publicText(PublicTextStyle(11, .bold, tracking: 0.14, color: PublicColor.white.opacity(0.8),
                                                            maxScale: 1.2))
                                .shadow(color: PublicColor.black.opacity(0.8), radius: 2, y: 1)
                            Text(channel.title.uppercased())
                                .publicText(PublicTextStyle(27, .black, tracking: 0.01, italic: true,
                                                            color: PublicColor.white, maxScale: 1.2))
                                .lineSpacing(-2)
                                .lineLimit(3)
                                .minimumScaleFactor(0.7)
                                .shadow(color: PublicColor.titleGlitchMagenta, radius: 0, x: 1.5, y: 0)
                                .shadow(color: PublicColor.titleGlitchCyan, radius: 0, x: -1.5, y: 0)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        countdown(ends: channel.ends)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
                }
            }
            .frame(height: 222)
            .clipShape(.rect(cornerRadius: 10))
            .contentShape(.rect(cornerRadius: 10))
    }

    private func batteryBay(_ battery: TodayBroadcastBattery) -> some View {
        let reading = battery.instrument.reading
        let ink = reading.state.ink
        let glow = ink.opacity(0.5)
        return Button {
            onOpenDrawer?()
        } label: {
            VStack(spacing: 10) {
                HStack(alignment: .bottom, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            BatteryChamberGlyph(reading.state, size: 16, ink: ink)
                            Text("BATTERY")
                                .fixedPublicFont(.lcd(10, .medium))
                                .tracking(1.4)
                                .foregroundStyle(ink.opacity(0.6))
                        }
                        HStack(alignment: .bottom, spacing: 8) {
                            DotMatrixFigure(text: battery.instrument.quantity, ink: ink, glow: glow)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(reading.runsReady) \(reading.runsReady == 1 ? "RUN" : "RUNS") READY")
                                    .fixedPublicFont(.lcd(11.5, .bold))
                                    .tracking(0.5)
                                    .foregroundStyle(ink)
                                    .shadow(color: glow, radius: 4)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                if !reading.state.isCapped {
                                    Text("/\(BatteryChamberReading.capacity)")
                                        .fixedPublicFont(.lcd(12.5, .medium))
                                        .tracking(0.5)
                                        .foregroundStyle(ink.opacity(0.7))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                } else if let backup = reading.backup {
                                    Text("BACKUP +\(TodayFormat.number(backup.gainedSinceCap)) EST")
                                        .fixedPublicFont(.lcd(10.5, .medium))
                                        .tracking(0.4)
                                        .foregroundStyle(ink.opacity(0.7))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                } else {
                                    Text("AT CAP")
                                        .fixedPublicFont(.lcd(10.5, .medium))
                                        .tracking(0.5)
                                        .foregroundStyle(ink.opacity(0.7))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                            }
                            .padding(.bottom, 2)
                        }
                    }
                    Spacer(minLength: 4)
                    batteryBayTrailing(battery, ink: ink, glow: glow)
                        .padding(.bottom, 3)
                }

                VStack(spacing: 5) {
                    BatteryChamberRunBar(reading)
                    HStack(spacing: 6) {
                        ForEach(BatteryChamberReading.ceilings, id: \.self) { ceiling in
                            Text(ceiling, format: .number)
                                .fixedPublicFont(.lcd(9, .medium))
                                .tracking(0.5)
                                .foregroundStyle(ink.opacity(0.7))
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                }

                Rectangle()
                    .fill(ink.opacity(0.1))
                    .frame(height: 1)

                HStack(spacing: 8) {
                    HStack(spacing: 12) {
                        ForEach(battery.inGameBulbs, id: \.label) { bulb in
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(bulb.isDone ? PublicColor.lampGreen : PublicColor.lampOff)
                                    .frame(width: 6, height: 6)
                                    .shadow(color: bulb.isDone ? PublicColor.up.opacity(0.7) : .clear, radius: 3)
                                Text(bulb.label)
                                    .fixedPublicFont(.lcd(10, .medium))
                                    .tracking(0.8)
                                    .foregroundStyle(ink.opacity(bulb.isDone ? 0.8 : 0.35))
                                    .lineLimit(1)
                            }
                        }
                    }
                    Spacer(minLength: 4)
                    TimelineView(.everyMinute) { _ in
                        let span = TodayFormat.span(battery.nextDailyReset.timeIntervalSince(station.now())).uppercased()
                        Text("RESET \(span)")
                            .fixedPublicFont(.lcd(10, .medium))
                            .tracking(0.8)
                            .foregroundStyle(ink.opacity(0.8))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }
            }
            .padding(EdgeInsets(top: 12, leading: 14, bottom: 11, trailing: 14))
            .publicSurface(Self.batteryBaySurface)
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(battery.instrument.quantity) of \(BatteryChamberReading.capacity), \(reading.runsReady) runs ready")
        .accessibilityHint("Opens battery drawer")
    }

    @ViewBuilder
    private func batteryBayTrailing(_ battery: TodayBroadcastBattery, ink: Color, glow: Color) -> some View {
        let reading = battery.instrument.reading
        VStack(alignment: .trailing, spacing: 4) {
            switch battery.instrument.battery.state {
            case .charging(let next, let full):
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(TodayFormat.nextCharge(next: next, full: full, now: station.now()).uppercased())
                        .fixedPublicFont(.lcd(10.5, .medium))
                        .tracking(0.7)
                        .foregroundStyle(ink)
                        .shadow(color: glow, radius: 4)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .contentTransition(.numericText(countsDown: true))
                }
                Text("FULL \(TodayFormat().time(full))")
                    .fixedPublicFont(.lcd(10.5, .medium))
                    .tracking(0.7)
                    .foregroundStyle(ink.opacity(0.7))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            case .capped:
                Text(TodayFormat.cappedDuration(battery.instrument).uppercased())
                    .fixedPublicFont(.lcd(10.5, .medium))
                    .tracking(0.7)
                    .foregroundStyle(ink)
                    .shadow(color: glow, radius: 4)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                let rate: String = if reading.backup?.gainedSinceCap == BatteryChamberReading.Backup.capacity {
                    "MAX"
                } else {
                    reading.state == .crimson ? "3× SLOWER" : "1/18M"
                }
                Text(rate)
                    .fixedPublicFont(.lcd(10.5, .medium))
                    .tracking(0.7)
                    .foregroundStyle(ink.opacity(0.7))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private func artwork(for channel: TodayBroadcastChannel) -> some View {
        HStack(spacing: 1) {
            ForEach(channel.artwork, id: \.self) { url in
                PublicRemoteImage(url, focus: channel.id == .banners ? .top : .center)
                    .frame(maxWidth: .infinity)
            }
        }
        .background(PublicColor.black.opacity(channel.artwork.count > 1 ? 0.7 : 0))
    }

    private func countdown(ends: Date) -> some View {
        TimelineView(.everyMinute) { _ in
            let left = TodayFormat.closesIn(ends.timeIntervalSince(station.now()))
            let unit = countdownUnit(value: left.value, rawUnit: left.unit)
            VStack(alignment: .trailing, spacing: 1) {
                Text(left.value)
                    .publicText(PublicTextStyle(30, .semibold, expanded: true, tracking: -0.02, tabular: true,
                                                color: PublicColor.white, maxScale: 1.15))
                    .shadow(color: PublicColor.black.opacity(0.8), radius: 3, y: 1)
                Text(unit)
                    .publicText(PublicTextStyle(12, .semibold, color: PublicColor.white.opacity(0.7), maxScale: 1.15))
                    .shadow(color: PublicColor.black.opacity(0.8), radius: 2, y: 1)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func countdownUnit(value: String, rawUnit: String) -> String {
        switch rawUnit.trimmingCharacters(in: .whitespaces) {
        case "d": value == "1" ? "day left" : "days left"
        case "h": value == "1" ? "hour left" : "hours left"
        default: "min left"
        }
    }

    private func tile(_ channel: TodayBroadcastChannel, isSelected: Bool) -> some View {
        Button {
            withAnimation(PublicMotion.unlessReduced(PublicMotion.channelSwitch, reduceMotion)) {
                selected = channel.id
            }
        } label: {
            VStack(spacing: 7) {
                PublicColor.artGround
                    .overlay { artwork(for: channel) }
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .clipShape(.rect(cornerRadius: 10))
                    .crtGlass(radius: 10, depth: .strip)
                    .overlay {
                        if isSelected {
                            PublicSurface(shape: .rounded(10), paints: [],
                                          shadows: [.inset(0, 1, 0, 0, 0xFFFFFF33), .inset(0, 0, 0, 1, 0xFFFFFF26),
                                                    .outer(0, 0, 0, 1, 0x000000FF), .outer(0, 6, 12, -4, 0x000000E6),
                                                    .outer(0, 0, 14, 0, 0xFFFFFF1F)])
                        } else {
                            PublicSurface(shape: .rounded(10), paints: [],
                                          shadows: [.outer(0, 0, 0, 1, 0x000000FF)])
                        }
                    }
                    .opacity(isSelected ? 1 : 0.62)

                HStack(spacing: 5) {
                    if isSelected {
                        Circle()
                            .fill(PublicColor.text)
                            .frame(width: 5, height: 5)
                            .shadow(color: PublicColor.white.opacity(0.7), radius: 3)
                    }
                    Text(channel.label)
                        .publicText(PublicTextStyle(12, isSelected ? .semibold : .medium,
                                                    color: isSelected ? PublicColor.text : PublicColor.muted, maxScale: 1.2))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(channel.id.rawValue), \(channel.label)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private static let tvBezel = PublicSurface(
        shape: .rounded(16),
        paints: [.vertical([(0x1C1D20FF, 0), (0x111214FF, 0.6), (0x0D0E10FF, 1)])],
        shadows: [.inset(0, 0, 0, 1, 0x000000CC), .outer(0, 1, 0, 0, 0xFFFFFF12)]
    )

    private static let batteryBaySurface = PublicSurface(
        shape: .rounded(16),
        paints: [.solid(PublicColor.lcdGlass)],
        shadows: [.inset(0, 2, 3, 0, 0x000000E6), .inset(0, 0, 0, 1, 0xFFFFFF0D), .outer(0, 1, 0, 0, 0xFFFFFF12)]
    )
}

private struct DotMatrixFigure: View {
    let text: String
    let ink: Color
    let glow: Color

    private static let cell: CGFloat = 4.7
    private static let dot: CGFloat = 3.6
    private static let glyphGap: CGFloat = 4.0
    private static let rows = 7
    private static let cols = 5

    var body: some View {
        let glyphs = text.compactMap(Self.bitmap(for:))
        if glyphs.count == text.count, !glyphs.isEmpty {
            let glyphWidth = CGFloat(Self.cols - 1) * Self.cell + Self.dot
            let totalWidth = CGFloat(glyphs.count) * glyphWidth + CGFloat(max(0, glyphs.count - 1)) * Self.glyphGap
            let totalHeight = CGFloat(Self.rows - 1) * Self.cell + Self.dot
            Canvas { context, _ in
                context.addFilter(.shadow(color: glow, radius: 5))
                for (index, rows) in glyphs.enumerated() {
                    let originX = CGFloat(index) * (glyphWidth + Self.glyphGap)
                    for (rowIndex, mask) in rows.enumerated() {
                        for colIndex in 0..<Self.cols {
                            let bit = UInt8(1 << (Self.cols - 1 - colIndex))
                            guard (mask & bit) != 0 else { continue }
                            let rect = CGRect(x: originX + CGFloat(colIndex) * Self.cell,
                                              y: CGFloat(rowIndex) * Self.cell,
                                              width: Self.dot, height: Self.dot)
                            context.fill(PublicShape.rounded(1.1).path(in: rect), with: .color(ink))
                        }
                    }
                }
            }
            .frame(width: totalWidth, height: totalHeight)
            .accessibilityLabel(text)
        } else {
            Text(text)
                .fixedPublicFont(.lcd(38, .black))
                .foregroundStyle(ink)
                .shadow(color: glow, radius: 6)
        }
    }

    private static func bitmap(for character: Character) -> [UInt8]? {
        switch character {
        case "0": [0b01110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110]
        case "1": [0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110]
        case "2": [0b01110, 0b10001, 0b00001, 0b00110, 0b01000, 0b10000, 0b11111]
        case "3": [0b01110, 0b10001, 0b00001, 0b00110, 0b00001, 0b10001, 0b01110]
        case "4": [0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010]
        case "5": [0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110]
        case "6": [0b01110, 0b10000, 0b11110, 0b10001, 0b10001, 0b10001, 0b01110]
        case "7": [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000]
        case "8": [0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110]
        case "9": [0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00001, 0b01110]
        case "≈": [0b00000, 0b01001, 0b10110, 0b00000, 0b01001, 0b10110, 0b00000]
        case "–", "-": [0b00000, 0b00000, 0b00000, 0b11111, 0b00000, 0b00000, 0b00000]
        default: nil
        }
    }
}
