import StationCore
import StationDesignKit
import SwiftUI

/// The pass-mode well: Stats or Calendar under one toggle. It always opens on Stats with TOTAL COLLECTED, and both
/// reset once the deck has left pass mode.
///
/// The well stays mounted under the deck's lower card and plays its own entrances. As the deck opens, its parts arrive
/// from the floor up behind the card's rising edge: toggle, footer, the bar strip's wave, the block label, then the
/// header, whose chrome figure lands flat on its wall and springs up. A page switch runs the same order from the
/// toggle, and the Calendar inks its numerals grey before its tiles rise under them. On the way out every part melts
/// down under the card's falling edge, top first.
struct TodayPassWell: View {
    enum Page: Hashable { case stats, calendar }

    private let figures: TodayPass
    let shown: Bool
    private let opening: Page
    @State private var page: Page
    @State private var showsSince = false
    /// wellWave: false while the page's parts wait pressed into the floor; true once they rise.
    @State private var risen = false
    // Hide with the deck's transaction, even when a link or an interrupted flight settles it instantly.
    private var visible: Bool { shown && risen }
    /// When the page's first part arrives after `risen` turns true: later while the deck's card is still rising.
    @State private var base = TodayWellCues.deckBase
    /// The hero waits flat on its wall until its header has arrived.
    @State private var heroUp = false
    /// The segment under a finger, and the chip's slide to a new page.
    @State private var held: Page?
    @State private var sliding = false
    @State private var landings = 0
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if DEBUG || TESTFLIGHT
    @AppStorage(TodayPass.showcaseKey) private var showcaseExtra = 0
    #endif

    /// The pass as drawn, including any extra Polychromes set in Ceremony Lab.
    private var pass: TodayPass {
        var pass = figures
        #if DEBUG || TESTFLIGHT
        pass.showcaseExtra = showcaseExtra
        #endif
        return pass
    }

    init(pass: TodayPass, page: Page = .stats, shown: Bool = true) {
        figures = pass
        self.shown = shown
        opening = page
        _page = State(initialValue: page)
    }

    var body: some View {
        ZStack(alignment: .top) {
            switch page {
            case .stats: stats.transition(TodayWellCues.pageLeave)
            case .calendar: calendar.transition(TodayWellCues.pageLeave)
            }
        }
        .padding(Self.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottomTrailing) {
            toggle
                .padding(Self.inset)
                .todayStage(shown, away: TodayWellCues.away, enter: TodayWellCues.toggleIn, exit: TodayWellCues.out(4))
        }
        .sensoryFeedback(PublicHaptics.segment, trigger: landings)
        .environment(\.todayWellWave, TodayWellWave.Phase(risen: visible, reduced: reduceMotion, base: base))
        .task(id: Visit(shown: shown, page: page)) { await visit() }
    }

    private static let inset = EdgeInsets(top: 16, leading: 14, bottom: 15, trailing: 14)

    private struct Visit: Hashable {
        let shown: Bool
        let page: Page
    }

    /// Arriving, the page rises and its hero springs up after its header. Leaving, everything melts out; once the card
    /// has covered the well it resets to its opening page, unflipped.
    private func visit() async {
        if shown {
            still { heroUp = false }
            risen = true
            guard page == .stats, (try? await TodayMotion.sleep(base + TodayWellCues.heroRise)) != nil else { return }
            heroUp = true
        } else {
            risen = false
            guard (try? await TodayMotion.sleep(TodayWellCues.settle)) != nil else { return }
            still {
                page = opening
                showsSince = false
                heroUp = false
                base = TodayWellCues.deckBase
            }
        }
    }

    private func still(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }

    /// One part of the page, arriving `after` its base and leaving `order` steps after the top.
    private func part(_ order: Int, after offset: Double) -> TodayStage {
        TodayStage(shown: visible, away: TodayWellCues.away, enter: .at(base + offset, PublicMotion.wellRise),
                   exit: TodayWellCues.out(order))
    }

    // MARK: Stats

