import StationCore
import StationDesignKit
import SwiftUI

/// The deck's battery bay in A1 ink: count, next charge or backup, four chambers and the in-game dailies. Each time it
/// lights, one charge sweeps the chambers left to right as a single bar; while it is dark they wait empty.
struct TodayBatteryBay: View {
    let battery: TodayBroadcastBattery
    var charged = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PublicStation.self) private var station

    var body: some View {
        let reading = battery.instrument.reading
        let tone = reading.state.lampTone
        VStack(spacing: 10) {
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        TodayBatteryGlyph(ink: tone.ink.opacity(PublicInkLevel.lit))
                            .frame(width: 6, height: 8)
                        TodayLCDText("BATTERY", size: 10, tracking: 0.14, ink: tone.ink.opacity(PublicInkLevel.label))
                    }
                    .frame(height: 12)
                    HStack(alignment: .bottom, spacing: 10) {
                        Text(battery.instrument.quantity)
                            .fixedPublicFont(.text(38, .semibold, expanded: true, tabular: true))
                            .tracking(38 * -0.02)
                            .foregroundStyle(tone.ink)
                            .publicGlow(tone.ink.opacity(PublicInkLevel.glow), radius: 3)
                            .lineLimit(1)
                            .fixedSize()
                            .frame(height: 28)
                        VStack(alignment: .leading, spacing: 3) {
                            fact(tone)
                            TodayLCDText("/\(BatteryChamberReading.capacity)", size: 13, tracking: 0.06,
                                         ink: tone.ink.opacity(PublicInkLevel.lit))
                                .frame(height: 16)
                        }
                    }
                }
                Spacer(minLength: 0)
                trailing(tone)
            }

            VStack(spacing: 5) {
                TodayBatteryChambers(level: charged || reduceMotion ? Double(reading.value) : 0, tone: tone)
                    // Draining waits until the bay has dimmed out, so a chamber never empties in view.
                    .animation(charged ? TodayDeckCues.chamberSweep.paced
                                       : TodayMotion.pace(.linear(duration: 0.01).delay(0.2)),
                               value: charged)
                HStack(spacing: 6) {
                    ForEach(BatteryChamberReading.ceilings, id: \.self) { ceiling in
                        TodayLCDText("\(ceiling)", size: 9, tracking: 0.06, ink: tone.ink.opacity(PublicInkLevel.label))
                            .frame(width: TodayBatteryChamber.Size.bay.width, height: 11, alignment: .trailing)
                    }
                }
            }

            tone.ink.opacity(PublicInkLevel.rule).frame(height: 1)

            HStack(spacing: 8) {
                HStack(spacing: 11) {
                    ForEach(battery.inGameBulbs, id: \.label) { bulb in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(tone.ink.opacity(bulb.isDone ? PublicInkLevel.lit : PublicInkLevel.ring))
                                .frame(width: 6, height: 6)
                                .padding(1)
                                .background(bulb.isDone ? tone.ink.opacity(PublicInkLevel.ring) : .clear, in: .circle)
                            TodayLCDText(bulb.label, size: 10, tracking: 0.1,
                                         ink: tone.ink.opacity(bulb.isDone ? PublicInkLevel.lit : PublicInkLevel.label))
                        }
                    }
                }
                Spacer(minLength: 0)
                VisibleClock(.everyMinute, enabled: charged) {
                    let span = TodayFormat.span(battery.nextDailyReset.timeIntervalSince(station.now())).uppercased()
                    TodayLCDText("RESET \(span)", size: 10, tracking: 0.1, ink: tone.ink.opacity(PublicInkLevel.lit))
                }
            }
            .frame(height: 12)
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 11, trailing: 14))
        .environment(\.todayLCDGlow, tone.ink.opacity(PublicInkLevel.glow))
        .background { TodayBayWash(ink: tone.ink) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(battery.instrument.quantity) of \(BatteryChamberReading.capacity)")
        .accessibilityValue(accessibilityValue)
    }

    /// NEXT and its ticker while charging, BACKUP and its estimate at cap.
    @ViewBuilder private func fact(_ tone: PublicLampTone) -> some View {
        HStack(spacing: 8) {
            switch battery.instrument.battery.state {
            case .charging(let next, let full):
                TodayLCDText("NEXT", size: 10, tracking: 0.14, ink: tone.ink.opacity(PublicInkLevel.label))
                VisibleClock(.periodic(from: .now, by: 1), enabled: charged, pausesWhileScrolling: true) {
                    let text = TodayFormat.chargeTicker(next: next, full: full, now: station.now())
                    TodayLCDText(text, size: 10, tracking: 0.1, ink: tone.ink.opacity(PublicInkLevel.lit))
                        .contentTransition(.numericText(countsDown: true))
                        .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: text)
                }
            case .capped:
                TodayLCDText("BACKUP", size: 10, tracking: 0.14, ink: tone.ink.opacity(PublicInkLevel.label))
                if let backup = battery.instrument.reading.backup {
                    TodayLCDText("+\(TodayFormat.number(backup.gainedSinceCap))", size: 12, weight: .regular,
                                 tracking: 0.04, ink: tone.ink)
                    TodayEstimateChip(ink: tone.ink)
                } else {
                    TodayLCDText("—", size: 12, weight: .regular, tracking: 0.04, ink: tone.ink)
                }
            }
        }
        .frame(height: 14)
    }

    /// The charge rate over when the battery fills, or how long it has sat full.
    @ViewBuilder private func trailing(_ tone: PublicLampTone) -> some View {
        let lit = tone.ink.opacity(PublicInkLevel.lit)
        VStack(alignment: .trailing, spacing: 3) {
            switch battery.instrument.battery.state {
            case .charging(_, let full):
                let amber = battery.instrument.reading.state == .amber
                TodayLCDText("1/6M", size: 10, tracking: 0.1, ink: lit).frame(height: amber ? 13 : 14)
                if amber {
                    VisibleClock(.everyMinute, enabled: charged) {
                        let span = TodayFormat.span(full.timeIntervalSince(station.now())).uppercased()
                        TodayLCDText("FULL IN \(span)", size: 11, tracking: 0.1, ink: tone.ink)
                    }
                    .frame(height: 14)
                    TodayLCDText(TodayFormat().time(full), size: 11, tracking: 0.1, ink: lit).frame(height: 16)
                } else {
                    TodayLCDText("FULL \(TodayFormat().time(full))", size: 11, tracking: 0.1, ink: tone.ink)
                        .frame(height: 16)
                }
            case .capped:
                TodayLCDText("1/18M", size: 10, tracking: 0.1, ink: lit).frame(height: 14)
                TodayLCDText(TodayFormat.cappedDuration(battery.instrument).uppercased(), size: 11, tracking: 0.1,
                             ink: tone.ink)
                    .frame(height: 16)
            }
        }
    }

    private var accessibilityValue: String {
        switch battery.instrument.battery.state {
        case .charging(_, let full): "Full at \(TodayFormat().time(full))"
        case .capped:
            battery.instrument.reading.backup.map { "Backup plus \($0.gainedSinceCap), estimated" } ?? "Full"
        }
    }
}

