import StationCore
import StationDesignKit
import SwiftUI

/// Both detents stack the battery slab, a 402 × 59 slot and the history well, so the well's top holds still and only
/// the slot and the well's contents change between them.
struct TodayInstrument: View, @MainActor Equatable {
    let board: TodayBoard
    let instrument: TodayBatteryInstrument?
    let history: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TodayBattery(instrument: instrument, history: history, hasActivity: board.activity != nil).equatable()
            slot
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: TodayEngagementRow.height, alignment: .top)
                .padding(EdgeInsets(top: 16, leading: 16, bottom: 0, trailing: 16))
            if let activity = board.activity {
                TodayActivitySlot(activity: activity, history: history)
                    .padding(EdgeInsets(top: 18, leading: 16, bottom: 0, trailing: 16))
            }
        }
    }

    static func tickerIsLive(detent: HeadDetent, history: Bool, hasActivity: Bool) -> Bool {
        history ? detent == .expanded : (detent == .medium || (detent == .expanded && !hasActivity))
    }

    static func openDay(for route: PublicSheetRoute?, today: GameDay) -> String? {
        guard case .day(let day) = route else { return nil }
        return (day ?? today).description
    }

    @ViewBuilder private var slot: some View {
        if history {
            if let activity = board.activity { TodayStats(activity: activity).equatable() }
        } else if let engagement = board.engagement {
            TodayEngagementSlot(engagement: engagement)
        } else {
            TodayDarkMessage(connection: board.connection)
        }
    }
}

private struct TodayEngagementSlot: View {
    let engagement: TodayBoard.Engagement
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        TodayEngagementRow(engagement: engagement, isShown: navigation.detent(of: .today) == .medium,
                           isUncovered: !navigation.hasSheet(on: .today))
    }
}

private struct TodayActivitySlot: View {
    let activity: PublicActivity
    let history: Bool
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        TodayActivityWell(activity: activity, history: history,
                          openDay: TodayInstrument.openDay(for: navigation.sheet(of: .today), today: activity.today))
            .equatable()
    }
}

private struct TodayBattery: View, @MainActor Equatable {
    let instrument: TodayBatteryInstrument?
    let history: Bool
    let hasActivity: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let ticker = PublicTextStyle(15, .semibold, tabular: true, maxScale: 1.25)
    private static let line = PublicTextStyle(13, tabular: true, color: PublicColor.muted, maxScale: 1.25)
    private static let note = PublicTextStyle(11, color: PublicColor.muted, maxScale: 1.2)

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.instrument == rhs.instrument
            && lhs.history == rhs.history
            && lhs.hasActivity == rhs.hasActivity
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .bottom, spacing: 0) {
                figure
                Spacer(minLength: 12)
                if let instrument { status(instrument) }
            }
            .padding(.horizontal, 4)
            TodaySlabGauge(reading: instrument?.reading).equatable()
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 0, trailing: 16))
    }

    private var figure: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                BatteryChamberGlyph(nil, size: 9, ink: PublicColor.muted)
                    .frame(width: 6, height: 8)
                Text("BATTERY").publicText(PublicType.kicker)
            }
            .todayLine(16, PublicType.kicker)
            HStack(alignment: .bottom, spacing: 10) {
                PublicFigure(instrument?.quantity ?? "–", style: PublicType.figureHero,
                             color: instrument == nil ? PublicColor.faint : nil)
                    .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: instrument?.reading.value)
                    .todayLine(48, PublicType.figureHero)
                if instrument != nil {
                    Text("of \(BatteryChamberReading.capacity)")
                        .publicText(Self.line)
                        .fixedSize()
                        .todayLine(16, Self.line)
                        .padding(.bottom, 6)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func status(_ instrument: TodayBatteryInstrument) -> some View {
        let reading = instrument.reading, tone = reading.state.lampTone
        let detail = TodayFormat().batteryDetail(instrument)
        return VStack(alignment: .trailing, spacing: 3) {
            HStack(spacing: 7) {
                Circle()
                    .fill(tone.drawerDot)
                    .frame(width: 7, height: 7)
                    .padding(1)
                    .background(tone.drawerRing, in: Circle())
                    .accessibilityHidden(true)
                switch instrument.battery.state {
                case .charging(let next, let full):
                    if reading.state == .amber {
                        TodayNearCapTicker(full: full, history: history, hasActivity: hasActivity)
                    } else {
                        TodayChargeTicker(next: next, full: full, history: history, hasActivity: hasActivity)
                    }
                case .capped:
                    Text(TodayFormat.cappedDuration(instrument))
                        .publicText(Self.ticker)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .contentTransition(.numericText())
                }
            }
            .todayLine(19, Self.ticker)
            if let detail {
                Text(detail.line)
                    .publicText(Self.line)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .todayLine(16, Self.line)
                if let note = detail.note {
                    Text(note)
                        .publicText(Self.note)
                        .lineLimit(1)
                        .todayLine(13, Self.note)
                }
            }
        }
        .padding(.bottom, 6)
    }
}

