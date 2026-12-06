import Foundation
import SwiftUI

nonisolated public struct BatteryChamberReading: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        case green, amber, cobalt, crimson

        public var isCapped: Bool { self == .cobalt || self == .crimson }
        public var ink: Color { palette.ink }
    }

    public struct Backup: Hashable, Sendable {
        public let secondsSinceFull: TimeInterval
        public let gainedSinceCap: Int

        public init(secondsSinceFull: TimeInterval, gainedSinceCap: Int) {
            self.secondsSinceFull = max(0, secondsSinceFull)
            self.gainedSinceCap = min(max(0, gainedSinceCap), Self.capacity)
        }

        public static let capacity = 2_400
    }

    public static let pointsPerRun = 60
    public static let chamberCount = 4
    public static let ceilings = (1...chamberCount).map { $0 * pointsPerRun }
    public static let capacity = chamberCount * pointsPerRun

    public let value: Int
    public let state: State
    public let backup: Backup?
    public var runsReady: Int { value / Self.pointsPerRun }

    public init(charging value: Int, secondsToFull: TimeInterval) {
        self.value = min(max(0, value), Self.capacity - 1)
        state = secondsToFull < 4 * 3600 ? .amber : .green
        backup = nil
    }

    public init(cappedWith backup: Backup?) {
        value = Self.capacity
        state = (backup?.secondsSinceFull ?? 0) > 48 * 3600 ? .crimson : .cobalt
        self.backup = backup
    }

    public func fill(upTo ceiling: Int) -> Double {
        Self.fill(Double(value), upTo: ceiling)
    }

    fileprivate static func fill(_ value: Double, upTo ceiling: Int) -> Double {
        min(max(1 + (value - Double(ceiling)) / Double(pointsPerRun), 0), 1)
    }

    var accessibilityValue: String { "\(value) of \(Self.capacity)" }
}

nonisolated extension BatteryChamberReading.State {
    var palette: BatteryChamberPalette {
        switch self {
        case .green:
            .init(ink: PublicColor.lcdInk, fill: PublicColor.sidebarGreenTrack,
                  track: PublicColor.batteryGreenTrack, edge: PublicColor.batteryGreenEdge)
        case .amber:
            .init(ink: PublicColor.sidebarAmber, fill: PublicColor.sidebarAmberTrack,
                  track: PublicColor.batteryAmberTrack, edge: PublicColor.batteryAmberEdge)
        case .cobalt:
            .init(ink: PublicColor.sidebarCobalt, fill: PublicColor.sidebarCobaltTrack,
                  track: PublicColor.batteryCobaltTrack, edge: PublicColor.batteryCobaltEdge)
        case .crimson:
            .init(ink: PublicColor.sidebarCrimson, fill: PublicColor.sidebarCrimsonTrack,
                  track: PublicColor.batteryCrimsonTrack, edge: PublicColor.batteryCrimsonEdge)
        }
    }
}

nonisolated struct BatteryChamberPalette: Sendable {
    let ink: Color
    let fill: [Color]
    let track: Color
    let edge: Color
}

public struct BatteryChamberGauge: View {
    private let reading: BatteryChamberReading?

    public init(_ reading: BatteryChamberReading?) {
        self.reading = reading
    }

    public var body: some View {
        VStack(spacing: 4) {
            BatteryChamberStrip(reading: reading, style: .drawer)
                .padding(6)
                .publicSurface(.instrumentWell(radius: 10))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Battery")
                .accessibilityValue(reading?.accessibilityValue ?? "Unavailable")
            HStack(spacing: BatteryChamberStrip.Style.drawer.gap) {
                ForEach(BatteryChamberReading.ceilings, id: \.self) { ceiling in
                    Text(ceiling, format: .number)
                        .publicText(PublicTextStyle(10, .medium, tabular: true, color: PublicColor.muted))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .padding(.horizontal, 6)
            .accessibilityHidden(true)
            if let reading, reading.state.isCapped {
                backupRail(reading)
            }
        }
    }

    private func backupRail(_ reading: BatteryChamberReading) -> some View {
        let estimate = reading.backup
        let rate: String = if estimate?.gainedSinceCap == BatteryChamberReading.Backup.capacity {
            "Max"
        } else {
            reading.state == .crimson ? "3× slower" : "1/18m"
        }
        return HStack(spacing: 6) {
            Text("Backup").publicText(PublicTextStyle(13, .medium, color: PublicColor.muted))
            if let estimate {
                Text("+\(estimate.gainedSinceCap.formatted())")
                    .publicText(PublicTextStyle(15, .semibold, tabular: true))
                Text("est.")
                    .publicText(PublicTextStyle(10, .medium, color: PublicColor.detail))
                    .padding(.horizontal, 4)
                    .publicSurface(PublicSurface(shape: .rounded(3), paints: [.solid(PublicColor.hairline)]))
            } else {
                Text("Filling").publicText(PublicTextStyle(13, .medium, color: PublicColor.detail))
            }
            Canvas { context, size in
                let line = Path { path in
                    path.move(to: CGPoint(x: 0, y: size.height / 2))
                    path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                }
                context.stroke(line, with: .color(reading.state.palette.ink.opacity(0.65)),
                               style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 3]))
            }
            .frame(minWidth: 12, maxWidth: .infinity)
            .frame(height: 2)
            .accessibilityHidden(true)
            Text(rate).publicText(PublicTextStyle(11, .medium, tabular: true, color: PublicColor.muted))
        }
        .accessibilityElement(children: .combine)
    }
}