/// A JetBrains Mono line in A1 ink, glowing when the bay sets `todayLCDGlow`. Tracking is in em.
struct TodayLCDText: View {
    let text: String
    let size: CGFloat
    let weight: Font.Weight
    let tracking: CGFloat
    let ink: Color
    @Environment(\.todayLCDGlow) private var glow

    init(_ text: String, size: CGFloat, weight: Font.Weight = .medium, tracking: CGFloat, ink: Color) {
        self.text = text
        self.size = size
        self.weight = weight
        self.tracking = tracking
        self.ink = ink
    }

    var body: some View {
        let label = Text(text)
            .fixedPublicFont(.lcd(size, weight))
            .tracking(size * tracking)
            .foregroundStyle(ink)
        Group {
            if let glow {
                label.publicGlow(glow, radius: 3)
            } else {
                label
            }
        }
        .lineLimit(1)
        .fixedSize()
    }
}

extension EnvironmentValues {
    /// The glow under bay text: the bay's ink at 50%. Nil draws no glow.
    @Entry var todayLCDGlow: Color?
}

/// EST.: a backup count is an estimate.
struct TodayEstimateChip: View {
    let ink: Color

    var body: some View {
        TodayLCDText("EST.", size: 9, weight: .bold, tracking: 0.1, ink: ink.opacity(PublicInkLevel.lit))
            .padding(.horizontal, 4)
            .frame(height: 13)
            .background(ink.opacity(PublicInkLevel.ring), in: .rect(cornerRadius: 3))
    }
}