    private var stats: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Button(action: toggleSince) {
                        HStack(spacing: 4) {
                            Text(pass.heroLabel(showsSince: showsSince))
                                .fixedPublicFont(.lcd(10, .medium))
                                .tracking(10 * 0.14)
                                .foregroundStyle(PublicColor.muted)
                                .publicRoll(showsSince)
                            if pass.showsWaitingClock {
                                Image(systemName: "clock.fill")
                                    .fixedPublicFont(.symbol(11))
                                    .foregroundStyle(PublicColor.waitingAmber)
                            }
                        }
                    }
                    .buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.selection))
                    .accessibilityHidden(true)
                    Spacer(minLength: 0)
                    storeLink
                }
                .frame(height: 12)

                // The whole figure row is the hero's button, so a thumb anywhere along it lands the press.
                Button(action: toggleSince) {
                    HStack(alignment: .bottom, spacing: 8) {
                        Text(pass.hero)
                            .publicChromeText(.polished, font: .text(44, .black, expanded: true, tabular: true),
                                              figure: pass.hero, keyline: 0, lift: 3.5)
                            .tracking(44 * -0.02)
                            .lineLimit(1)
                            .fixedSize()
                            .frame(height: 48)
                            .environment(\.publicChromeSunk, !heroUp && !reduceMotion)
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Worth")
                                .publicText(PublicTextStyle(12, color: PublicColor.muted, maxScale: 1))
                                .frame(height: 14)
                            Text(pass.worth)
                                .publicText(PublicTextStyle(15, .semibold, tabular: true, maxScale: 1))
                                .frame(height: 18)
                        }
                        .padding(.bottom, 5)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PublicChromePressStyle())
                .accessibilityLabel(pass.heroLabel(showsSince: showsSince).capitalized)
                .accessibilityValue("\(heroValue). Worth \(pass.worth)")
                .accessibilityHint("Shows since when")
            }
            .modifier(part(0, after: TodayWellCues.header))

            VStack(spacing: 0) {
                blockLabel
                    .modifier(part(1, after: TodayWellCues.blockLabel))
                Spacer(minLength: 0)
                // The bars rise on their own wave; the group only carries them out.
                strip
                    .todayStage(visible, away: TodayAway(), enter: .at(0, .linear(duration: 0)), exit: TodayWellCues.out(2))
                Spacer(minLength: 0)
            }
            .padding(.top, 16)
            .frame(maxHeight: .infinity)

            VStack(spacing: 11) {
                PublicColor.white.opacity(0x12 / 255).frame(height: 1)
                HStack(alignment: .bottom, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pass.claimedPercent)
                            .fixedPublicFont(.text(17, .semibold, expanded: true, tabular: true))
                            .tracking(17 * -0.01)
                            .foregroundStyle(PublicColor.text)
                            .frame(height: 20)
                        Text(pass.claimedCaption)
                            .publicText(PublicTextStyle(12, color: PublicColor.muted, maxScale: 1))
                            .frame(height: 14)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 0)
                }
            }
            .modifier(part(3, after: TodayWellCues.footer))
        }
    }

    /// The hero button also reads the waiting clock, since the label row's copy of the toggle stays silent.
    private var heroValue: String {
        let total = "\(pass.hero) Polychromes"
        guard pass.showsWaitingClock else { return total }
        return "\(total). Today's +90 not claimed. Resets at \(TodayFormat().time(pass.nextReset))."
    }

    private func toggleSince() {
        showsSince.toggle()
    }

    private var storeLink: some View {
        Button {
            openURL(TodayPass.storeURL)
        } label: {
            HStack(spacing: 3) {
                Text("Store")
                    .publicText(PublicTextStyle(12, .semibold, color: PublicColor.muted, maxScale: 1))
                Path { path in
                    path.move(to: CGPoint(x: 1.5, y: 6.5))
                    path.addLine(to: CGPoint(x: 6.5, y: 1.5))
                    path.addLines([CGPoint(x: 2.5, y: 1.5), CGPoint(x: 6.5, y: 1.5), CGPoint(x: 6.5, y: 5.5)])
                }
                .stroke(PublicColor.muted, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                .frame(width: 8, height: 8)
            }
            .frame(height: 12)
            .padding(16)
            .contentShape(Rectangle())
            .padding(-16)
        }
        .buttonStyle(TodayStoreLinkStyle())
        .accessibilityLabel("Store")
        .accessibilityHint("Opens the top-up store")
    }

    private var strip: some View {
        let width = (318 - 4 * CGFloat(InterKnotPassProjection.blockLength - 1)) / CGFloat(InterKnotPassProjection.blockLength)
        return HStack(alignment: .bottom, spacing: 4) {
            let strip = pass.projection.barStrip
            ForEach(Array(strip.enumerated()), id: \.element.day) { index, day in
                // TODAY is wider than a bar: near either end it hugs that end instead of spilling out of the well.
                TodayPassBar(look: pass.look(day),
                             labelEdge: index < 3 ? .leading : index >= strip.count - 3 ? .trailing : .center)
                    .frame(width: width)
                    .todayWellRise(after: TodayWellCues.strip + TodayWellWave.barDelay(index: index, of: strip.count),
                                   lift: 2)
            }
        }
        .frame(height: 26, alignment: .bottom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("This pass")
        .accessibilityValue("\(pass.projection.blockCounts.claimed) of \(InterKnotPassProjection.blockLength) days claimed")
    }

    // MARK: Calendar

    private var calendar: some View {
        let weeks = pass.projection.calendarWeeks
        let sixWeeks = weeks.count > 5
        let row: CGFloat = sixWeeks ? 21 : 25
        return VStack(spacing: 0) {
            VStack(spacing: 10) {
                blockLabel
                    .modifier(part(0, after: TodayWellCues.blockLabel))
                VStack(spacing: 5) {
                    HStack(spacing: 3) {
                        ForEach(Array(Self.weekdays.enumerated()), id: \.offset) { index, name in
                            Text(name)
                                .fixedPublicFont(.lcd(9, .medium))
                                .tracking(9 * 0.08)
                                .foregroundStyle(index == pass.projection.today.weekdayFromMonday
                                                 ? PublicColor.passLabelBright : PublicColor.passNumeralMissed)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 11)
                    .accessibilityHidden(true)
                    .modifier(part(1, after: TodayWellCues.weekdays))
                    VStack(spacing: sixWeeks ? 3 : 4) {
                        ForEach(Array(weeks.enumerated()), id: \.element.first?.day) { rowIndex, week in
                            HStack(spacing: 3) {
                                ForEach(Array(week.enumerated()), id: \.element.day) { column, day in
                                    let look = pass.look(day)
                                    TodayPassTile(day: day, look: look, height: row - 2,
                                                  delay: TodayWellWave.tileDelay(row: rowIndex, column: column,
                                                                                 rows: weeks.count))
                                }
                            }
                            .padding(.top, 1)
                            .frame(height: row, alignment: .top)
                        }
                    }
                    .frame(height: 141, alignment: .top)
                    .todayStage(visible, away: TodayAway(), enter: .at(0, .linear(duration: 0)), exit: TodayWellCues.out(2))
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(pass.toCome)
                        .fixedPublicFont(.text(15, .semibold, expanded: true, tabular: true))
                        .tracking(15 * -0.01)
                        .foregroundStyle(PublicColor.text)
                    Text(pass.toComeCaption)
                        .publicText(PublicTextStyle(12, color: PublicColor.muted, maxScale: 1))
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
            }
            .frame(height: 26)
            .modifier(part(3, after: TodayWellCues.footer))
        }
    }

    private static let weekdays = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]

    // MARK: Shared

    /// THIS PASS · 900 / 2700, then the block's dates or the days queued after it.
    private var blockLabel: some View {
        HStack(spacing: 8) {
            Text("THIS PASS · \(Text(pass.blockSum).foregroundStyle(PublicColor.passSum)) / \(pass.blockTotal)")
                .fixedPublicFont(.lcd(10, .medium))
                .tracking(10 * 0.14)
                .foregroundStyle(PublicColor.muted)
            Spacer(minLength: 0)
            Text(pass.blockTrailing)
                .fixedPublicFont(.lcd(10, .medium))
                .tracking(10 * 0.12)
                .foregroundStyle(PublicColor.muted)
        }
        .lineLimit(1)
        .frame(height: 12)
        .accessibilityElement(children: .combine)
    }

    /// Stats and Calendar share one chip. A held segment dims its icon; the chosen one presses its chip flat. On release
    /// the chip slides over flat, pops back up as it lands, and the segment haptic lands with it.
    private var toggle: some View {
        let lifted = held != page && !sliding
        // Each key extends outwards from the divider. Keep the track and icon centers fixed.
        return HStack(spacing: 0) {
            segment(.stats, label: "Stats")
            segment(.calendar, label: "Calendar")
        }
        .frame(width: 64, height: 26)
        .background(alignment: .topLeading) {
            ZStack {
                Color.clear.publicSurface(Self.flatChip)
                Color.clear.publicSurface(Self.chip)
                    .opacity(lifted || reduceMotion ? 1 : 0)
                    .animation(lifted ? PublicMotion.chromeRelease : PublicMotion.chromePress, value: lifted)
            }
            .frame(width: 28, height: 20)
            .offset(x: page == .stats ? 3 : 33, y: 3)
            .animation(PublicMotion.unlessReduced(TodayMotion.pace(PublicMotion.channelSwitch), reduceMotion), value: page)
        }
        .publicSurface(.toggleTrack)
        // A reversal or a tuck cancels the old slide before it can lift the chip or play its tick.
        .task(id: shown ? page : nil) {
            guard sliding else { return }
            guard shown else { sliding = false; return }
            if !reduceMotion {
                guard (try? await TodayMotion.sleep(TodayWellCues.chipLands)) != nil else { return }
            }
            guard !Task.isCancelled else { return }
            sliding = false
            landings += 1
        }
    }

    private func segment(_ target: Page, label: String) -> some View {
        let chosen = page == target
        return Button {
            choose(target)
        } label: {
            TodayPassToggleIcon(page: target, ink: chosen ? PublicColor.chromePolishedInk : PublicColor.chromeGraphiteInk)
                .frame(width: 12, height: 10)
                .offset(x: target == .stats ? 7 : -7)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(TodaySegmentStyle(dims: !chosen) { pressed in
            if pressed { held = target } else if held == target { held = nil }
        })
        .accessibilityLabel(label)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// The outgoing page blinks out while the chip starts across; the incoming one arrives from the toggle up.
    private func choose(_ target: Page) {
        guard target != page else { return }
        still { base = TodayWellCues.switchBase }
        sliding = true
        withAnimation(TodayMotion.pace(TodayWellCues.pageOut)) {
            page = target
            risen = false
        }
    }

    private static let chip = PublicSurface.chrome(.satin, shape: .rounded(7), keyline: false, glint: false)
    private static let flatChip = PublicSurface.chrome(.satin, shape: .rounded(7), lift: 0, keyline: false, glint: false)
}

/// A toggle segment: held, the one not chosen dims its icon to 50%.
private struct TodaySegmentStyle: ButtonStyle {
    let dims: Bool
    let onPress: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(dims && configuration.isPressed ? 0.5 : 1)
            .onChange(of: configuration.isPressed) { _, pressed in onPress(pressed) }
    }
}

/// The well's cues, in seconds after a page starts to arrive (plus `deckBase` while the deck is opening).
nonisolated enum TodayWellCues {
    /// The deck's card starts rising at 60 ms; the well's first part follows it in at 120 ms.
    static let deckBase = 0.12
    /// A page switch lets the outgoing page blink out before the incoming one inks in.
    static let switchBase = 0.06
    static let footer = 0.0
    static let strip = 0.04
    static let blockLabel = 0.08
    static let weekdays = 0.10
    static let header = 0.05
    /// The hero lands flat with its header and springs up off its wall once the header has nearly settled.
    static let heroRise = 0.16
    /// The toggle leads the deck entrance from the floor.
    static let toggleIn = TodayCue.at(deckBase - 0.02, PublicMotion.wellRise)
    /// How far below its place a part waits, and how soft it is there.
    static let away = TodayAway(y: 8, scale: 0.98, blur: 5, anchor: .bottom)
    /// Leaving, top to bottom 15 ms apart, each gone in 140 ms, before the card's edge reaches it.
    static func out(_ order: Int) -> TodayCue { .at(Double(order) * 0.015, PublicMotion.todayPartOut) }
    static let pageOut = PublicMotion.wellPageOut
    static var pageLeave: AnyTransition { .asymmetric(insertion: .identity, removal: .opacity) }
    static let chipLands = 0.2
    /// After this the card has covered the well and it can reset unseen.
    static let settle = 0.5
}

/// Held, the Store link dims to 45%.
private struct TodayStoreLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.45 : 1)
    }
}

