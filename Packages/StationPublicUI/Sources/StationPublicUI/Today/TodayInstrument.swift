import StationCore
import StationDesignKit
import SwiftUI

struct TodayInstrument: View {
    let board: TodayBoard
    let history: Bool
    let openDay: String?
    let pick: (ActivityDay) -> Void
    @Environment(PublicStation.self) private var station

    var body: some View {
        let inputs = station.inputs
        let snapshot = inputs.account.isLinked ? inputs.today : nil
        let instrument = board.battery.flatMap { battery in
            snapshot.map { TodayBatteryInstrument(battery, source: $0.battery, now: inputs.now) }
        }
        drawer(instrument, pass: snapshot.flatMap { TodayFormat.memberCard($0, in: inputs) })
    }

    private func drawer(_ instrument: TodayBatteryInstrument?, pass: (days: String, claim: String?)?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let instrument {
                TodayBattery(instrument: instrument)
                PublicBulbs(board.bulbs.map { PublicBulb(TodayFormat.name(of: $0.daily), lit: $0.isDone) })
                    .padding(EdgeInsets(top: 16, leading: 18, bottom: 0, trailing: 18))
                if let pass {
                    HStack(spacing: 6) {
                        Image(systemName: "ticket")
                            .fixedPublicFont(.symbol(11))
                            .foregroundStyle(PublicColor.detail)
                        Text("Inter-Knot Pass")
                            .publicText(PublicTextStyle(12, .semibold, color: PublicColor.text, maxScale: 1.2))
                        Text("· \(pass.days)")
                            .publicText(PublicTextStyle(12, tabular: true, color: PublicColor.muted, maxScale: 1.2))
                        if let claim = pass.claim {
                            Spacer(minLength: 4)
                            let claimed = claim == "Claimed today"
                            HStack(spacing: 4) {
                                Image(systemName: claimed ? "checkmark.circle.fill" : "circle.dashed")
                                    .fixedPublicFont(.symbol(11, .semibold))
                                    .foregroundStyle(claimed ? PublicColor.up : PublicColor.passAmber)
                                Text(claim)
                                    .publicText(PublicTextStyle(12, tabular: true, color: PublicColor.detail, maxScale: 1.2))
                            }
                        }
                    }
                    .padding(EdgeInsets(top: 10, leading: 18, bottom: 0, trailing: 20))
                    .accessibilityElement(children: .combine)
                }
            } else {
                TodayDarkInstrument(connection: board.connection)
            }
            if let activity = board.activity {
                if history {
                    TodayHistory(activity: activity, openDay: openDay, pick: pick)
                        .padding(EdgeInsets(top: 18, leading: 16, bottom: 0, trailing: 16))
                } else {
                    ActivityGrid(months: TodayFormat.months(activity.weeks(18), style: .strip), style: .strip,
                                 selection: openDay, onPick: pick)
                        .padding(EdgeInsets(top: 14, leading: 16, bottom: 0, trailing: 16))
                }
            }
        }
    }
}

/// The drawer's 402 × 135 battery slab, the same block in both detents. Nil is the dark instrument.
private struct TodayBattery: View {
    let instrument: TodayBatteryInstrument?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let ticker = PublicTextStyle(15, .semibold, tabular: true, maxScale: 1.25)
    private static let line = PublicTextStyle(13, tabular: true, color: PublicColor.muted, maxScale: 1.25)
    private static let note = PublicTextStyle(11, color: PublicColor.muted, maxScale: 1.2)

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .bottom, spacing: 0) {
                figure
                Spacer(minLength: 12)
                if let instrument { status(instrument) }
            }
            .padding(.horizontal, 4)
            TodaySlabGauge(reading: instrument?.reading)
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
                        TodayNearCapTicker(full: full)
                    } else {
                        TodayChargeTicker(next: next, full: full)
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

/// Four chambers in the slab well, then their ceilings.
private struct TodaySlabGauge: View {
    let reading: BatteryChamberReading?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let tick = PublicTextStyle(10, .medium, tabular: true, color: PublicColor.muted, maxScale: 1.25)

    var body: some View {
        VStack(spacing: 5) {
            TodaySlabChambers(value: Double(reading?.value ?? 0), tone: reading?.state.lampTone)
                .frame(height: TodaySlabChambers.height)
                .publicSurface(.instrumentWell(radius: PublicRadius.lcd))
                .animation(PublicMotion.unlessReduced(PublicMotion.chamberFill, reduceMotion), value: reading?.value)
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

/// Solid lamp-toned fills with a half-point skin and no glow. The chamber being charged ends in a one-point edge.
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
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let text = TodayFormat.nextCharge(next: next, full: full, now: station.now())
            Text(text)
                .publicText(TodayBattery.ticker)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .contentTransition(.numericText(countsDown: true))
                .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: text)
        }
    }
}

private struct TodayNearCapTicker: View {
    let full: Date
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let text = "Full in \(TodayFormat.span(full.timeIntervalSince(station.now())))"
            Text(text)
                .publicText(TodayBattery.ticker)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .contentTransition(.numericText(countsDown: true))
                .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: text)
        }
    }
}

private struct TodayDarkInstrument: View {
    let connection: TodayBoard.Connection

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TodayBattery(instrument: nil)
            PublicBulbs(TodayBoard.Daily.allCases.map { PublicBulb(TodayFormat.name(of: $0), lit: false) })
                .padding(EdgeInsets(top: 16, leading: 18, bottom: 0, trailing: 18))
            Text(message)
                .publicText(PublicTextStyle(12, color: PublicColor.muted))
                .padding(EdgeInsets(top: 10, leading: 18, bottom: 0, trailing: 20))
        }
    }

    private var message: String {
        switch connection {
        case .noAccount: "Battery and dailies light up once you sign in."
        case .uidOnly: "A UID shows showcase agents. Sign in for battery and dailies."
        case .reading: "Reading HoYoLAB…"
        default: "Battery reads once HoYoLAB answers."
        }
    }
}

private struct TodayHistory: View {
    let activity: PublicActivity
    let openDay: String?
    let pick: (ActivityDay) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                stat("\(activity.streak)", unit: activity.streak == 1 ? " day" : " days", label: "STREAK")
                stat("\(activity.activeDays)", unit: " of \(activity.days)", label: "ACTIVE DAYS")
                stat("\(activity.milestones)", unit: nil, label: "MILESTONES")
            }
            .padding(.horizontal, 4)
            ActivityGrid(months: TodayFormat.months(activity.weeks(27), style: .calendar), style: .calendar,
                         selection: openDay, onPick: pick)
            ActivityLegend().padding(.horizontal, 4)
            if activity.isDayOne {
                Text("History starts today. Days before \(TodayFormat.monthDay(of: activity.today)) stay unobserved.")
                    .publicText(PublicTextStyle(12, color: PublicColor.muted))
                    .padding(.horizontal, 4)
            }
        }
    }

    private func stat(_ value: String, unit: String?, label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            PublicFigure(value, unit: unit, style: PublicType.figureLarge, unitStyle: PublicType.unitSmall)
            Text(label).publicText(PublicType.kicker)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A text line at the design's line height. Above the default text size it grows with the style, up to the style's cap.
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
