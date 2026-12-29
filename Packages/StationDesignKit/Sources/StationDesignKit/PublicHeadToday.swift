import SwiftUI

/// The Today head LCD. It follows the deck: battery mode shows state 1 (a fact line and the last ten days), pass mode
/// shows state 2 (the count, a 24-bar meter and the four dailies). The Battery inks are A1; the history and the
/// dailies keep their own greens in every state.
nonisolated public struct PublicHeadTodayStatus: Equatable, Sendable {
    public enum Mode: Hashable, Sendable {
        case battery
        case pass
    }

    /// One game day of the ledger.
    public enum Day: Hashable, Sendable {
        case full
        case partial
        case unobserved
        case milestone
        /// Today, until the ledger records a level.
        case inProgress
    }

    public static let historyLength = 10
    public static let dailyCount = 4

    public let mode: Mode
    public let reading: BatteryChamberReading
    /// State 1's fact line, 15 characters at most: "FULL 8:51 PM", "BACKUP +24 EST".
    public let fact: String
    /// State 1: the last ten game days, oldest first.
    public let history: [Day]
    /// State 2: dailies done today, filled left to right.
    public let dailiesDone: Int
    public let lip: LipTone

    public init(mode: Mode, reading: BatteryChamberReading, fact: String, history: [Day], dailiesDone: Int, lip: LipTone) {
        self.mode = mode
        self.reading = reading
        self.fact = fact
        self.history = Array(history.suffix(Self.historyLength))
        self.dailiesDone = min(max(0, dailiesDone), Self.dailyCount)
        self.lip = lip
    }

    /// State 2's trailing backup gain, shown only at cap.
    public var backupGain: Int? {
        reading.state.isCapped ? reading.backup?.gainedSinceCap : nil
    }

    var historySummary: String {
        let full = history.count { $0 == .full }, partial = history.count { $0 == .partial }
        let milestone = history.count { $0 == .milestone }
        var parts = ["\(full) full", "\(partial) partial"]
        if milestone > 0 { parts.append("\(milestone) milestone") }
        let today = history.last == .inProgress ? " Today in progress." : ""
        return "Last \(history.count) days: \(parts.joined(separator: ", ")).\(today)"
    }

    var accessibilityValue: String {
        switch mode {
        case .battery:
            return "\(fact.lowercased()). \(historySummary)"
        case .pass:
            let gain = backupGain.map { ", backup +\($0)" } ?? ""
            return "\(reading.value) of \(BatteryChamberReading.capacity)\(gain). "
                + "\(dailiesDone) of \(Self.dailyCount) dailies done."
        }
    }
}

/// State 2's meter: 24 bars, 10 points a bar and six bars a chamber.
nonisolated public struct PublicHeadMeter: Equatable, Sendable {
    public static let barCount = 24
    public static let barsPerChamber = 6
    public static let pointsPerBar = 10
    public static let barWidth: CGFloat = 2
    public static let barHeight: CGFloat = 12
    public static let barGap: CGFloat = 1.5
    public static let chamberGap: CGFloat = 4
    public static let width: CGFloat = 90

    public let lit: Int
    /// The next bar's height, bottom-aligned, or nil when the value sits on a bar's edge.
    public let partialHeight: CGFloat?
    public let showsGhost: Bool

    public init(value: Int, capped: Bool) {
        let value = min(max(0, value), Self.barCount * Self.pointsPerBar)
        if capped || value >= Self.barCount * Self.pointsPerBar {
            lit = Self.barCount
            partialHeight = nil
            showsGhost = false
            return
        }
        lit = value / Self.pointsPerBar
        let remainder = value % Self.pointsPerBar
        partialHeight = remainder == 0 ? nil
            : max(2, (Self.barHeight * CGFloat(remainder) / CGFloat(Self.pointsPerBar)).rounded())
        showsGhost = true
    }

    public static func barX(_ index: Int) -> CGFloat {
        let chamber = index / barsPerChamber, slot = index % barsPerChamber
        let chamberWidth = CGFloat(barsPerChamber) * barWidth + CGFloat(barsPerChamber - 1) * barGap
        return CGFloat(chamber) * (chamberWidth + chamberGap) + CGFloat(slot) * (barWidth + barGap)
    }
}

struct PublicHeadTodayReadout: View {
    let status: PublicHeadTodayStatus