/// One strip bar in the day-state key: satin claimed, polished or graphite today, graphite to come, a slot otherwise.
private struct TodayPassBar: View {
    let look: TodayPass.Look
    var labelEdge: HorizontalAlignment = .center

    var body: some View {
        switch look {
        case .claimed: bar(Self.claimed, height: 26)
        case .todayClaimed: bar(Self.todayClaimed, height: 30).overlay(alignment: labelAnchor) { today(PublicColor.passTodayLabel) }
        case .todayWaiting: bar(Self.todayWaiting, height: 30).overlay(alignment: labelAnchor) { today(PublicColor.waitingAmber) }
        case .toCome: bar(Self.toCome, height: 26)
        case .slot: bar(Self.slot, height: 26)
        case .outside: Color.clear.frame(height: 26)
        }
    }

    private var labelAnchor: Alignment { Alignment(horizontal: labelEdge, vertical: .bottom) }

    private func bar(_ surface: PublicSurface, height: CGFloat) -> some View {
        Color.clear.frame(height: height).publicSurface(surface)
    }

    private func today(_ ink: Color) -> some View {
        Text("TODAY")
            .fixedPublicFont(.text(9, .bold))
            .tracking(9 * 0.08)
            .foregroundStyle(ink)
            .fixedSize()
            .frame(width: 40, height: 12, alignment: labelAnchor)
            .offset(y: 14)
    }

