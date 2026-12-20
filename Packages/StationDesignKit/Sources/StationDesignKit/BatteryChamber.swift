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
            self.secondsSinceFull = secondsSinceFull.isFinite ? max(0, secondsSinceFull) : 0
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

/// The head LCD's four chambers.
struct BatteryChamberStrip: View {
    let reading: BatteryChamberReading?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        BatteryChamberTrack(value: Double(reading?.value ?? 0), palette: reading?.state.palette)
            .frame(height: 9)
            .animation(PublicMotion.unlessReduced(PublicMotion.chamberFill, reduceMotion), value: reading?.value)
            .accessibilityHidden(true)
    }
}

private struct BatteryChamberTrack: View, Animatable {
    var value: Double
    let palette: BatteryChamberPalette?

    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Canvas { context, size in
            guard size.isDrawableSize else { return }
            let count = CGFloat(BatteryChamberReading.chamberCount)
            let gap: CGFloat = 2
            let width = (size.width - gap * (count - 1)) / count
            guard width > 0 else { return }
            let chamber = PublicShape.rounded(2)
            var filled = Path()
            var edges = Path()
            for (index, ceiling) in BatteryChamberReading.ceilings.enumerated() {
                let track = CGRect(x: CGFloat(index) * (width + gap), y: 0, width: width, height: size.height)
                context.fill(chamber.path(in: track), with: .color(palette?.track ?? PublicColor.lampOff))
                guard palette != nil else { continue }
                let fraction = BatteryChamberReading.fill(value, upTo: ceiling)
                var fill = track
                fill.size.width *= fraction
                guard fill.width > 0 else { continue }

                filled.addPath(chamber.path(in: fill))
                if fraction < 1 {
                    let edge = CGRect(x: max(fill.minX, fill.maxX - 1), y: fill.minY, width: 1, height: fill.height)
                    edges.addRect(edge)
                }
            }
            guard let palette, !filled.isEmpty else { return }
            var lit = context
            lit.addFilter(.shadow(color: palette.ink.opacity(0.4), radius: 2))
            lit.fill(filled, with: .linearGradient(Gradient(colors: palette.fill.reversed()), startPoint: .zero,
                                                   endPoint: CGPoint(x: 0, y: size.height)))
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
        self.size = size.isFinite ? max(0, size) : 0
        self.ink = ink ?? state?.ink ?? PublicColor.muted
    }

    static func scale(in size: CGSize) -> CGSize? {
        guard size.isDrawableSize else { return nil }
        let scale = CGSize(width: size.width / 24, height: size.height / 24)
        return scale.isDrawableSize ? scale : nil
    }

    public var body: some View {
        let backup = state?.isCapped == true
        Canvas { context, size in
            guard let scale = Self.scale(in: size) else { return }
            context.scaleBy(x: scale.width, y: scale.height)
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