    private var ink: Color { status.reading.state.lampTone.ink }
    private var capped: Bool { status.reading.state.isCapped }

    var body: some View {
        // Keep the two LCD layouts fixed. Dim one before lighting the other so the new meter
        // never draws through the outgoing time.
        ZStack {
            face(.battery)
            face(.pass)
        }
    }

    private func face(_ mode: PublicHeadTodayStatus.Mode) -> some View {
        HStack(spacing: 0) {
            leading(mode)
            Spacer(minLength: 6)
            trailing(mode)
        }
        .padding(.leading, mode == .battery ? 11 : 12)
        .padding(.trailing, mode == .battery ? 9 : 12)
        .opacity(status.mode == mode ? 1 : 0)
        .animation(status.mode == mode ? PublicMotion.light.delay(0.05) : PublicMotion.light, value: status.mode)
    }

    private func leading(_ mode: PublicHeadTodayStatus.Mode) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: mode == .battery ? 6 : 5) {
                PublicHeadTodayGlyph(capped: capped, cells: mode == .battery, ink: ink)
                Text(mode == .battery ? status.fact : "\(status.reading.value)")
                    .fixedPublicFont(.lcd(12, mode == .battery ? .medium : .bold))
                    .tracking(mode == .battery ? 1.2 : 0.48)
                    .foregroundStyle(ink)
                    .publicGlow(ink.opacity(PublicInkLevel.glow), radius: 3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .publicRoll(mode == .battery ? status.fact : "\(status.reading.value)")
            }
            .layoutPriority(1)
            if mode == .pass {
                PublicHeadMeterCanvas(meter: PublicHeadMeter(value: status.reading.value, capped: capped), ink: ink)
                    .equatable()
                    .frame(width: PublicHeadMeter.width, height: PublicHeadMeter.barHeight)
                if let gain = status.backupGain {
                    Text("+\(gain)")
                        .fixedPublicFont(.lcd(12, .medium))
                        .tracking(0.48)
                        .foregroundStyle(ink.opacity(PublicInkLevel.trailing))
                        .publicGlow(ink.opacity(PublicInkLevel.glow), radius: 3)
                        .lineLimit(1)
                        .fixedSize()
                        .publicRoll(gain)
                }
            }
        }
    }

    @ViewBuilder private func trailing(_ mode: PublicHeadTodayStatus.Mode) -> some View {
        switch mode {
        case .battery:
            PublicHeadHistoryCanvas(days: status.history)
                .equatable()
                .frame(width: PublicHeadTodayPills.width(PublicHeadTodayStatus.historyLength),
                       height: PublicHeadTodayPills.height)
        case .pass:
            HStack(spacing: 5) {
                PublicHeadFlameGlyph(ink: ink)
                PublicHeadDailies(done: status.dailiesDone)
            }
        }
    }
}

enum PublicHeadTodayPills {
    static let width: CGFloat = 6
    static let height: CGFloat = 12
    static let gap: CGFloat = 3
    static let shape = PublicShape.rounded(2)

    static func width(_ count: Int) -> CGFloat {
        CGFloat(count) * width + CGFloat(max(0, count - 1)) * gap
    }

    static func rect(_ index: Int) -> CGRect {
        CGRect(x: CGFloat(index) * (width + gap), y: 0, width: width, height: height)
    }
}

private struct PublicHeadMeterCanvas: View, Equatable {
    let meter: PublicHeadMeter
    let ink: Color

    var body: some View {
        Canvas { context, _ in
            func bar(_ index: Int, height: CGFloat = PublicHeadMeter.barHeight) -> CGRect {
                CGRect(x: PublicHeadMeter.barX(index), y: PublicHeadMeter.barHeight - height,
                       width: PublicHeadMeter.barWidth, height: height)
            }
            if meter.showsGhost {
                let ghost = Path { path in (0..<PublicHeadMeter.barCount).forEach { path.addRect(bar($0)) } }
                context.fill(ghost, with: .color(ink.opacity(PublicInkLevel.ghost)))
            }
            let lit = Path { path in (0..<meter.lit).forEach { path.addRect(bar($0)) } }
            context.fill(lit, with: .color(ink.opacity(PublicInkLevel.lit)))
            if let height = meter.partialHeight, meter.lit < PublicHeadMeter.barCount {
                context.fill(Path(bar(meter.lit, height: height)), with: .color(ink))
            }
        }
        .accessibilityHidden(true)
    }
}