private struct TodaySlabGauge: View, @MainActor Equatable {
    let reading: BatteryChamberReading?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let tick = PublicTextStyle(10, .medium, tabular: true, color: PublicColor.muted, maxScale: 1.25)

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.reading == rhs.reading
    }

    var body: some View {
        VStack(spacing: 5) {
            TodaySlabChambers(value: Double(reading?.value ?? 0), tone: reading?.state.lampTone)
                .frame(height: TodaySlabChambers.height)
                .publicSurface(.instrumentWell(radius: PublicRadius.lcd))
                .animation(PublicMotion.unlessReduced(PublicMotion.chamberFill, reduceMotion), value: reading?.value)
                .id(reading == nil)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Battery")
                .accessibilityValue(reading.map { "\($0.value) of \(BatteryChamberReading.capacity)" } ?? "Unavailable")
            HStack(spacing: TodaySlabChambers.gap) {
                ForEach(BatteryChamberReading.ceilings, id: \.self) { ceiling in
                    Text(ceiling, format: .number)
                        .publicText(Self.tick)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .todayLine(12, Self.tick)
            .padding(.horizontal, TodaySlabChambers.inset)
            .accessibilityHidden(true)
        }
    }
}

private struct TodaySlabChambers: View, Animatable {
    var value: Double
    let tone: PublicLampTone?

    static let inset: CGFloat = 6
    static let gap: CGFloat = 6
    private static let chamber: CGFloat = 16
    private static let collar: CGFloat = 2
    static let height = chamber + 2 * inset

    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        let value = value, tone = tone
        Canvas { context, size in
            let count = CGFloat(BatteryChamberReading.chamberCount)
            let width = (size.width - 2 * Self.inset - Self.gap * (count - 1)) / count
            guard width > 2 * Self.collar else { return }
            if let tone {
                var wash = context
                wash.clip(to: PublicShape.rounded(PublicRadius.lcd).path(in: CGRect(origin: .zero, size: size), grow: -1))
                wash.translateBy(x: size.width * 0.4, y: size.height * 0.5)
                wash.scaleBy(x: size.width * 0.8, y: size.height * 1.4)
                wash.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                          with: .radialGradient(Gradient(colors: [tone.drawerAccent.opacity(PublicInkLevel.wash),
                                                                  tone.drawerAccent.opacity(0)]),
                                                center: .zero, startRadius: 0, endRadius: 1))
            }
            let outline = PublicShape.rounded(4)
            for (index, ceiling) in BatteryChamberReading.ceilings.enumerated() {
                let track = CGRect(x: Self.inset + CGFloat(index) * (width + Self.gap), y: Self.inset,
                                   width: width, height: Self.chamber)
                context.fill(outline.path(in: track),
                             with: .color(tone?.drawerAccent.opacity(PublicInkLevel.ghost) ?? PublicColor.lampOff))
                let share = min(max(1 + (value - Double(ceiling)) / Double(BatteryChamberReading.pointsPerRun), 0), 1)
                guard let tone, share > 0 else { continue }
                let live = share < 1
                var fill = track.insetBy(dx: Self.collar, dy: Self.collar)
                fill.size.width *= share
                var collar = track
                if live { collar.size.width = fill.width + 1 + 2 * Self.collar }
                context.fill(outline.path(in: collar), with: .color(tone.drawerAccent.opacity(PublicInkLevel.collar)))
                PublicDraw.surface(&context, in: fill, shape: live ? .corners(2, 0, 0, 2) : .rounded(2),
                                   paints: [.linear(angle: 180, stops: [.init(color: tone.drawerTop, location: 0),
                                                                        .init(color: tone.drawerBase, location: 1)])],
                                   shadows: [.inset(0, 0.5, 0, 0, 0xFFFFFF33), .inset(0, -0.5, 0, 0, 0x00000040)])
                if live {
                    context.fill(Path(CGRect(x: fill.maxX, y: fill.minY, width: 1, height: fill.height)),
                                 with: .color(tone.drawerEdge))
                }
            }
        }
    }
}

