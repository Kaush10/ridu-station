import StationDesignKit
import SwiftUI

/// The Engagement capsule: the count chip, the track and four checkpoint medallions.
struct TodayEngagementBar: View {
    let display: TodayEngagementDisplay
    let max: Int
    /// Per checkpoint, how many times a rise has reached it. A change pops its medallion.
    let reached: [Int]
    let finishes: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { box in
            let geometry = TodayEngagementGeometry(barWidth: box.size.width)
            ZStack(alignment: .topLeading) {
                Self.capsule.frame(height: 42)
                TodayEngagementChip(count: display.count, max: max, isFull: display.isFull, finishes: finishes)
                    .offset(x: 5, y: 5)
                Group {
                    Self.track
                    TodayEngagementFill(value: display.value, max: max, geometry: geometry)
                    if !reduceMotion {
                        TodayEngagementGloss(progress: display.isFull ? 1 : 0)
                            .animation(PublicMotion.glossSweep, value: display.isFull)
                    }
                }
                .frame(width: geometry.trackLength, height: 8)
                .offset(x: TodayEngagementGeometry.trackStart, y: 15)
                ForEach(1...TodayBoard.Engagement.checkpointCount, id: \.self) { checkpoint in
                    let value = TodayEngagementGeometry.value(ofCheckpoint: checkpoint, max: max)
                    TodayEngagementMedallion(label: "\(value)",
                                             arc: checkpoint == 1 ? display.value / Double(value) : 0,
                                             isLit: display.lit >= checkpoint,
                                             isSquashed: display.squashed == checkpoint,
                                             reached: reached[checkpoint - 1])
                        .position(x: geometry.x(ofCheckpoint: checkpoint), y: 19)
                }
            }
        }
        .frame(height: TodayEngagementRow.height)
    }

    private static let capsule = PublicSurface(
        shape: .capsule,
        paints: [.linear(angle: 180, stops: [.init(color: PublicColor.ground, location: 0),
                                             .init(color: PublicColor.engageGroundBottom, location: 1)])],
        shadows: [.inset(0, 2, 5, 0, 0x000000BF), .inset(0, 0, 0, 1, 0x00000099), .outer(0, 1, 0, 0, 0xFFFFFF12)])

    private static let track = PublicSurface(
        shape: .capsule, paints: [.solid(PublicColor.engageTrack)],
        shadows: [.inset(0, 1, 2, 0, 0x000000FF), .outer(0, 1, 0, 0, 0xFFFFFF0D)])
}

private struct TodayEngagementChip: View {
    let count: Int
    let max: Int
    let isFull: Bool
    let finishes: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 3) {
            TodayEngagementFlame()
                .fill(PublicColor.liveGreen)
                .frame(width: 7.8, height: 10.5)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(verbatim: "\(count)")
                    .fixedPublicFont(.text(15, .bold, tabular: true))
                    .foregroundStyle(isFull ? PublicColor.liveGreen : PublicColor.text)
                    .contentTransition(reduceMotion ? .opacity : .numericText())
                    .animation(PublicMotion.number, value: count)
                    .animation(PublicMotion.headFade, value: isFull)
                Text(verbatim: "/\(max)")
                    .fixedPublicFont(.text(10, .semibold, tabular: true))
                    .foregroundStyle(PublicColor.muted)
            }
        }
        .frame(width: 86, height: 32)
        .background {
            PublicSurface(shape: .capsule,
                          paints: [.linear(angle: 180, stops: [.init(color: PublicColor.slabTop, location: 0),
                                                               .init(color: PublicColor.engageChip, location: 1)])],
                          shadows: [.inset(0, 1, 0, 0, 0xFFFFFF1A), .outer(0, 0, 0, 1, 0x00000080)])
        }
        .publicPop(PublicImpulse.chipPop, trigger: finishes)
    }
}

/// The flame beside the count, drawn on an 8 × 10 grid.
private struct TodayEngagementFlame: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width / 8, y: rect.minY + y * rect.height / 10)
        }
        path.move(to: at(4.3, 0))
        path.addCurve(to: at(7.7, 6.4), control1: at(4.9, 2), control2: at(7.7, 3.4))
        path.addCurve(to: at(4.3, 10), control1: at(7.7, 8.5), control2: at(6.2, 10))
        path.addCurve(to: at(0.9, 6.4), control1: at(2.4, 10), control2: at(0.9, 8.5))
        path.addCurve(to: at(2.5, 3.3), control1: at(0.9, 5), control2: at(1.7, 4))
        path.addCurve(to: at(3.8, 5.5), control1: at(2.6, 4.4), control2: at(3.1, 5.2))
        path.addCurve(to: at(4.3, 0), control1: at(3.4, 3.6), control2: at(3.7, 1.7))
        path.closeSubpath()
        return path
    }
}

/// The chevron fill and its end-cap rim, in the track's own space.
private struct TodayEngagementFill: View, Animatable {
    var value: Double
    let max: Int
    let geometry: TodayEngagementGeometry

    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        let width = geometry.fillWidth(value, max: max)
        let showsRim = geometry.showsRim(value, max: max)
        Canvas { context, size in
            guard width > 0 else { return }
            let fill = CGRect(x: 0, y: 0, width: width, height: size.height)
            var layer = context
            layer.clip(to: PublicShape.capsule.path(in: fill))
            layer.fill(Path(fill), with: .color(PublicColor.lampGreen))
            layer.fill(Self.chevrons(through: size.width), with: .color(PublicColor.liveGreen))
            guard showsRim else { return }
            context.fill(Self.rim.offsetBy(dx: width - 4, dy: 0), with: .color(PublicColor.engageRim))
        }
    }

    private static func chevrons(through length: CGFloat) -> Path {
        var path = Path()
        for x in stride(from: -14, through: length + 14, by: 7) {
            path.addLines([CGPoint(x: x, y: 0), CGPoint(x: x + 2.6, y: 0), CGPoint(x: x + 6.6, y: 4),
                           CGPoint(x: x + 2.6, y: 8), CGPoint(x: x, y: 8), CGPoint(x: x + 4, y: 4)])
            path.closeSubpath()
        }
        return path
    }

    /// A crescent inside the fill's round end, 1.2 pt at the tip: the cap's half circle, less the same arc narrowed to
    /// 2.8 pt about the cap's centre.
    private static let rim: Path = {
        var path = Path()
        let center = CGPoint(x: 0, y: 4)
        path.addArc(center: center, radius: 4, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        path.addArc(center: center, radius: 4, startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: true,
                    transform: CGAffineTransform(scaleX: 0.7, y: 1))
        path.closeSubpath()
        return path
    }()
}

/// One slanted band of light crossing the full fill.
private struct TodayEngagementGloss: View, Animatable {
    var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, size in
            guard progress > 0, progress < 1 else { return }
            let x = -16 + (size.width + 32) * progress
            let lean = (size.height / 2 + 2) * tan(20 * .pi / 180)
            var band = Path()
            band.addLines([CGPoint(x: x + lean, y: -2), CGPoint(x: x + 9 + lean, y: -2),
                           CGPoint(x: x + 9 - lean, y: size.height + 2), CGPoint(x: x - lean, y: size.height + 2)])
            band.closeSubpath()
            context.clip(to: PublicShape.capsule.path(in: CGRect(origin: .zero, size: size)))
            context.fill(band, with: .color(PublicColor.white.opacity(0.5)))
        }
    }
}