struct PublicHeadHistoryCanvas: View, Equatable {
    let days: [PublicHeadTodayStatus.Day]

    var slots: [PublicHeadTodayStatus.Day] {
        let visible = Array(days.suffix(PublicHeadTodayStatus.historyLength))
        let pad = PublicHeadTodayStatus.historyLength - visible.count
        return pad == 0 ? visible : Array(repeating: PublicHeadTodayStatus.Day.unobserved, count: pad) + visible
    }

    var body: some View {
        Canvas { context, _ in
            for (index, day) in slots.enumerated() {
                let rect = PublicHeadTodayPills.rect(index)
                let pill = PublicHeadTodayPills.shape.path(in: rect)
                switch day {
                case .full:
                    context.fill(pill, with: .color(PublicColor.lampGreen))
                case .partial:
                    context.fill(pill, with: .color(PublicColor.lampGreenDim))
                case .unobserved:
                    context.fill(pill, with: .color(PublicColor.lampOff))
                case .milestone:
                    context.fill(pill, with: .color(PublicColor.lampGreen))
                    let pip = CGRect(x: rect.midX - 1.5, y: rect.midY - 3.5, width: 3, height: 7)
                    context.fill(PublicShape.rounded(1.5).path(in: pip), with: .color(PublicColor.white))
                case .inProgress:
                    context.stroke(PublicHeadTodayPills.shape.path(in: rect, grow: -0.5),
                                   with: .color(PublicColor.liveGreen), lineWidth: 1)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct PublicHeadDailies: View {
    let done: Int

    private static let lit = PublicSurface(shape: PublicHeadTodayPills.shape, paints: [.solid(PublicColor.headDailyLit)],
                                           shadows: [.outer(0, 0, 5, 0, PublicColor.headDailyBloom)])
    private static let unlit = PublicSurface(shape: PublicHeadTodayPills.shape, paints: [.solid(PublicColor.headDailyUnlit)])

    private static let pillSize = CGSize(width: PublicHeadTodayPills.width, height: PublicHeadTodayPills.height)

    var body: some View {
        HStack(spacing: PublicHeadTodayPills.gap) {
            ForEach(0..<PublicHeadTodayStatus.dailyCount, id: \.self) { index in
                (index < done ? Self.lit : Self.unlit)
                    .sized(Self.pillSize)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The dailies' label: the engagement flame, outlined at the Battery glyph's cap height and rendered stroke weight.
struct PublicHeadFlameGlyph: View {
    let ink: Color

    /// The Battery glyph's 2.6-unit stroke drawn 9 points tall from a 22-unit box.
    private static let line: CGFloat = 2.6 * 9 / 22
    private static let size = CGSize(width: 6.5, height: 9)
    private static let bounds = CGRect(x: 8.13, y: 6.6, width: 5.98, height: 8.8)

    static func scale(in size: CGSize) -> CGFloat? {
        guard size.isDrawableSize, size.height > line else { return nil }
        return (size.height - line) / bounds.height
    }

    var body: some View {
        Canvas { context, size in
            guard let scale = Self.scale(in: size) else { return }
            let bounds = Self.bounds
            context.translateBy(x: (size.width - bounds.width * scale) / 2, y: Self.line / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -bounds.minX, y: -bounds.minY)
            let flame = Path { path in
                path.move(to: CGPoint(x: 11.12, y: 6.6))
                path.addCurve(to: CGPoint(x: 14.11, y: 12.23), control1: CGPoint(x: 11.65, y: 8.36),
                              control2: CGPoint(x: 14.11, y: 9.59))
                path.addCurve(to: CGPoint(x: 11.12, y: 15.4), control1: CGPoint(x: 14.11, y: 14.08),
                              control2: CGPoint(x: 12.79, y: 15.4))
                path.addCurve(to: CGPoint(x: 8.13, y: 12.23), control1: CGPoint(x: 9.45, y: 15.4),
                              control2: CGPoint(x: 8.13, y: 14.08))
                path.addCurve(to: CGPoint(x: 9.54, y: 9.5), control1: CGPoint(x: 8.13, y: 11),
                              control2: CGPoint(x: 8.83, y: 10.12))
                path.addCurve(to: CGPoint(x: 10.68, y: 11.44), control1: CGPoint(x: 9.62, y: 10.47),
                              control2: CGPoint(x: 10.06, y: 11.18))
                path.addCurve(to: CGPoint(x: 11.12, y: 6.6), control1: CGPoint(x: 10.33, y: 9.77),
                              control2: CGPoint(x: 10.59, y: 8.1))
                path.closeSubpath()
            }
            context.stroke(flame, with: .color(ink),
                           style: StrokeStyle(lineWidth: Self.line / scale, lineCap: .round, lineJoin: .round))
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityHidden(true)
    }
}

/// The head's Battery glyph at cap height 9: the battery 6 × 9, or at cap the backup 10 × 9, with its three cells in
/// state 1 and without them in state 2.
struct PublicHeadTodayGlyph: View {
    let capped: Bool
    let cells: Bool
    let ink: Color

    nonisolated static func scale(toFit box: CGRect, in size: CGSize) -> CGFloat? {
        guard size.isDrawableSize, box.isDrawableRect else { return nil }
        let scale = min(size.width / box.width, size.height / box.height)
        return scale.isFinite && scale > 0 ? scale : nil
    }

    var body: some View {
        Canvas { context, size in
            let ink = GraphicsContext.Shading.color(ink)
            func fit(_ box: CGRect) -> Bool {
                guard let scale = Self.scale(toFit: box, in: size) else { return false }
                context.translateBy(x: (size.width - box.width * scale) / 2, y: (size.height - box.height * scale) / 2)
                context.scaleBy(x: scale, y: scale)
                context.translateBy(x: -box.minX, y: -box.minY)
                return true
            }
            func bolt(_ points: [(CGFloat, CGFloat)]) -> Path {
                Path { path in
                    path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
                    path.closeSubpath()
                }
            }
            switch (capped, cells) {
            case (false, _):
                guard fit(CGRect(x: 5, y: 1, width: 14, height: 22)) else { return }
                context.fill(PublicShape.rounded(1).path(in: CGRect(x: 9.5, y: 1, width: 5, height: 3.2)), with: ink)
                context.stroke(PublicShape.rounded(3).path(in: CGRect(x: 6.3, y: 5.3, width: 11.4, height: 16.4)),
                               with: ink, lineWidth: 2.6)
                context.fill(bolt([(13.6, 7.5), (8.9, 14.2), (11.8, 14.2), (10.4, 19.5), (15.1, 12.6), (12.2, 12.6)]), with: ink)
            case (true, true):
                guard fit(CGRect(x: 1.5, y: 2, width: 21, height: 20)) else { return }
                for x in [5.75, 14.25] as [CGFloat] {
                    context.fill(PublicShape.rounded(1).path(in: CGRect(x: x, y: 2, width: 4, height: 3)), with: ink)
                }
                context.stroke(PublicShape.rounded(3.5).path(in: CGRect(x: 2.5, y: 5, width: 19, height: 16)),
                               with: ink, lineWidth: 2)
                for x in [5.25, 7.75, 10.25] as [CGFloat] {
                    context.fill(PublicShape.rounded(0.6).path(in: CGRect(x: x, y: 9, width: 1.5, height: 8)), with: ink)
                }
                context.fill(bolt([(17.8, 8), (13.6, 13.4), (16.1, 13.4), (15, 18), (19, 12.4), (16.5, 12.4)]), with: ink)
            case (true, false):
                guard fit(CGRect(x: 0, y: 0, width: 20, height: 18)) else { return }
                for x in [3.5, 12.5] as [CGFloat] {
                    context.fill(PublicShape.rounded(1).path(in: CGRect(x: x, y: 0, width: 4, height: 2.6)), with: ink)
                }
                context.stroke(PublicShape.rounded(3).path(in: CGRect(x: 1.3, y: 3.6, width: 17.4, height: 13.1)),
                               with: ink, lineWidth: 2.6)
                context.fill(bolt([(11.4, 5.6), (7.2, 11), (10.1, 11), (9, 15.1), (13.2, 9.6), (10.3, 9.6)]), with: ink)
            }
        }
        .frame(width: capped ? 10 : 6, height: 9)
        .accessibilityHidden(true)
    }
}