private struct TodayChargeTicker: View {
    let next: Date
    let full: Date
    let history: Bool
    let hasActivity: Bool
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if TodayInstrument.tickerIsLive(detent: navigation.detent(of: .today), history: history, hasActivity: hasActivity) {
            VisibleClock(.periodic(from: .now, by: 1)) { label }
        } else {
            label
        }
    }

    private var label: some View {
        let text = TodayFormat.nextCharge(next: next, full: full, now: station.now())
        return Text(text)
            .publicText(TodayBattery.ticker)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .contentTransition(.numericText(countsDown: true))
            .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: text)
    }
}

private struct TodayNearCapTicker: View {
    let full: Date
    let history: Bool
    let hasActivity: Bool
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if TodayInstrument.tickerIsLive(detent: navigation.detent(of: .today), history: history, hasActivity: hasActivity) {
            VisibleClock(.everyMinute) { label }
        } else {
            label
        }
    }

    private var label: some View {
        let text = "Full in \(TodayFormat.span(full.timeIntervalSince(station.now())))"
        return Text(text)
            .publicText(TodayBattery.ticker)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .contentTransition(.numericText(countsDown: true))
            .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: text)
    }
}

private struct TodayDarkMessage: View {
    let connection: TodayBoard.Connection

    var body: some View {
        Text(message)
            .publicText(PublicTextStyle(12, color: PublicColor.muted))
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: 0, leading: 2, bottom: 0, trailing: 4))
    }

    private var message: String {
        switch connection {
        case .noAccount: "Sign in to see Battery and dailies."
        case .uidOnly: "Your UID shows showcase agents. Sign in for Battery and dailies."
        case .reading: "Reading HoYoLAB…"
        default: "Waiting for HoYoLAB to update Battery."
        }
    }
}

private struct TodayStats: View, @MainActor Equatable {
    let activity: PublicActivity

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            stat("\(activity.streak)", unit: activity.streak == 1 ? " day" : " days", label: "STREAK")
            stat("\(activity.activeDays)", unit: " of \(activity.days)", label: "ACTIVE DAYS")
            stat("\(activity.milestones)", unit: nil, label: "MILESTONES")
        }
    }

    private func stat(_ value: String, unit: String?, label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            PublicFigure(value, unit: unit, style: PublicType.figureLarge, unitStyle: PublicType.unitSmall)
                .todayLine(26, PublicType.figureLarge)
            Text(label)
                .publicText(PublicType.kicker)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .todayLine(14, PublicType.kicker)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct TodayActivityWell: View, @MainActor Equatable {
    private struct MonthsKey: Equatable {
        let activity: PublicActivity
        let history: Bool
    }

    @MainActor private final class MonthsMemo {
        private var live = StationLiveMemo<MonthsKey, [ActivityMonth]>()

        func value(activity: PublicActivity, history: Bool, style: ActivityGrid.Style) -> [ActivityMonth] {
            live.value(for: MonthsKey(activity: activity, history: history)) {
                TodayFormat.months(activity.weeks(history ? 27 : 18), style: style)
            }
        }
    }

    let activity: PublicActivity
    let history: Bool
    let openDay: String?
    @Environment(PublicNavigation.self) private var navigation
    @State private var monthsMemo = MonthsMemo()

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.history == rhs.history && lhs.openDay == rhs.openDay && lhs.activity == rhs.activity
    }

    var body: some View {
        let style: ActivityGrid.Style = history ? .calendar : .strip
        let months = monthsMemo.value(activity: activity, history: history, style: style)
        VStack(alignment: .leading, spacing: 14) {
            ActivityGrid(months: months, style: style, selection: openDay) { day in
                navigation.present(.day(GameDay(day.id)), on: .today)
            }
            if history && activity.isDayOne {
                Text("History starts today. Days before \(TodayFormat.monthDay(of: activity.today)) stay unobserved.")
                    .publicText(PublicTextStyle(12, color: PublicColor.muted))
                    .padding(.horizontal, 4)
            }
        }
    }
}

private struct TodayLine: ViewModifier {
    let height: CGFloat
    let maxScale: CGFloat
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    func body(content: Content) -> some View {
        content.frame(height: height * min(max(1, scale), maxScale))
    }
}

private extension View {
    func todayLine(_ height: CGFloat, _ style: PublicTextStyle) -> some View {
        modifier(TodayLine(height: height, maxScale: style.maxScale))
    }
}
