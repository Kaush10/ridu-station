import StationCore
import StationDesignKit
import SwiftUI

/// The pass-mode well: Stats or Calendar under one toggle. It always opens on Stats with TOTAL COLLECTED, and both
/// reset when the deck leaves pass mode because the well leaves with it.
struct TodayPassWell: View {
    enum Page: Hashable { case stats, calendar }

    let pass: TodayPass
    @State private var page: Page
    @State private var showsSince = false
    @State private var sinceTaps = 0
    @Environment(\.openURL) private var openURL

    init(pass: TodayPass, page: Page = .stats) {
        self.pass = pass
        _page = State(initialValue: page)
    }

    var body: some View {
        Group {
            switch page {
            case .stats: stats
            case .calendar: calendar
            }
        }
        .padding(EdgeInsets(top: 16, leading: 14, bottom: 15, trailing: 14))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sensoryFeedback(PublicHaptics.selection, trigger: sinceTaps)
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
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)
                    Spacer(minLength: 0)
                    storeLink
                }
                .frame(height: 12)

                HStack(alignment: .bottom, spacing: 8) {
                    Button(action: toggleSince) {
                        Text(pass.hero)
                            .publicChromeText(.polished, font: .text(44, .black, expanded: true, tabular: true),
                                              figure: pass.hero, keyline: 0, lift: 2)
                            .tracking(44 * -0.02)
                            .lineLimit(1)
                            .fixedSize()
                            .frame(height: 48)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(pass.heroLabel(showsSince: showsSince).capitalized)
                    .accessibilityValue(heroValue)
                    .accessibilityHint("Shows since when")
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
                    .accessibilityElement(children: .combine)
                }
            }

            VStack(spacing: 0) {
                blockLabel
                Spacer(minLength: 0)
                strip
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
                    toggle
                }
            }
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
        sinceTaps += 1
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
                    VStack(spacing: sixWeeks ? 3 : 4) {
                        ForEach(weeks, id: \.first?.day) { week in
                            HStack(spacing: 3) {
                                ForEach(week, id: \.day) { day in
                                    TodayPassTile(day: day, look: pass.look(day), height: row - 2)
                                }
                            }
                            .padding(.top, 1)
                            .frame(height: row, alignment: .top)
                        }
                    }
                    .frame(height: 141, alignment: .top)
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
                toggle
            }
            .frame(height: 26)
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

    private var toggle: some View {
        HStack(spacing: 2) {
            segment(.stats, label: "Stats")
            segment(.calendar, label: "Calendar")
        }
        .padding(3)
        .publicSurface(.toggleTrack)
    }

    private func segment(_ target: Page, label: String) -> some View {
        let chosen = page == target
        return Button {
            page = target
        } label: {
            TodayPassToggleIcon(page: target, ink: chosen ? PublicColor.chromePolishedInk : PublicColor.chromeGraphiteInk)
                .frame(width: 12, height: 10)
                .frame(width: 28, height: 20)
                .background {
                    if chosen {
                        Color.clear.publicSurface(Self.chip)
                    }
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
                .padding(.vertical, -12)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private static let chip = PublicSurface.chrome(.satin, shape: .rounded(7), keyline: false, glint: false)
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

/// One calendar tile in the same key. Today claimed is the view's one shine; today waiting carries an amber dot.
private struct TodayPassTile: View {
    let day: InterKnotPassProjection.Day
    let look: TodayPass.Look
    let height: CGFloat

    var body: some View {
        Text("\(day.day.day)")
            .fixedPublicFont(.text(11, weight, tabular: true))
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background { ground }
            .overlay(alignment: .topTrailing) {
                if look == .todayWaiting {
                    Circle()
                        .fill(PublicColor.waitingAmber)
                        .frame(width: 4, height: 4)
                        .padding(3)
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