/// The A1 battery glyph the bay and the battery tab share: terminal, body and bolt on a 14 × 22 box.
struct TodayBatteryGlyph: View {
    let ink: Color

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 14, size.height / 22)
            context.translateBy(x: (size.width - 14 * scale) / 2, y: (size.height - 22 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -5, y: -1)
            context.fill(PublicShape.rounded(1).path(in: CGRect(x: 9.5, y: 1, width: 5, height: 3.2)), with: .color(ink))
            let body = PublicShape.rounded(3).path(in: CGRect(x: 6.3, y: 5.3, width: 11.4, height: 16.4))
            context.stroke(body, with: .color(ink), lineWidth: 2.6)
            let bolt = Path { path in
                path.addLines([CGPoint(x: 13.6, y: 7.5), CGPoint(x: 8.9, y: 14.2), CGPoint(x: 11.8, y: 14.2),
                               CGPoint(x: 10.4, y: 19.5), CGPoint(x: 15.1, y: 12.6), CGPoint(x: 12.2, y: 12.6)])
                path.closeSubpath()
            }
            context.fill(bolt, with: .color(ink))
        }
        .accessibilityHidden(true)
    }
}

/// The bay's four chambers read as one bar: `level` charge points fill them in order, so animating it sweeps a single
/// charge across them all.
private struct TodayBatteryChambers: View, Animatable {
    var level: Double
    let tone: PublicLampTone

    nonisolated var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(BatteryChamberReading.ceilings, id: \.self) { ceiling in
                let run = Double(BatteryChamberReading.pointsPerRun)
                TodayBatteryChamber(fill: min(max(1 + (level - Double(ceiling)) / run, 0), 1), tone: tone, size: .bay)
            }
        }
    }
}

/// One A1 chamber: a track, and once it holds charge a collar around the fill. A partial fill ends in a 1 pt edge,
/// which also leads the fill while it charges.
struct TodayBatteryChamber: View, Animatable {
    struct Size {
        let width: CGFloat
        let height: CGFloat
        let radius: CGFloat
        let inset: CGFloat

        static let bay = Size(width: 75, height: 14, radius: 4, inset: 2)
        static let tab = Size(width: 16, height: 8, radius: 3, inset: 1.5)
    }

    var fill: Double
    let tone: PublicLampTone
    let size: Size

    nonisolated var animatableData: Double {
        get { fill }
        set { fill = newValue }
    }

    var body: some View {
        let lit = min(max(fill, 0), 1)
        let inner = size.width - 2 * size.inset
        let corner = size.radius / 2
        let partial = lit < 1
        Color.clear
            .frame(width: size.width, height: size.height)
            .background(tone.ink.opacity(PublicInkLevel.ghost), in: .rect(cornerRadius: size.radius))
            .overlay(alignment: .leading) {
                if lit > 0 {
                    HStack(spacing: 0) {
                        tone.ink.opacity(PublicInkLevel.lit)
                            .frame(width: inner * lit)
                            .clipShape(.rect(topLeadingRadius: corner, bottomLeadingRadius: corner,
                                             bottomTrailingRadius: partial ? 0 : corner,
                                             topTrailingRadius: partial ? 0 : corner))
                        if partial {
                            tone.edge.frame(width: 1)
                        }
                    }
                    .padding(size.inset)
                    .background(tone.ink.opacity(PublicInkLevel.collar), in: .rect(cornerRadius: size.radius))
                }
            }
    }
}

/// The bay's faint ink wash: an ellipse 75% × 70% of the bay, centred at 32% across and 52% down.
private struct TodayBayWash: View {
    let ink: Color

    var body: some View {
        Canvas { context, size in
            let radiusX = size.width * 0.75, radiusY = size.height * 0.70
            context.translateBy(x: size.width * 0.32, y: size.height * 0.52)
            context.scaleBy(x: 1, y: radiusY / radiusX)
            let disc = Path(ellipseIn: CGRect(x: -radiusX, y: -radiusX, width: 2 * radiusX, height: 2 * radiusX))
            context.fill(disc, with: .radialGradient(Gradient(colors: [ink.opacity(PublicInkLevel.glassWash), ink.opacity(0)]),
                                                     center: .zero, startRadius: 0, endRadius: radiusX))
        }
        .clipShape(.rect(cornerRadius: 16))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