public struct BatteryChamberRunBar: View {
    private let reading: BatteryChamberReading?

    public init(_ reading: BatteryChamberReading?) {
        self.reading = reading
    }

    public var body: some View {
        BatteryChamberStrip(reading: reading, style: .bay)
    }
}

struct BatteryChamberStrip: View {
    enum Style {
        case drawer, bay, lcd

        var gap: CGFloat { self == .lcd ? 2 : 6 }
        var height: CGFloat {
            switch self {
            case .drawer: 16
            case .bay: 14
            case .lcd: 9
            }
        }
        var inset: CGFloat { self == .lcd ? 0 : 2 }
        var radius: CGFloat { self == .lcd ? 2 : 4 }
    }

    let reading: BatteryChamberReading?
    let style: Style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        BatteryChamberTrack(value: Double(reading?.value ?? 0), palette: reading?.state.palette, style: style)
            .frame(height: style.height)
            .animation(PublicMotion.unlessReduced(PublicMotion.chamberFill, reduceMotion), value: reading?.value)
            .accessibilityHidden(true)
    }
}

private struct BatteryChamberTrack: View, Animatable {
    var value: Double
    let palette: BatteryChamberPalette?
    let style: BatteryChamberStrip.Style

    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let count = CGFloat(BatteryChamberReading.chamberCount)
            let width = (size.width - style.gap * (count - 1)) / count
            guard width > 2 * style.inset else { return }
            let trackShape = PublicShape.rounded(style.radius)
            let fillShape = PublicShape.rounded(style.radius - style.inset)
            var filled = Path()
            var edges = Path()
            for (index, ceiling) in BatteryChamberReading.ceilings.enumerated() {
                let track = CGRect(x: CGFloat(index) * (width + style.gap), y: 0, width: width, height: size.height)
                context.fill(trackShape.path(in: track), with: .color(palette?.track ?? PublicColor.lampOff))
                guard palette != nil else { continue }
                let fraction = BatteryChamberReading.fill(value, upTo: ceiling)
                var fill = track.insetBy(dx: style.inset, dy: style.inset)
                fill.size.width *= fraction
                guard fill.width > 0 else { continue }

                filled.addPath(fillShape.path(in: fill))
                if fraction < 1 {
                    let edge = CGRect(x: max(fill.minX, fill.maxX - 1), y: fill.minY, width: 1, height: fill.height)
                    edges.addRect(edge)
                }
            }
            guard let palette, !filled.isEmpty else { return }
            let top = CGPoint(x: 0, y: style.inset)
            let bottom = CGPoint(x: 0, y: size.height - style.inset)
            var lit = context
            lit.addFilter(.shadow(color: palette.ink.opacity(0.4), radius: style == .drawer ? 3 : 2))
            lit.fill(filled, with: .linearGradient(Gradient(colors: palette.fill.reversed()), startPoint: top, endPoint: bottom))
            if !edges.isEmpty {
                var edgeContext = context
                edgeContext.clip(to: filled)
                edgeContext.addFilter(.shadow(color: palette.ink.opacity(0.8), radius: 2.5))
                edgeContext.fill(edges, with: .color(palette.edge))
            }
        }
    }
}

public struct BatteryChamberGlyph: View {
    private let state: BatteryChamberReading.State?
    private let size: CGFloat
    private let ink: Color

    public init(_ state: BatteryChamberReading.State?, size: CGFloat = 18, ink: Color? = nil) {
        self.state = state
        self.size = size
        self.ink = ink ?? state?.ink ?? PublicColor.muted
    }

    public var body: some View {
        let backup = state?.isCapped == true
        Canvas { context, size in
            context.scaleBy(x: size.width / 24, y: size.height / 24)
            let box = backup ? CGRect(x: 2.5, y: 5, width: 19, height: 16) : CGRect(x: 6, y: 5, width: 12, height: 17)
            context.stroke(PublicShape.rounded(3.5).path(in: box), with: .color(ink), lineWidth: 2)

            let terminals: [CGFloat] = backup ? [5.75, 14.25] : [9.5]
            for x in terminals {
                let nub = CGRect(x: x, y: 2, width: backup ? 4 : 5, height: 3)
                context.fill(PublicShape.rounded(1).path(in: nub), with: .color(ink))
            }
            if backup {
                for x in [5.25, 7.75, 10.25] {
                    let cell = CGRect(x: x, y: 9, width: 1.5, height: 8)
                    context.fill(PublicShape.rounded(0.6).path(in: cell), with: .color(ink))
                }
            }
            let points: [(CGFloat, CGFloat)] = backup
                ? [(17.8, 8), (13.6, 13.4), (16.1, 13.4), (15, 18), (19, 12.4), (16.5, 12.4)]
                : [(13.6, 7.5), (8.9, 14.2), (11.8, 14.2), (10.4, 19.5), (15.1, 12.6), (12.2, 12.6)]
            let bolt = Path { path in
                path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
                path.closeSubpath()
            }
            context.fill(bolt, with: .color(ink))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