    private static let claimed = PublicSurface.chrome(.satin, shape: .rounded(2), keyline: false, glint: false)
    private static let todayClaimed = PublicSurface.chrome(.polished, shape: .rounded(2), keyline: false, glint: false)
    private static let todayWaiting = PublicSurface.chrome(.graphite, shape: .rounded(2), lift: 2, keyline: false,
                                                           glint: false)
    private static let toCome = PublicSurface.chrome(.graphite, shape: .rounded(2), keyline: false, glint: false)
    private static let slot = PublicSurface.chromeSlotBar()
}

/// One calendar tile in the same key. Today claimed is the view's one shine; today waiting carries an amber dot. As
/// the Calendar arrives its numeral inks in grey first, then takes its own colour as its tile rises under it.
private struct TodayPassTile: View {
    let day: InterKnotPassProjection.Day
    let look: TodayPass.Look
    let height: CGFloat
    let delay: Double
    @Environment(\.todayWellWave) private var wave

    var body: some View {
        let inked = wave.risen || wave.reduced
        Text("\(day.day.day)")
            .fixedPublicFont(.text(11, weight, tabular: true))
            .foregroundStyle(inked ? ink : PublicColor.muted)
            .animation(TodayMotion.pace(PublicMotion.wellInk.delay(wave.base + delay)), value: wave)
            .opacity(wave.risen ? 1 : 0)
            .animation(TodayMotion.pace(wave.reduced ? PublicMotion.wellReduced : PublicMotion.wellInkBeat.delay(wave.base)),
                       value: wave)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background {
                ground.todayWellRise(after: delay, lift: look == .todayWaiting ? 2 : 1)
            }
            .overlay(alignment: .topTrailing) {
                if look == .todayWaiting {
                    Circle()
                        .fill(PublicColor.waitingAmber)
                        .frame(width: 4, height: 4)
                        .padding(3)
                        .todayWellRise(after: delay, lift: 2)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(TodayFormat.monthDay(of: day.day))
            .accessibilityValue(state)
    }

    @ViewBuilder private var ground: some View {
        switch look {
        case .claimed: Color.clear.publicSurface(Self.claimed)
        case .todayClaimed: Color.clear.publicSurface(Self.todayClaimed)
        case .todayWaiting: Color.clear.publicSurface(Self.todayWaiting)
        case .toCome: Color.clear.publicSurface(Self.toCome)
        case .slot: PublicChromeSlot(shape: .rounded(6))
        case .outside: EmptyView()
        }
    }

    private var weight: Font.Weight {
        switch look {
        case .claimed, .todayClaimed, .todayWaiting: .bold
        case .toCome, .slot, .outside: .semibold
        }
    }

    private var ink: Color {
        switch look {
        case .claimed: PublicColor.chromeSatinInk
        case .todayClaimed: PublicColor.chromePolishedInk
        case .todayWaiting: PublicColor.white
        case .toCome: PublicColor.chromeGraphiteInk
        case .slot: PublicColor.passNumeralMissed
        case .outside: PublicColor.passNumeralOutside
        }
    }

    private var state: String {
        switch day.state {
        case .claimed: "Claimed"
        case .missed: "Missed"
        case .waiting: "Not claimed yet"
        case .unobserved: "Not seen"
        case .toCome: "To come"
        case .outside: "Outside this pass"
        }
    }

    private static let claimed = PublicSurface.chrome(.satin, shape: .rounded(6), keyline: false, glint: false)
    private static let todayClaimed = PublicSurface.chrome(.polished, shape: .rounded(6), keyline: false)
    private static let todayWaiting = PublicSurface.chrome(.graphite, shape: .rounded(6), lift: 2, keyline: false,
                                                           glint: false)
    private static let toCome = PublicSurface.chrome(.graphite, shape: .rounded(6), keyline: false, glint: false)
}

/// The toggle's two icons: three rising bars for Stats, six squares for Calendar.
private struct TodayPassToggleIcon: View {
    let page: TodayPassWell.Page
    let ink: Color

    var body: some View {
        Canvas { context, _ in
            let cells: [CGRect] = switch page {
            case .stats:
                [CGRect(x: 0.5, y: 6, width: 2.5, height: 4), CGRect(x: 4.75, y: 3, width: 2.5, height: 7),
                 CGRect(x: 9, y: 0, width: 2.5, height: 10)]
            case .calendar:
                [0, 4.5, 9].flatMap { x in [0.5, 6].map { y in CGRect(x: x, y: y, width: 3, height: 3.5) } }
            }
            let path = Path { path in
                cells.forEach { path.addPath(PublicShape.rounded(0.5).path(in: $0)) }
            }
            context.fill(path, with: .color(ink))
        }
        .accessibilityHidden(true)
    }
}

/// wellWave: pass-well tiles and bars start pressed flat into the floor and rise to their lift on a wave from the
/// top-left corner. The front is an arc that speeds up as it travels: first tile at 80 ms, last at 240 ms, settled
/// by about 490 ms; the bar strip sweeps left to right over 0–160 ms. Reduce Motion fades the whole well instead.
nonisolated enum TodayWellWave {
    struct Phase: Equatable {
        var risen = true
        var reduced = false
        /// Added to every part's own delay: the page's arrival time.
        var base = 0.0
    }

    static let riseAt = 0.08
    static let spread = 0.16
    /// Eases the first step so the corner tile doesn't rise alone.
    static let soft = 0.3

    /// The start delay at a normalised distance 0…1 from where the wave begins.
    static func delay(distance: Double, riseAt: Double = riseAt) -> Double {
        let d = min(max(distance, 0), 1)
        return riseAt + spread * (sqrt(d + soft) - sqrt(soft)) / (sqrt(1 + soft) - sqrt(soft))
    }

    static func barDelay(index: Int, of count: Int) -> Double {
        delay(distance: count > 1 ? Double(index) / Double(count - 1) : 0, riseAt: 0)
    }

    /// Distance between tile centres on the 318 pt grid: seven columns, 3 pt gaps, 29 pt rows.
    static func tileDelay(row: Int, column: Int, rows: Int) -> Double {
        let width = (318.0 - 6 * 3) / 7
        func center(_ r: Int, _ c: Int) -> CGPoint { CGPoint(x: Double(c) * (width + 3), y: Double(r) * 29) }
        let far = hypot(center(max(rows - 1, 0), 6).x, center(max(rows - 1, 0), 6).y)
        let here = center(row, column)
        return delay(distance: far > 0 ? hypot(here.x, here.y) / far : 0)
    }
}

extension EnvironmentValues {
    @Entry var todayWellWave = TodayWellWave.Phase()
}

private struct TodayWellRise: ViewModifier {
    let delay: Double
    let lift: CGFloat
    @Environment(\.todayWellWave) private var wave

    func body(content: Content) -> some View {
        content
            .offset(y: wave.risen || wave.reduced ? 0 : lift)
            .opacity(wave.risen ? 1 : 0)
            .animation(TodayMotion.pace(wave.reduced ? PublicMotion.wellReduced : PublicMotion.wellRise.delay(wave.base + delay)),
                       value: wave)
    }
}

private extension View {
    func todayWellRise(after delay: Double, lift: CGFloat) -> some View {
        modifier(TodayWellRise(delay: delay, lift: lift))
    }
}
