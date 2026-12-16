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
    let now: Date
    let choice: TodayDeckChoice
    let wellPage: TodayPassWell.Page
    let onOpenDrawer: () -> Void
    @State private var selected: TodayBroadcastChannel.ID?
    @State private var deck: TodayDeckSwitch
    @State private var armed = false
    @State private var armCount = 0
    @State private var openCount = 0
    @State private var tuckCount = 0
    @State private var art: CGImage?
    /// False until the deck first appears, so its parts power on in their order rather than arriving drawn.
    @State private var lit = false
    /// Counts channel changes, each of which flickers the CRT's art.
    @State private var channelFlips = 0
    @State private var screenTaps = 0
    @State private var fit: CGFloat = 1
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.openURL) private var openURL
    @Environment(\.publicLinkScheme) private var linkScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.todayClaim) private var claim
    @Environment(\.publicStage) private var stage
    @Environment(\.stationTypography) private var typography
    @Environment(\.publicLaunchCovered) private var launchCovered
    @Environment(\.stationShell) private var shell

    init(channels: [TodayBroadcastChannel], battery: TodayBroadcastBattery?, pass: TodayPass?, now: Date,
         choice: TodayDeckChoice, wellPage: TodayPassWell.Page = .stats, onOpenDrawer: @escaping () -> Void) {
        self.channels = channels
        self.battery = battery
        self.pass = pass
        self.now = now
        self.choice = choice
        self.wellPage = wellPage
        self.onOpenDrawer = onOpenDrawer
        _deck = State(initialValue: TodayDeckSwitch(at: pass == nil ? .battery : choice.mode))
    }

    var body: some View {
        let channel = channels.first(where: { $0.id == selected }) ?? channels.first
        if channel != nil || battery != nil || pass != nil {
            let boxes = TodayDeckLayout.Boxes(deck.boxes, channel: channel != nil, battery: battery != nil)
            let height = boxes.slab + (pass == nil ? 0 : TodayDeckTab.band)
            ZStack(alignment: .top) {
                if let pass {
                    tabs(pass)
                        .offset(y: boxes.slab - TodayDeckTab.tuck)
                }
                slab(channel, boxes: boxes)
            }
            .frame(width: TodayDeckLayout.width, height: height, alignment: .top)
            // The claimed ticket landing in its slot: the deck gives under it and springs back.
            .keyframeAnimator(initialValue: 1.0, trigger: claim?.landings ?? 0) { deck, give in
                deck.scaleEffect(x: 2 - give, y: give, anchor: .bottom)
            } keyframes: { _ in
                CubicKeyframe(reduceMotion ? 1 : 0.982, duration: TodayMotion.wait(0.05))
                SpringKeyframe(1, duration: TodayMotion.wait(0.4), spring: Spring(response: 0.28, dampingRatio: 0.5))
            }
            .scaleEffect(fit, anchor: .top)
            .frame(maxWidth: .infinity)
            .frame(height: height * fit, alignment: .top)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                fit = TodayDeckLayout.fit(width)
            }
            .sensoryFeedback(trigger: armCount) { _, _ in
                shown == .pass ? PublicHaptics.batteryArm : PublicHaptics.selection
            }
            .sensoryFeedback(PublicHaptics.selection, trigger: channelFlips)
            .sensoryFeedback(PublicHaptics.glassKey, trigger: screenTaps)
            .sensoryFeedback(PublicHaptics.passOpen, trigger: openCount)
            .sensoryFeedback(PublicHaptics.passTuck, trigger: tuckCount)
            .sensoryFeedback(PublicHaptics.claimLand, trigger: claim?.landings ?? 0)
            .task(id: pass?.ticket.stem) {
                art = nil
                guard let ticket = pass?.ticket else { return }
                let loaded = await station.interKnotTicketArt(ticket)
                // A new ticket or account cancels this task; its late answer must not replace the newer art.
                guard !Task.isCancelled else { return }
                art = loaded
            }
            // Initial too: the deck can come on screen after its state was made, with a remembered pass mode to show.
            .onChange(of: shown, initial: true) { _, shown in
                guard !deck.inFlight(at: .now), deck.boxes != shown || deck.content != shown else { return }
                // A widget visit can arrive over a live Pass. Tuck without changing the saved face or
                // playing a tap haptic. A cold launch still starts directly on the requested face.
                if lit, !launchCovered, pass != nil, choice.visiting == .battery, shown == .battery,
                   let flight = deck.begin(at: .now) {
                    armed = false
                    tuck(flight: flight)
                } else {
                    rest(at: shown)
                }
            }
            // A link to the battery puts a ticket mid-ceremony straight into its slot, as leaving Today does.
            .onChange(of: choice.visiting) { _, visiting in
                if visiting == .battery { claim?.land() }
            }
            .task(id: deck.flight?.id) {
                // A switch whose completion never arrives settles at its deadline, so no tab stays tucked away.
                guard let id = deck.flight?.id else { return }
                try? await Task.sleep(for: .seconds(TodayDeckSwitch.maxFlight))
                guard !Task.isCancelled, deck.flight?.id == id else { return }
                rest(at: shown)
            }
            .onAppear {
                // Under the launch hatch the deck lands lit, without its power-on: that plays only where it can be
                // seen. The cover is read here, not in `body`, so the reveal does not redraw the deck.
                var still = Transaction()
                still.disablesAnimations = launchCovered || shell.isPresentingSidebar
                withTransaction(still) { lit = true }
            }
            .task(id: claimCue) {
                // Pass mode already showing: once the deck has powered on and is in view, the claimed ticket arrives
                // from nowhere.
                guard claimCue, (try? await TodayMotion.sleep(0.8)) != nil else { return }
                guard claimCue else { return }
                beginClaim(.fromNowhere)
            }
            .onDisappear {
                if deck.switching { rest(at: shown) }
            }
        }
    }

    static let slabBacking = PublicSlabBacking(cornerRadius: 28)

    /// Battery whenever no pass is active, whatever was chosen.
    private var shown: Mode { pass == nil ? .battery : choice.mode }

    /// The ceremony has the ticket, or is about to take it: the slot stays empty.
    private var ticketAway: Bool { claim?.holdsTicket == true || awaitsClaim }

    /// Pass mode is showing with nothing over Today, and today's claimed ticket hasn't had its ceremony. The stage
    /// draws under sheets, so a ceremony waits for them to close.
    private var awaitsClaim: Bool {
        guard let pass, let claim, stage != nil, shown == .pass, !navigation.hasSheet(on: .today) else { return false }
        return claim.isDue(pass) && navigation.detent(of: .today) == .compact && !shell.isPresentingSidebar
    }

    private func beginClaim(_ entry: TodayClaimStage.Entry) {
        guard let pass, let claim else { return }
        claim.begin(entry, pass: pass, art: art, typography: typography, reduceMotion: reduceMotion, on: stage)
    }

    /// Reports a part's place on screen to the ceremony, which flies between them.
    private func report(_ part: WritableKeyPath<TodayClaimStage.Frames, CGRect>) -> some ViewModifier {
        TodayClaimFrame(claim: claim?.frameReporter(for: pass, on: stage), part: part)
    }

    // MARK: Slab

    private func slab(_ channel: TodayBroadcastChannel?, boxes: TodayDeckLayout.Boxes) -> some View {
        VStack(spacing: 0) {
            bezel(channel, screen: boxes.screen)
            ZStack(alignment: .top) {
                if let channel {
                    rail(selected: channel)
                        .padding(.top, 12)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: boxes.slot, alignment: .top)
            lower
                .frame(height: boxes.lower, alignment: .bottom)
                .todayEdgeFeather(height: boxes.lower, glass: PublicColor.lcdGlass)
                .clipShape(.rect(cornerRadius: 16))
                .background { PublicMorphSurface(Self.batteryBaySurface, layers: .base) }
                .overlay { PublicMorphSurface(Self.batteryBaySurface, layers: .bevel) }
                .opacity(boxes.lower > 0 ? 1 : 0)
        }
        .padding(12)
        .background { Self.slabBacking }
        .modifier(report(\.slab))
    }

    /// What the deck shows, once it has lit.
    private func showing(_ face: Mode) -> Bool { lit && deck.content == face }

    /// A due claim ceremony may start: the deck is lit and nothing covers it. The cover is read only when a ceremony
    /// is due, so an ordinary reveal leaves the deck alone.
    private var claimCue: Bool { awaitsClaim && lit && !launchCovered }

    private func bezel(_ channel: TodayBroadcastChannel?, screen: CGFloat) -> some View {
        ZStack(alignment: .top) {
            if pass != nil {
                PublicMorphSurface(Self.passScreen)
                    .todayStage(showing(.pass), away: TodayAway(), enter: TodayDeckCues.passScreenIn,
                                exit: TodayDeckCues.passScreenOut)
            }
            if let channel {
                Button {
                    screenTaps += 1
                    switch channel.destination {
                    case .event(let id): navigation.present(.event(id), on: .today)
                    case .events: openURL(PublicLink.url(to: .events, scheme: linkScheme))
                    }
                } label: {
                    viewport(channel)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(channel.kicker), \(channel.title)")
                .accessibilityValue("\(TodayFormat.span(channel.ends.timeIntervalSince(now))) left")
                .accessibilityHint(channel.destination == .events ? "Opens Events" : "Opens the event")
                .todayPower(showing(.battery), enter: TodayDeckCues.crtOn, exit: TodayDeckCues.crtDown)
            }
            if let pass {
                ticket(pass)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: screen)
        .padding(screen > 0 ? 6 : 0)
        .background { PublicMorphSurface(.tvBezel) }
        .opacity(screen > 0 ? 1 : 0)
    }

    /// The ticket rides above the screen. Parked below the screen in battery mode and clipped to its window while it
    /// moves; at rest in pass mode its art overhangs the bezel freely.
    private func ticket(_ pass: TodayPass) -> some View {
        Color.clear
            .overlay(alignment: .topLeading) {
                TodayPassTicket(pass: pass, art: art)
                    .scaleEffect(deck.ticketScale)
                    .modifier(TodayDeckOffset(deck: deck, y: \.ticketY))
            }
            .clipShape(TodayTicketWindow(clips: deck.ticketClips))
            .opacity(ticketAway || reduceMotion && deck.content != .pass ? 0 : 1)
            .allowsHitTesting(false)
            .modifier(report(\.slot))
    }

    /// Both faces stay mounted while a pass exists and stand on the box's floor, so the box's top edge sweeps over
    /// them instead of dragging them along. Each comes and goes on its own cue.
    @ViewBuilder private var lower: some View {
        ZStack(alignment: .bottom) {
            if let battery {
                Button {
                    screenTaps += 1
                    onOpenDrawer()
                } label: {
                    TodayBatteryBay(battery: battery, charged: showing(.battery))
                        .contentShape(.rect(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens battery drawer")
                .frame(height: TodayDeckLayout.bayHeight, alignment: .top)
                .todayStage(showing(.battery), away: TodayDeckCues.bayAway, enter: TodayDeckCues.bayIn,
                            exit: TodayDeckCues.bayOut)
            }
            if let pass {
                TodayPassWell(pass: pass, page: wellPage, shown: showing(.pass))
                    .frame(height: TodayDeckLayout.wellHeight, alignment: .top)
                    .allowsHitTesting(showing(.pass))
                    .accessibilityHidden(!showing(.pass))
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Tabs

    private func tabs(_ pass: TodayPass) -> some View {
        ZStack(alignment: .top) {
            tab(for: .battery) {
                TodayPassStubTab(pass: pass, art: art)
                    .modifier(report(\.stub))
                    .opacity(claim?.holdsTicket == true ? 0 : 1)
            }
            .modifier(TodayDeckOffset(deck: deck, y: \.stubOffset))
            .accessibilityLabel("Inter-Knot Pass")
            .accessibilityValue("\(pass.daysLeftSpoken), ends \(TodayFormat.monthDay(of: pass.endsOn))")
            .accessibilityHint("Shows the pass")
            .accessibilityIdentifier("today.interKnotPass")

            tab(for: .pass) {
                TodayBatteryTab(battery: battery, shown: showing(.pass))
            }
            .modifier(TodayDeckOffset(deck: deck, y: \.batteryTabOffset))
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
            let offset = TodayPassTug.offset(forPull: pull, battery: shown == .pass)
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
            toggle(tug: reduceMotion ? 0 : TodayPassTug.offset(forPull: pull, battery: shown == .pass))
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
        guard let pass, let flight = deck.begin(at: .now) else { return }
        armed = false
        if shown == .pass {
            choice.choose(.battery)
            tuckCount += 1
            #if DEBUG || TESTFLIGHT
            claim?.rearm()
            #endif
            return tuck(flight: flight)
        }
        // Today's first open after the claim: the ceremony draws the ticket out while the deck switches behind it.
        let claiming = claim?.isDue(pass) == true && stage != nil
        if claiming { beginClaim(.drawn) }
        // Only an animated draw supplies its own opening beat.
        open(from: tug, flight: flight, quietly: claiming && !reduceMotion)
    }

    /// Battery to pass: the ticket shoots up out of the stub into the screen, the boxes follow, the battery tab latches.
    private func open(from tug: CGFloat, flight: Int, quietly: Bool = false) {
        choice.choose(.pass)
        if !quietly { openCount += 1 }
        if reduceMotion { return crossfade(to: .pass, flight: flight) }
        withAnimation(TodayMotion.pace(PublicMotion.passShoot)) { deck.shootTicket(fromTug: tug) }
        withAnimation(TodayMotion.pace(PublicMotion.deckMorph.delay(TodayDeckLayout.boxDelay(toward: .pass)))) {
            deck.morphBoxes(to: .pass)
        }
        // No transaction: every face leaves and arrives on its own cue.
        deck.fadeContent(to: .pass)
        withAnimation(TodayMotion.pace(PublicMotion.passLatch.delay(TodayDeckLayout.latchDelay))) {
            deck.latchTab(for: .pass)
        } completion: {
            still { deck.finish(.pass, showing: shown, flight: flight) }
        }
    }

    /// Pass to battery: the battery tab tucks, the ticket lifts and drops out of the screen, the stub latches back.
    private func tuck(flight: Int) {
        if reduceMotion { return crossfade(to: .battery, flight: flight) }
        deck.clipTicket()
        withAnimation(TodayMotion.pace(PublicMotion.tabSnap)) { deck.tuckBatteryTab() }
        withAnimation(TodayMotion.pace(PublicMotion.ticketLift)) {
            deck.liftTicket()
        } completion: {
            withAnimation(TodayMotion.pace(PublicMotion.ticketDrop)) { deck.dropTicket(showing: shown, flight: flight) }
        }
        withAnimation(TodayMotion.pace(PublicMotion.deckMorph.delay(TodayDeckLayout.boxDelay(toward: .battery)))) {
            deck.morphBoxes(to: .battery)
        }
        deck.fadeContent(to: .battery)
        withAnimation(TodayMotion.pace(PublicMotion.passLatch.delay(TodayDeckLayout.latchDelay))) {
            deck.latchTab(for: .battery)
        } completion: {
            still { deck.finish(.battery, showing: shown, flight: flight) }
        }
    }

    /// Reduce Motion: boxes and tabs snap, the faces cross-fade, the haptics stay.
    private func crossfade(to target: Mode, flight: Int) {
        still { deck.place(at: target) }
        withAnimation(TodayMotion.pace(PublicMotion.passReduced)) {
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
            .overlay { channelFlicker }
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
            // A channel change cuts the on-screen text over in one frame, as a set does; animated, each title would
            // crossfade inside the other's frame and clip.
            .overlay { crtText(channel).transaction(value: channel.id) { $0.animation = nil } }
            .frame(maxHeight: .infinity)
            .clipShape(.rect(cornerRadius: 10))
            .contentShape(.rect(cornerRadius: 10))
    }

    /// ON AIR and the channel number, then the kicker, title and deadline clock. Powering on, the small print comes up
    /// with the picture and the title's lines sink in a beat later.
    private func crtText(_ channel: TodayBroadcastChannel) -> some View {
        let on = showing(.battery)
        return VStack {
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
            .todayStage(on, away: TodayDeckCues.crtTextAway, enter: TodayDeckCues.crtTextIn, exit: TodayDeckCues.crtTextOut)

            Spacer(minLength: 0)

            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(channel.kicker.uppercased())
                        .publicText(PublicTextStyle(11, .bold, tracking: 0.14, color: PublicColor.white.opacity(0.8),
                                                    maxScale: 1.2))
                        .publicGlow(PublicColor.black.opacity(0.8), radius: 2, y: 1)
                        .todayStage(on, away: TodayDeckCues.crtTextAway, enter: TodayDeckCues.crtTextIn,
                                    exit: TodayDeckCues.crtTextOut)
                    StationDisplayHeading(channel.title, size: 27, lineLimit: 3)
                        .lineSpacing(-2)
                        .todayHeadingSink(on, enter: TodayDeckCues.headingIn, exit: TodayDeckCues.crtTextOut)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                deadlineClock(ends: channel.ends)
                    .todayStage(on, away: TodayDeckCues.crtTextAway, enter: TodayDeckCues.crtTextIn,
                                exit: TodayDeckCues.crtTextOut)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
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

    /// The event's deadline as the game's clock mark, in the heading's shading: yellow once only a few days are left.
    /// The days themselves are on the event's rail tile.
    private func deadlineClock(ends: Date) -> some View {
        VisibleClock(.everyMinute, enabled: showing(.battery)) {
            let urgent = TodayDeckLayout.isClosing(ends.timeIntervalSince(station.now()))
            TodayDeadlineGlyph()
                .fill(urgent ? LinearGradient.stationDisplayUrgent : LinearGradient.stationDisplay)
                .frame(width: 15, height: 15)
                .publicCastShadow(PublicColor.black.opacity(0.8), radius: 2, y: 1, shape: .capsule)
        }
    }

    /// The game's event-list pill on a rail tile: the clock and the time left, as 35d, 5h or 40m.
    private func deadlinePill(ends: Date) -> some View {
        VisibleClock(.everyMinute, enabled: showing(.battery)) {
            let interval = ends.timeIntervalSince(station.now())
            let left = TodayFormat.closesIn(interval)
            let ink = TodayDeckLayout.isClosing(interval) ? PublicColor.passYellow : PublicColor.white
            HStack(spacing: 3) {
                TodayDeadlineGlyph()
                    .fill(ink)
                    .frame(width: 10, height: 10)
                Text(left.value + left.unit.trimmingCharacters(in: .whitespaces))
                    .publicText(PublicTextStyle(10, .heavy, expanded: true, tabular: true, color: ink, maxScale: 1.1))
            }
            .padding(.leading, 4)
            .padding(.trailing, 6)
            .padding(.vertical, 2.5)
            .background(PublicColor.black.opacity(0.85), in: .capsule)
        }
        .padding(5)
        .accessibilityHidden(true)
    }

    /// The art's brightness flickers 0, .55, .12, .85, .45, 1 over 120 ms on each channel change. A black veil carries
    /// it, so the art itself is never re-rendered.
    @ViewBuilder private var channelFlicker: some View {
        if !reduceMotion {
            PublicColor.black
                .allowsHitTesting(false)
                .keyframeAnimator(initialValue: 0.0, trigger: channelFlips) { veil, darkness in
                    veil.opacity(darkness)
                } keyframes: { _ in
                    LinearKeyframe(1.0, duration: 0)
                    LinearKeyframe(1 - PublicMotion.crtFlicker[1], duration: PublicMotion.crtFlickerStep)
                    LinearKeyframe(1 - PublicMotion.crtFlicker[2], duration: PublicMotion.crtFlickerStep)
                    LinearKeyframe(1 - PublicMotion.crtFlicker[3], duration: PublicMotion.crtFlickerStep)
                    LinearKeyframe(1 - PublicMotion.crtFlicker[4], duration: PublicMotion.crtFlickerStep)
                    LinearKeyframe(1 - PublicMotion.crtFlicker[5], duration: PublicMotion.crtFlickerStep)
                }
        }
    }

    /// Each tile sinks out under the rising card as the pass opens, and rises 8 pt back into place, 40 ms apart, as the
    /// CRT comes back on.
    private func rail(selected channel: TodayBroadcastChannel) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(channels.enumerated()), id: \.element.id) { index, item in
                tile(item, isSelected: item.id == channel.id)
                    .todayStage(showing(.battery), away: TodayDeckCues.tileAway, enter: TodayDeckCues.tileIn(index),
                                exit: TodayDeckCues.tileOut(index))
            }
        }
    }

    private func tile(_ channel: TodayBroadcastChannel, isSelected: Bool) -> some View {
        Button {
            guard !isSelected else { return }
            channelFlips += 1
            withAnimation(PublicMotion.unlessReduced(PublicMotion.channelSwitch, reduceMotion)) {
                selected = channel.id
            }
        } label: {
            // Art and the deadline pill, no caption: the tile takes the rail's whole height to show more of the event.
            // The selected tile's lift is its own layer that fades, so the frame's shadow never changes size mid-switch.
            PublicColor.artGround
                .overlay { artwork(for: channel) }
                .overlay(alignment: .bottomTrailing) { deadlinePill(ends: channel.ends) }
                .frame(maxWidth: .infinity)
                .frame(height: TodayDeckLayout.railHeight)
                .clipShape(.rect(cornerRadius: 10))
                .crtGlass(radius: 10, depth: .strip)
                .publicSurface(Self.channelFrame)
                .background {
                    Color.clear
                        .publicSurface(Self.selectedChannelLift)
                        .opacity(isSelected ? 1 : 0)
                }
                .opacity(isSelected ? 1 : 0.62)
                .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(channel.id.rawValue), \(channel.label)")
        .accessibilityValue("\(TodayFormat.span(channel.ends.timeIntervalSince(now))) left")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private static let channelFrame = PublicSurface(shape: .rounded(10), paints: [],
                                                    shadows: [.outer(0, 0, 0, 1, 0x000000FF)])
    private static let selectedChannelLift = PublicSurface(
        shape: .rounded(10), paints: [],
        shadows: [.outer(0, 6, 12, -4, 0x000000E6), .outer(0, 0, 14, 0, 0xFFFFFF1F)]
    )

    /// The pass screen behind the ticket, #050608.
    private static let passScreen = PublicSurface(shape: .rounded(12), paints: [.vertical([(0x050608FF, 0), (0x050608FF, 1)])])

    static let batteryBaySurface = PublicSurface(
        shape: .rounded(16),
        paints: [.solid(PublicColor.lcdGlass)],
        shadows: [.inset(0, 2, 3, 0, 0x000000E6), .inset(0, 0, 0, 1, 0xFFFFFF0D), .outer(0, 1, 0, 0, 0xFFFFFF12)]
    )
}

/// Read each moving part's position here so a tug updates its transform without rebuilding the deck.
private struct TodayDeckOffset: ViewModifier {
    let deck: TodayDeckSwitch
    let y: KeyPath<TodayDeckSwitch, CGFloat>

    func body(content: Content) -> some View {
        content.offset(y: deck[keyPath: y])
    }
}

/// Writes one deck part's global frame into the claim stage.
private struct TodayClaimFrame: ViewModifier {
    let claim: TodayClaimStage?
    let part: WritableKeyPath<TodayClaimStage.Frames, CGRect>

    func body(content: Content) -> some View {
        content.background {
            if let claim {
                Color.clear
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { claim.frames[keyPath: part] = $0 }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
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

    /// The spec draws the deck 370 wide, on a 402 pt phone. Its parts are sized for that width, so the deck is laid out
    /// at 370 and scaled as one piece to the width it gets: a Pro Max shows the same deck larger, not a wider slab
    /// around parts that stayed put.
    static let width: CGFloat = 370

    static func fit(_ available: CGFloat) -> CGFloat {
        available > 0 ? available / width : 1
    }

    static let gap: CGFloat = 12
    static let railHeight: CGFloat = 69

    /// An event closing within three days wears its clock in yellow.
    static func isClosing(_ interval: TimeInterval) -> Bool { interval <= 3 * 86_400 }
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

/// Each face's cue in the mode switch, in seconds from the tap.
///
/// Toward pass: the CRT powers off into its beam and the rail's tiles sink one after another while the lower card's
/// edge rises over them, the bay dims out under that edge, and the well fills in behind it (its own cues live in
/// `TodayPassWell`). Toward battery: the well melts under the falling edge, the ticket drops out, the CRT powers on as
/// the ticket clears at 170 ms (its small print at 300 ms, its title's lines from 420 ms), the bay lights at 160 ms and
/// fills its chambers, and the rail rises back last.
nonisolated enum TodayDeckCues {
    static let passScreenIn = TodayCue.at(0, PublicMotion.todayScreenIn)
    static let passScreenOut = TodayCue.at(0.16, PublicMotion.todayScreenOut)

    static let crtDown = TodayCue.at(0, PublicMotion.crtOff)
    static let crtOn = TodayCue.at(0.17, PublicMotion.crtOn)
    static let crtTextAway = TodayAway(y: 6, blur: 3)
    static let crtTextOut = TodayCue.at(0, PublicMotion.crtTextOut)
    static let crtTextIn = TodayCue.at(0.30, PublicMotion.railRise)
    /// The title waits a beat after the small print, then its lines sink in one by one.
    static let headingIn = TodayCue.at(0.42, PublicMotion.crtHeadingSink)

    static let tileAway = TodayAway(y: 8, scale: 0.94, blur: 4, anchor: .bottom)
    static func tileOut(_ index: Int) -> TodayCue { .at(Double(index) * 0.025, PublicMotion.todayPartOut) }
    static func tileIn(_ index: Int) -> TodayCue { .at(0.26 + Double(index) * PublicMotion.railStagger, PublicMotion.railRise) }

    static let bayAway = TodayAway(scale: 0.97, blur: 6, anchor: .bottom)
    static let bayOut = TodayCue.at(0, PublicMotion.todayPartOut)
    static let bayIn = TodayCue.at(0.16, PublicMotion.bayIgnite)
    /// Once the bay has lit, one charge sweeps its chambers left to right, landing when the old staggered fill did.
    static let chamberSweep = TodayCue.at(0.26, PublicMotion.chamberSweep)
}

/// Where the deck's boxes, tabs and ticket stand, stepped by the deck one animation at a time. Animation completions can
/// land late or out of order, so no step assumes another has run: `finish` settles on the mode the deck shows when it
/// lands, and a late drop never moves a ticket its tuck already parked.
@MainActor @Observable final class TodayDeckSwitch {
    typealias Mode = PublicHeadTodayStatus.Mode

    private(set) var boxes: Mode = .battery
    private(set) var content: Mode
    private(set) var stubOffset: CGFloat = 0
    private(set) var batteryTabOffset: CGFloat = 0
    private(set) var ticketY: CGFloat = 0
    private(set) var ticketScale: CGFloat = 1
    private(set) var ticketClips = true
    /// The switch under way, if any. Each switch gets a fresh id, so a completion from a superseded one is ignored.
    private(set) var flight: Flight?
    @ObservationIgnored private var lastFlightID = 0

    struct Flight: Equatable {
        let id: Int
        let startedAt: Date
    }

    /// Longer than any switch's springs take to settle (about 0.65 s). A flight older than this lost its completion:
    /// SwiftUI drops `withAnimation` completions when the view leaves the hierarchy mid-switch.
    static let maxFlight: TimeInterval = TodayMotion.wait(1.0)

    var switching: Bool { flight != nil }

    /// A switch that is still inside its deadline. Past it, taps and tugs are live again.
    func inFlight(at now: Date) -> Bool {
        flight.map { now.timeIntervalSince($0.startedAt) < Self.maxFlight } ?? false
    }

    /// At rest in `mode`, every part where that mode keeps it.
    init(at mode: Mode) {
        content = mode
        place(at: mode)
    }

    /// At rest in `mode`, ending any switch. Flight ids keep counting, so no earlier completion can match a later one.
    func rest(at mode: Mode) {
        flight = nil
        content = mode
        place(at: mode)
    }

    /// Snaps the boxes, tabs and ticket to `mode`, leaving the faces and a switch in flight as they are.
    func place(at mode: Mode) {
        boxes = mode
        stubOffset = TodayDeckLayout.stubOffset(at: mode)
        batteryTabOffset = TodayDeckLayout.batteryTabOffset(at: mode)
        ticketY = TodayDeckLayout.ticketY(at: mode)
        ticketScale = 1
        ticketClips = mode == .battery
    }

    /// Starts a switch and returns its id; nil while another is still inside its deadline. A flight past its deadline
    /// is superseded, so a dropped completion can never lock the deck in one mode.
    func begin(at now: Date) -> Int? {
        guard !inFlight(at: now) else { return nil }
        lastFlightID += 1
        flight = Flight(id: lastFlightID, startedAt: now)
        return lastFlightID
    }

    // MARK: Tug

    /// The tab hanging under the deck follows the finger.
    func pullTab(_ offset: CGFloat, showing shown: Mode) {
        if shown == .battery { stubOffset = offset } else { batteryTabOffset = offset }
    }

    /// In battery mode the parked ticket waits just under the stub, so a shoot-up starts from it.
    func holdTicket(underTug offset: CGFloat, showing shown: Mode) {
        if shown == .battery { ticketY = TodayPassTug.ticketRise(fromTug: offset) }
    }

    // MARK: Steps

    /// passShoot: the ticket rises out of the stub into the screen, and the stub travels up with it.
    func shootTicket(fromTug tug: CGFloat) {
        ticketY = 0
        stubOffset = tug - TodayPassTug.ticketRise(fromTug: tug)
    }

    /// deckMorph: the boxes morph.
    func morphBoxes(to mode: Mode) { boxes = mode }

    /// The faces trade places, each on its own cue.
    func fadeContent(to mode: Mode) { content = mode }

    /// Before the exit, the ticket is clipped to the screen it falls out of.
    func clipTicket() { ticketClips = true }

    /// tabSnap: the outgoing battery tab tucks under the slab.
    func tuckBatteryTab() { batteryTabOffset = TodayDeckLayout.batteryTabOffset(at: .battery) }

    /// ticketLift: the ticket rises a few points before it drops.
    func liftTicket() { ticketY = -CGFloat(TodayPassTug.spec.exitLiftPt) }

    /// ticketDrop: the ticket falls out of the screen, shrinking. Only while its tuck is under way: once the tuck has
    /// finished and parked the ticket, or a new open is raising it, a late drop would leave it shrunk in pass mode.
    func dropTicket(showing shown: Mode, flight id: Int) {
        guard flight?.id == id, shown == .battery else { return }
        ticketY = CGFloat(TodayPassTug.spec.exitDropPt)
        ticketScale = CGFloat(TodayPassTug.spec.exitScaleFloor)
    }

    /// passLatch: the incoming tab latches under the slab.
    func latchTab(for mode: Mode) {
        if mode == .pass {
            batteryTabOffset = TodayDeckLayout.batteryTabOffset(at: .pass)
        } else {
            stubOffset = TodayDeckLayout.stubOffset(at: .battery)
        }
    }

    /// Ends the switch toward `mode`. If the deck now shows another mode, say the pass expired mid-open, it rests there
    /// rather than holding a half-switched layout.
    func finish(_ mode: Mode, showing shown: Mode, flight id: Int) {
        guard flight?.id == id else { return }
        flight = nil
        guard mode == shown, boxes == shown, content == shown else { return rest(at: shown) }
        place(at: mode)
    }
}
