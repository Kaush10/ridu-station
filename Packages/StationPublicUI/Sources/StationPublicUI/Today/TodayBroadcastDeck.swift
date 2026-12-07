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
    @State private var deck: TodayDeckSwitch
    @State private var armed = false
    @State private var armCount = 0
    @State private var openCount = 0
    @State private var tuckCount = 0
    @State private var art: CGImage?
    /// railRise: false while the rail's tiles wait 8 pt low; crtPower counts CRT power-ons.
    @State private var railRisen = false
    @State private var crtPower = 0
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
        _deck = State(initialValue: TodayDeckSwitch(at: pass == nil ? .battery : mode.wrappedValue))
    }

    var body: some View {
        let channel = channels.first(where: { $0.id == selected }) ?? channels.first
        if channel != nil || battery != nil || pass != nil {
            let boxes = TodayDeckLayout.Boxes(deck.boxes, channel: channel != nil, battery: battery != nil)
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
                let loaded = await station.interKnotTicketArt(ticket)
                // A new ticket or account cancels this task; its late answer must not replace the newer art.
                guard !Task.isCancelled else { return }
                art = loaded
            }
            .onChange(of: shown) { _, shown in
                guard !deck.inFlight(at: .now), deck.boxes != shown || deck.content != shown else { return }
                rest(at: shown)
            }
            .task(id: deck.flight?.id) {
                // A switch whose completion never arrives settles at its deadline, so no tab stays tucked away.
                guard let id = deck.flight?.id else { return }
                try? await Task.sleep(for: .seconds(TodayDeckSwitch.maxFlight))
                guard !Task.isCancelled, deck.flight?.id == id else { return }
                rest(at: shown)
            }
            .onDisappear {
                if deck.switching { rest(at: shown) }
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
                if deck.content == .battery, let channel {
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
            if deck.content == .battery, let channel {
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
            if deck.content == .pass {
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
                    .scaleEffect(deck.ticketScale)
                    .offset(y: deck.ticketY)
            }
            .clipShape(TodayTicketWindow(clips: deck.ticketClips))
            .opacity(reduceMotion && deck.content != .pass ? 0 : 1)
            .allowsHitTesting(false)
    }

    @ViewBuilder private var lower: some View {
        ZStack(alignment: .top) {
            if deck.content == .battery, let battery {
                Button(action: onOpenDrawer) {
                    TodayBatteryBay(battery: battery)
                        .contentShape(.rect(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens battery drawer")
                .frame(height: TodayDeckLayout.bayHeight, alignment: .top)
                .transition(.opacity)
            }
            if deck.content == .pass, let pass {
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
            .offset(y: deck.stubOffset)
            .accessibilityLabel("Inter-Knot Pass")
            .accessibilityValue("\(pass.daysLeftSpoken), ends \(TodayFormat.monthDay(of: pass.endsOn))")
            .accessibilityHint("Shows the pass")
            .accessibilityIdentifier("today.interKnotPass")

            tab(for: .pass) {
                TodayBatteryTab(battery: battery)
            }
            .offset(y: deck.batteryTabOffset)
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
        guard pass != nil, !deck.inFlight(at: .now) else { return }
        if !reduceMotion {
            let offset = TodayPassTug.offset(forPull: pull)
            withAnimation(PublicMotion.takeOver) { deck.pullTab(offset, showing: shown) }
            still { deck.holdTicket(underTug: offset, showing: shown) }
        }
        let reached = TodayPassTug.isArmed(pull: pull)
        if reached != armed {
            armed = reached
            if reached { armCount += 1 }
        }
    }

    private func tugEnded(_ pull: CGFloat) {
        guard pass != nil, !deck.inFlight(at: .now) else { return }
        if TodayPassTug.isArmed(pull: pull) {
            toggle(tug: reduceMotion ? 0 : TodayPassTug.offset(forPull: pull))
        } else {
            tugCancelled()
        }
    }

    private func tugCancelled() {
        armed = false
        guard !deck.inFlight(at: .now) else { return }
        withAnimation(PublicMotion.tabSnap) { deck.pullTab(0, showing: shown) }
        still { deck.holdTicket(underTug: 0, showing: shown) }
    }

    // MARK: Mode switch

    private func toggle(tug: CGFloat) {
        guard pass != nil, let flight = deck.begin(at: .now) else { return }
        armed = false
        if shown == .battery { open(from: tug, flight: flight) } else { tuck(flight: flight) }
    }

    /// Battery to pass: the ticket shoots up out of the stub into the screen, the boxes follow, the battery tab latches.
    private func open(from tug: CGFloat, flight: Int) {
        mode = .pass
        openCount += 1
        if reduceMotion { return crossfade(to: .pass, flight: flight) }
        withAnimation(PublicMotion.passShoot) { deck.shootTicket(fromTug: tug) }
        withAnimation(PublicMotion.passSnap.delay(TodayDeckLayout.boxDelay(toward: .pass))) { deck.morphBoxes(to: .pass) }
        withAnimation(PublicMotion.headFade) { deck.fadeContent(to: .pass) }
        withAnimation(PublicMotion.passLatch.delay(TodayDeckLayout.latchDelay)) {
            deck.latchTab(for: .pass)
        } completion: {
            still { deck.finish(.pass, showing: shown, flight: flight) }
        }
    }

    /// Pass to battery: the battery tab tucks, the ticket lifts and drops out of the screen, the stub latches back.
    private func tuck(flight: Int) {
        mode = .battery
        tuckCount += 1
        if reduceMotion { return crossfade(to: .battery, flight: flight) }
        deck.clipTicket()
        withAnimation(PublicMotion.tabSnap) { deck.tuckBatteryTab() }
        withAnimation(PublicMotion.ticketLift) {
            deck.liftTicket()
        } completion: {
            withAnimation(PublicMotion.ticketDrop) { deck.dropTicket(showing: shown, flight: flight) }
        }
        withAnimation(PublicMotion.passSnap.delay(TodayDeckLayout.boxDelay(toward: .battery))) {
            deck.morphBoxes(to: .battery)
        }
        withAnimation(PublicMotion.headFade) { deck.fadeContent(to: .battery) }
        withAnimation(PublicMotion.passLatch.delay(TodayDeckLayout.latchDelay)) {
            deck.latchTab(for: .battery)
        } completion: {
            still { deck.finish(.battery, showing: shown, flight: flight) }
        }
    }

    /// Reduce Motion: boxes and tabs snap, the faces cross-fade, the haptics stay.
    private func crossfade(to target: Mode, flight: Int) {
        still { deck.place(at: target) }
        withAnimation(PublicMotion.passReduced) {
            deck.fadeContent(to: target)
        } completion: {
            still { deck.finish(target, showing: shown, flight: flight) }
        }
    }

    private func rest(at target: Mode) {
        still { deck.rest(at: target) }
        armed = false
    }

    private func still(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }

    private func viewport(_ channel: TodayBroadcastChannel) -> some View {
        PublicColor.artGround
            .overlay { artwork(for: channel) }
            .overlay { crtPowerOn }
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

    /// crtPowerOn: the art's brightness flickers 0, .55, .12, .85, .45, 1 over 120 ms when the screen comes on and on
    /// each channel change. A black veil carries it, so the art itself is never re-rendered.
    @ViewBuilder private var crtPowerOn: some View {
        if !reduceMotion {
            PublicColor.black
                .allowsHitTesting(false)
                .keyframeAnimator(initialValue: 0.0, trigger: crtPower) { veil, darkness in
                    veil.opacity(darkness)
                } keyframes: { _ in
                    LinearKeyframe(1.0, duration: 0)
                    LinearKeyframe(1 - PublicMotion.crtPowerOn[1], duration: PublicMotion.crtPowerOnStep)
                    LinearKeyframe(1 - PublicMotion.crtPowerOn[2], duration: PublicMotion.crtPowerOnStep)
                    LinearKeyframe(1 - PublicMotion.crtPowerOn[3], duration: PublicMotion.crtPowerOnStep)
                    LinearKeyframe(1 - PublicMotion.crtPowerOn[4], duration: PublicMotion.crtPowerOnStep)
                    LinearKeyframe(1 - PublicMotion.crtPowerOn[5], duration: PublicMotion.crtPowerOnStep)
                }
                .onAppear { crtPower += 1 }
                .onChange(of: selected) { crtPower += 1 }
        }
    }

    /// railRise: each tile rises 8 pt into place, 40 ms apart, when the rail appears. Offset and opacity only.
    private func rail(selected channel: TodayBroadcastChannel) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(channels.enumerated()), id: \.element.id) { index, item in
                tile(item, isSelected: item.id == channel.id)
                    .offset(y: railRisen || reduceMotion ? 0 : 8)
                    .opacity(railRisen || reduceMotion ? 1 : 0)
                    .animation(PublicMotion.railRise.delay(Double(index) * PublicMotion.railStagger), value: railRisen)
            }
        }
        .onAppear { railRisen = true }
        .onDisappear { still { railRisen = false } }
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

/// Where the deck's boxes, tabs and ticket stand, stepped by the deck one animation at a time. Animation completions can
/// land late or out of order, so no step assumes another has run: `finish` settles on the mode the deck shows when it
/// lands, and a late drop never moves a ticket its tuck already parked.
nonisolated struct TodayDeckSwitch {
    typealias Mode = PublicHeadTodayStatus.Mode

    private(set) var boxes: Mode
    private(set) var content: Mode
    private(set) var stubOffset: CGFloat
    private(set) var batteryTabOffset: CGFloat
    private(set) var ticketY: CGFloat
    private(set) var ticketScale: CGFloat = 1
    private(set) var ticketClips: Bool
    /// The switch under way, if any. Each switch gets a fresh id, so a completion from a superseded one is ignored.
    private(set) var flight: Flight?
    private var lastFlightID = 0

    struct Flight: Equatable {
        let id: Int
        let startedAt: Date
    }

    /// Longer than any switch's springs take to settle (about 0.65 s). A flight older than this lost its completion:
    /// SwiftUI drops `withAnimation` completions when the view leaves the hierarchy mid-switch.
    static let maxFlight: TimeInterval = 1.0

    var switching: Bool { flight != nil }

    /// A switch that is still inside its deadline. Past it, taps and tugs are live again.
    func inFlight(at now: Date) -> Bool {
        flight.map { now.timeIntervalSince($0.startedAt) < Self.maxFlight } ?? false
    }

    /// At rest in `mode`, every part where that mode keeps it.
    init(at mode: Mode) {
        boxes = mode
        content = mode
        stubOffset = TodayDeckLayout.stubOffset(at: mode)
        batteryTabOffset = TodayDeckLayout.batteryTabOffset(at: mode)
        ticketY = TodayDeckLayout.ticketY(at: mode)
        ticketClips = mode == .battery
    }

    /// At rest in `mode`, ending any switch. Flight ids keep counting, so no earlier completion can match a later one.
    mutating func rest(at mode: Mode) {
        let lastFlightID = lastFlightID
        self = Self(at: mode)
        self.lastFlightID = lastFlightID
    }

    /// Snaps the boxes, tabs and ticket to `mode`, leaving the faces and a switch in flight as they are.
    mutating func place(at mode: Mode) {
        var placed = Self(at: mode)
        placed.content = content
        placed.flight = flight
        placed.lastFlightID = lastFlightID
        self = placed
    }

    /// Starts a switch and returns its id; nil while another is still inside its deadline. A flight past its deadline
    /// is superseded, so a dropped completion can never lock the deck in one mode.
    mutating func begin(at now: Date) -> Int? {
        guard !inFlight(at: now) else { return nil }
        lastFlightID += 1
        flight = Flight(id: lastFlightID, startedAt: now)
        return lastFlightID
    }

    // MARK: Tug

    /// The tab hanging under the deck follows the finger.
    mutating func pullTab(_ offset: CGFloat, showing shown: Mode) {
        if shown == .battery { stubOffset = offset } else { batteryTabOffset = offset }
    }

    /// In battery mode the parked ticket waits just under the stub, so a shoot-up starts from it.
    mutating func holdTicket(underTug offset: CGFloat, showing shown: Mode) {
        if shown == .battery { ticketY = TodayPassTug.ticketRise(fromTug: offset) }
    }

    // MARK: Steps

    /// passShoot: the ticket rises out of the stub into the screen, and the stub travels up with it.
    mutating func shootTicket(fromTug tug: CGFloat) {
        ticketY = 0
        stubOffset = tug - TodayPassTug.ticketRise(fromTug: tug)
    }

    /// passSnap: the boxes morph.
    mutating func morphBoxes(to mode: Mode) { boxes = mode }

    /// headFade: the faces cross-fade.
    mutating func fadeContent(to mode: Mode) { content = mode }

    /// Before the exit, the ticket is clipped to the screen it falls out of.
    mutating func clipTicket() { ticketClips = true }

    /// tabSnap: the outgoing battery tab tucks under the slab.
    mutating func tuckBatteryTab() { batteryTabOffset = TodayDeckLayout.batteryTabOffset(at: .battery) }

    /// ticketLift: the ticket rises a few points before it drops.
    mutating func liftTicket() { ticketY = -CGFloat(TodayPassTug.spec.exitLiftPt) }

    /// ticketDrop: the ticket falls out of the screen, shrinking. Only while its tuck is under way: once the tuck has
    /// finished and parked the ticket, or a new open is raising it, a late drop would leave it shrunk in pass mode.
    mutating func dropTicket(showing shown: Mode, flight id: Int) {
        guard flight?.id == id, shown == .battery else { return }
        ticketY = CGFloat(TodayPassTug.spec.exitDropPt)
        ticketScale = CGFloat(TodayPassTug.spec.exitScaleFloor)
    }

    /// passLatch: the incoming tab latches under the slab.
    mutating func latchTab(for mode: Mode) {
        if mode == .pass {
            batteryTabOffset = TodayDeckLayout.batteryTabOffset(at: .pass)
        } else {
            stubOffset = TodayDeckLayout.stubOffset(at: .battery)
        }
    }

    /// Ends the switch toward `mode`. If the deck now shows another mode, say the pass expired mid-open, it rests there
    /// rather than holding a half-switched layout.
    mutating func finish(_ mode: Mode, showing shown: Mode, flight id: Int) {
        guard flight?.id == id else { return }
        flight = nil
        guard mode == shown, boxes == shown, content == shown else { return rest(at: shown) }
        place(at: mode)
    }
}
