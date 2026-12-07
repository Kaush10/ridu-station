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

/// The Today deck: one 370 pt slab that holds the CRT, channel rail and battery bay in battery mode, and the ticket
/// screen and pass well in pass mode. The boxes morph in place; the tab under the slab switches modes on a tap or tug.
struct TodayBroadcastDeck: View {
    typealias Mode = PublicHeadTodayStatus.Mode

    let channels: [TodayBroadcastChannel]
    let battery: TodayBroadcastBattery?
    let pass: TodayPass?
    @Binding var mode: Mode
    let wellPage: TodayPassWell.Page
    let onOpenDrawer: () -> Void
    @State private var selected: TodayBroadcastChannel.ID?
    @State private var boxes: Mode
    @State private var content: Mode
    @State private var stubOffset: CGFloat
    @State private var batteryTabOffset: CGFloat
    @State private var ticketY: CGFloat
    @State private var ticketScale: CGFloat = 1
    @State private var ticketClips: Bool
    @State private var armed = false
    @State private var switching = false
    @State private var armCount = 0
    @State private var openCount = 0
    @State private var tuckCount = 0
    @State private var art: CGImage?
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.openURL) private var openURL
    @Environment(\.publicLinkScheme) private var linkScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(channels: [TodayBroadcastChannel], battery: TodayBroadcastBattery?, pass: TodayPass?, mode: Binding<Mode>,
         wellPage: TodayPassWell.Page = .stats, onOpenDrawer: @escaping () -> Void) {
        self.channels = channels
        self.battery = battery
        self.pass = pass
        _mode = mode
        self.wellPage = wellPage
        self.onOpenDrawer = onOpenDrawer
        let shown: Mode = pass == nil ? .battery : mode.wrappedValue
        _boxes = State(initialValue: shown)
        _content = State(initialValue: shown)
        _stubOffset = State(initialValue: TodayDeckLayout.stubOffset(at: shown))
        _batteryTabOffset = State(initialValue: TodayDeckLayout.batteryTabOffset(at: shown))
        _ticketY = State(initialValue: TodayDeckLayout.ticketY(at: shown))
        _ticketClips = State(initialValue: shown == .battery)
    }

    var body: some View {
        let channel = channels.first(where: { $0.id == selected }) ?? channels.first
        if channel != nil || battery != nil || pass != nil {
            let boxes = TodayDeckLayout.Boxes(boxes, channel: channel != nil, battery: battery != nil)
            ZStack(alignment: .top) {
                if let pass {
                    tabs(pass)
                        .offset(y: boxes.slab - TodayDeckTab.tuck)
                }
                slab(channel, boxes: boxes)
            }
            .frame(maxWidth: .infinity)
            .frame(height: boxes.slab + (pass == nil ? 0 : TodayDeckTab.band), alignment: .top)
            .sensoryFeedback(PublicHaptics.selection, trigger: armCount)
            .sensoryFeedback(PublicHaptics.passOpen, trigger: openCount)
            .sensoryFeedback(PublicHaptics.passTuck, trigger: tuckCount)
            .task(id: pass?.ticket.stem) {
                art = nil
                guard let ticket = pass?.ticket else { return }
                art = await station.interKnotTicketArt(ticket)
            }
            .onChange(of: shown) { _, shown in
                guard !switching, self.boxes != shown || content != shown else { return }
                rest(at: shown)
            }
        }
    }

    static let slabBacking = PublicSlabBacking(cornerRadius: 28)

    /// Battery whenever no pass is active, whatever the binding holds.
    private var shown: Mode { pass == nil ? .battery : mode }

    // MARK: Slab

    private func slab(_ channel: TodayBroadcastChannel?, boxes: TodayDeckLayout.Boxes) -> some View {
        VStack(spacing: 0) {
            bezel(channel, screen: boxes.screen)
            ZStack(alignment: .top) {
                if content == .battery, let channel {
                    rail(selected: channel)
                        .padding(.top, 12)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: boxes.slot, alignment: .top)
            lower
                .frame(height: boxes.lower, alignment: .top)
                .clipShape(.rect(cornerRadius: 16))
                .publicSurface(Self.batteryBaySurface)
                .opacity(boxes.lower > 0 ? 1 : 0)
        }
        .padding(12)
        .background { Self.slabBacking }
    }

    private func bezel(_ channel: TodayBroadcastChannel?, screen: CGFloat) -> some View {
        ZStack(alignment: .top) {
            if content == .battery, let channel {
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
                .transition(.opacity)
            }
            if content == .pass {
                Color.clear
                    .publicSurface(Self.passScreen)
                    .transition(.opacity)
            }
            if let pass {
                ticket(pass)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: screen)
        .padding(screen > 0 ? 6 : 0)
        .publicSurface(Self.tvBezel)
        .opacity(screen > 0 ? 1 : 0)
    }

    /// The ticket rides above the screen. Parked below the screen in battery mode and clipped to its window while it
    /// moves; at rest in pass mode its art overhangs the bezel freely.
    private func ticket(_ pass: TodayPass) -> some View {
        Color.clear
            .overlay(alignment: .topLeading) {
                TodayPassTicket(pass: pass, art: art)
                    .scaleEffect(ticketScale)
                    .offset(y: ticketY)
            }
            .clipShape(TodayTicketWindow(clips: ticketClips))
            .opacity(reduceMotion && content != .pass ? 0 : 1)
            .allowsHitTesting(false)
    }

    @ViewBuilder private var lower: some View {
        ZStack(alignment: .top) {
            if content == .battery, let battery {
                Button(action: onOpenDrawer) {
                    TodayBatteryBay(battery: battery)
                        .contentShape(.rect(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens battery drawer")
                .frame(height: TodayDeckLayout.bayHeight, alignment: .top)
                .transition(.opacity)
            }
            if content == .pass, let pass {
                TodayPassWell(pass: pass, page: wellPage)
                    .frame(height: TodayDeckLayout.wellHeight, alignment: .top)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Tabs

    private func tabs(_ pass: TodayPass) -> some View {
        ZStack(alignment: .top) {
            tab(for: .battery) {
                TodayPassStubTab(pass: pass, art: art)
            }
            .offset(y: stubOffset)
            .accessibilityLabel("Inter-Knot Pass")
            .accessibilityValue("\(pass.daysLeft)\(pass.daysLeftUnit.lowercased()), ends \(TodayFormat.monthDay(of: pass.endsOn))")
            .accessibilityHint("Shows the pass")
            .accessibilityIdentifier("today.interKnotPass")

            tab(for: .pass) {
                TodayBatteryTab(battery: battery)
            }
            .offset(y: batteryTabOffset)
            .accessibilityLabel("Battery")
            .accessibilityValue(battery.map { "\($0.instrument.quantity) of \(BatteryChamberReading.capacity)" } ?? "")
            .accessibilityHint("Shows the battery")
            .accessibilityIdentifier("today.batteryTab")
        }
    }

    /// A tab takes taps and tugs only while it hangs under the deck in `home` mode.
    private func tab(for home: Mode, @ViewBuilder _ face: () -> some View) -> some View {
        let live = shown == home
        return face()
            .contentShape(TodayDeckTabBand())
            .onTapGesture { toggle(tug: 0) }
            .gesture(tug)
            .allowsHitTesting(live)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggle(tug: 0) }
            .accessibilityHidden(!live)
    }

    #if os(iOS)
    private var tug: some UIGestureRecognizerRepresentable {
        TodayTabTug(changed: tugChanged, ended: tugEnded, cancelled: tugCancelled)
    }
    #else
    private var tug: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .local)
            .onChanged { tugChanged($0.translation.height) }
            .onEnded { tugEnded($0.translation.height) }
    }
    #endif

    private func tugChanged(_ pull: CGFloat) {
        guard pass != nil, !switching else { return }
        if !reduceMotion {
            let offset = TodayPassTug.offset(forPull: pull)
            withAnimation(PublicMotion.takeOver) {
                if shown == .battery { stubOffset = offset } else { batteryTabOffset = offset }
            }
            if shown == .battery {
                still { ticketY = TodayPassTug.ticketRise(fromTug: offset) }
            }
        }
        let reached = TodayPassTug.isArmed(pull: pull)
        if reached != armed {
            armed = reached
            if reached { armCount += 1 }
        }
    }

    private func tugEnded(_ pull: CGFloat) {
        guard pass != nil, !switching else { return }
        if TodayPassTug.isArmed(pull: pull) {
            toggle(tug: reduceMotion ? 0 : TodayPassTug.offset(forPull: pull))
        } else {
            tugCancelled()
        }
    }

    private func tugCancelled() {
        armed = false
        guard !switching else { return }
        withAnimation(PublicMotion.tabSnap) {
            if shown == .battery { stubOffset = 0 } else { batteryTabOffset = 0 }
        }
        if shown == .battery {
            still { ticketY = TodayPassTug.ticketRise(fromTug: 0) }
        }
    }

    // MARK: Mode switch

    private func toggle(tug: CGFloat) {
        guard pass != nil, !switching else { return }
        switching = true
        armed = false
        if shown == .battery { open(from: tug) } else { tuck(from: tug) }
    }

    /// Battery to pass: the ticket shoots up out of the stub into the screen, the boxes follow, the battery tab latches.
    private func open(from tug: CGFloat) {
        mode = .pass
        openCount += 1
        if reduceMotion { return crossfade(to: .pass) }
        withAnimation(PublicMotion.passShoot) {
            ticketY = 0
            stubOffset = tug - TodayPassTug.ticketRise(fromTug: tug)
        }
        withAnimation(PublicMotion.passSnap.delay(TodayDeckLayout.boxDelay(toward: .pass))) { boxes = .pass }
        withAnimation(PublicMotion.headFade) { content = .pass }
        withAnimation(PublicMotion.passLatch.delay(TodayDeckLayout.latchDelay)) {
            batteryTabOffset = 0
        } completion: {
            still {
                stubOffset = TodayDeckLayout.stubOffset(at: .pass)
                ticketClips = false
            }
            switching = false
        }
    }

    /// Pass to battery: the battery tab tucks, the ticket lifts and drops out of the screen, the stub latches back.
    private func tuck(from tug: CGFloat) {
        mode = .battery
        tuckCount += 1
        if reduceMotion { return crossfade(to: .battery) }
        ticketClips = true
        withAnimation(PublicMotion.tabSnap) { batteryTabOffset = TodayDeckLayout.batteryTabOffset(at: .battery) }
        withAnimation(PublicMotion.ticketLift) {
            ticketY = -CGFloat(TodayPassTug.spec.exitLiftPt)
        } completion: {
            withAnimation(PublicMotion.ticketDrop) {
                ticketY = CGFloat(TodayPassTug.spec.exitDropPt)
                ticketScale = CGFloat(TodayPassTug.spec.exitScaleFloor)
            }
        }
        withAnimation(PublicMotion.passSnap.delay(TodayDeckLayout.boxDelay(toward: .battery))) { boxes = .battery }
        withAnimation(PublicMotion.headFade) { content = .battery }
        withAnimation(PublicMotion.passLatch.delay(TodayDeckLayout.latchDelay)) {
            stubOffset = 0
        } completion: {
            still {
                ticketY = TodayDeckLayout.ticketY(at: .battery)
                ticketScale = 1
            }
            switching = false
        }
    }

    /// Reduce Motion: boxes and tabs snap, the faces cross-fade, the haptics stay.
    private func crossfade(to target: Mode) {
        still { place(at: target) }
        withAnimation(PublicMotion.passReduced) {
            content = target
        } completion: {
            switching = false
        }
    }

    private func rest(at target: Mode) {
        still {
            place(at: target)
            content = target
        }
        armed = false
    }

    private func place(at target: Mode) {
        boxes = target
        stubOffset = TodayDeckLayout.stubOffset(at: target)
        batteryTabOffset = TodayDeckLayout.batteryTabOffset(at: target)
        ticketY = TodayDeckLayout.ticketY(at: target)
        ticketScale = 1
        ticketClips = target == .battery
    }

    private func still(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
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
                            .publicCastShadow(PublicColor.up.opacity(0.7), radius: 3, shape: .capsule)
                            .publicCastShadow(PublicColor.onAirGlow, radius: 3, shape: .capsule)
                        Text("ON AIR")
                            .publicGlow(PublicColor.onAirGlow, radius: 3)
                        Spacer()
                        Text(channel.id.rawValue)
                            .publicGlow(PublicColor.onAirGlow, radius: 3)
                    }
                    .fixedPublicFont(.lcd(12, .medium))
                    .tracking(0.96)
                    .foregroundStyle(PublicColor.onAirPhosphor)
                    .padding(.top, 12)
                    .padding(.horizontal, 14)

                    Spacer(minLength: 0)

                    HStack(alignment: .bottom, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(channel.kicker.uppercased())
                                .publicText(PublicTextStyle(11, .bold, tracking: 0.14, color: PublicColor.white.opacity(0.8),
                                                            maxScale: 1.2))
                                .publicGlow(PublicColor.black.opacity(0.8), radius: 2, y: 1)
                            StationDisplayHeading(channel.title, size: 27, lineLimit: 3)
                                .lineSpacing(-2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        countdown(ends: channel.ends)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
                }
            }
            .frame(maxHeight: .infinity)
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
                    .publicGlow(PublicColor.black.opacity(0.8), radius: 3, y: 1)
                Text(unit)
                    .publicText(PublicTextStyle(12, .semibold, color: PublicColor.white.opacity(0.7), maxScale: 1.15))
                    .publicGlow(PublicColor.black.opacity(0.8), radius: 2, y: 1)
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

    private func rail(selected channel: TodayBroadcastChannel) -> some View {
        HStack(spacing: 8) {
            ForEach(channels) { item in
                tile(item, isSelected: item.id == channel.id)
            }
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
                    .publicSurface(isSelected ? Self.selectedChannelFrame : Self.channelFrame)
                    .opacity(isSelected ? 1 : 0.62)

                Text(channel.label)
                    .publicText(PublicTextStyle(12, isSelected ? .semibold : .medium,
                                                color: isSelected ? PublicColor.text : PublicColor.muted, maxScale: 1.2))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(channel.id.rawValue), \(channel.label)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private static let channelFrame = PublicSurface(shape: .rounded(10), paints: [],
                                                    shadows: [.outer(0, 0, 0, 1, 0x000000FF)])
    private static let selectedChannelFrame = PublicSurface(
        shape: .rounded(10), paints: [],
        shadows: [.outer(0, 0, 0, 1, 0x000000FF), .outer(0, 6, 12, -4, 0x000000E6),
                  .outer(0, 0, 14, 0, 0xFFFFFF1F)]
    )
    static let tvBezel = PublicSurface(
        shape: .rounded(16),
        paints: [.vertical([(0x1C1D20FF, 0), (0x111214FF, 0.6), (0x0D0E10FF, 1)])],
        shadows: [.inset(0, 0, 0, 1, 0x000000CC), .outer(0, 1, 0, 0, 0xFFFFFF12)]
    )

    /// The pass screen behind the ticket, #050608.
    private static let passScreen = PublicSurface(shape: .rounded(12), paints: [.vertical([(0x050608FF, 0), (0x050608FF, 1)])])

    static let batteryBaySurface = PublicSurface(
        shape: .rounded(16),
        paints: [.solid(PublicColor.lcdGlass)],
        shadows: [.inset(0, 2, 3, 0, 0x000000E6), .inset(0, 0, 0, 1, 0xFFFFFF0D), .outer(0, 1, 0, 0, 0xFFFFFF12)]
    )
}

/// The ticket's window while it moves: the screen, 80 pt taller above and 20 pt wider each side, ending at the screen's
/// foot. At rest nothing clips, so the art overhangs the bezel.
nonisolated private struct TodayTicketWindow: Shape {
    let clips: Bool

    func path(in rect: CGRect) -> Path {
        guard clips else { return Path(rect.insetBy(dx: -1_000, dy: -1_000)) }
        return Path(CGRect(x: rect.minX - 20, y: rect.minY - 80, width: rect.width + 40, height: rect.height + 80))
    }
}

/// The deck's box heights. Both modes stand 496: battery 12 + 234 + 93 + 145 + 12, pass 12 + 213 + 12 + 247 + 12.
nonisolated enum TodayDeckLayout {
    typealias Mode = PublicHeadTodayStatus.Mode

    struct Boxes: Equatable {
        let screen: CGFloat
        let slot: CGFloat
        let lower: CGFloat

        /// Battery mode drops the screen and rail without a channel, and the bay without a battery reading.
        init(_ mode: Mode, channel: Bool, battery: Bool) {
            switch mode {
            case .pass:
                screen = CGFloat(TodayPassTug.spec.aperturePassHeight)
                slot = TodayDeckLayout.gap
                lower = TodayDeckLayout.wellHeight
            case .battery:
                screen = channel ? CGFloat(TodayPassTug.spec.apertureBatteryHeight) : 0
                slot = (channel ? TodayDeckLayout.gap + TodayDeckLayout.railHeight : 0)
                    + (channel && battery ? TodayDeckLayout.gap : 0)
                lower = battery ? TodayDeckLayout.bayHeight : 0
            }
        }

        var slab: CGFloat { 2 * TodayDeckLayout.gap + (screen > 0 ? screen + 12 : 0) + slot + lower }
    }

    static let gap: CGFloat = 12
    static let railHeight: CGFloat = 69
    static let bayHeight = CGFloat(TodayPassTug.spec.lowerBoxBatteryHeight)
    static let wellHeight = CGFloat(TodayPassTug.spec.lowerBoxPassHeight)
    /// The incoming tab waits for the boxes before it latches.
    static let latchDelay = 0.30

    static func boxDelay(toward mode: Mode) -> Double {
        Double(mode == .pass ? TodayPassTug.spec.boxDelayTowardPassMs : TodayPassTug.spec.boxDelayTowardBatteryMs) / 1000
    }

    static func stubOffset(at mode: Mode) -> CGFloat { mode == .battery ? 0 : -TodayDeckTab.band }
    static func batteryTabOffset(at mode: Mode) -> CGFloat { mode == .pass ? 0 : -TodayDeckTab.band }
    /// Parked below the screen in battery mode, home in pass mode.
    static func ticketY(at mode: Mode) -> CGFloat { mode == .pass ? 0 : TodayPassTug.ticketRise(fromTug: 0) }
}
