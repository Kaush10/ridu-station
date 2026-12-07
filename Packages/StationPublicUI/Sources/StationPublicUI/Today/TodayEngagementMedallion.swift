import StationDesignKit
import SwiftUI

/// One checkpoint: a flame in a ring that becomes a check on a green disc, with its value cut into its foot.
struct TodayEngagementMedallion: View {
    let label: String
    /// How far the fill is toward the first checkpoint, 1 on arrival. Zero for the other three.
    let arc: Double
    let isLit: Bool
    let isSquashed: Bool
    let reached: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Kick {
        var pop = 0.0
        var hop = 0.0
    }

    var body: some View {
        let lit: Double = isLit ? 1 : 0
        let still = reduceMotion
        // `publicPop` and `publicHop` would move the knockout with the disc, so the canvas takes the same impulses.
        KeyframeAnimator(initialValue: Kick(), trigger: reached) { kick in
            TodayEngagementFace(label: label, arc: arc, pop: kick.pop, hop: kick.hop, reduceMotion: still)
        } keyframes: { _ in
            KeyframeTrack(\.pop) {
                // The disc pops 20 ms after contact, once the check has started.
                LinearKeyframe(0, duration: 0.02)
                SpringKeyframe(0, spring: PublicImpulse.medalPop.spring,
                               startVelocity: still ? 0 : PublicImpulse.medalPop.startVelocity)
            }
            KeyframeTrack(\.hop) {
                SpringKeyframe(0, spring: PublicImpulse.labelHop.spring,
                               startVelocity: still ? 0 : PublicImpulse.labelHop.startVelocity)
            }
        }
        .engagementPose(\.morph, lit, PublicMotion.checkMorph)
        .engagementPose(\.bloom, lit, PublicMotion.medalBloom)
        .engagementPose(\.spread, lit, PublicMotion.ringSpread)
        .engagementPose(\.tint, lit, still ? PublicMotion.engageReducedCrossfade : PublicMotion.light)
        .engagementPose(\.squash, isSquashed ? 1 : 0, PublicMotion.flameSquash)
        .frame(width: 40, height: 40)
    }
}

/// Where each part of a medallion is on its way from open (0) to reached (1). Each moves on its own curve.
private nonisolated struct TodayEngagementPose: Equatable {
    var morph = 0.0
    var bloom = 0.0
    var spread = 0.0
    /// The label turning white and the open ring leaving. Under Reduce Motion, the whole crossfade.
    var tint = 0.0
    var squash = 0.0
}

private extension EnvironmentValues {
    @Entry var todayEngagementPose = TodayEngagementPose()
}

private struct TodayEngagementTween: ViewModifier, Animatable {
    let part: WritableKeyPath<TodayEngagementPose, Double> & Sendable
    var value: Double

    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    func body(content: Content) -> some View {
        content.transformEnvironment(\.todayEngagementPose) { $0[keyPath: part] = value }
    }
}

private extension View {
    func engagementPose(_ part: WritableKeyPath<TodayEngagementPose, Double> & Sendable, _ value: Double,
                        _ animation: Animation) -> some View {
        modifier(TodayEngagementTween(part: part, value: value)).animation(animation, value: value)
    }
}

private struct TodayEngagementFace: View, Animatable {
    let label: String
    var arc: Double
    let pop: Double
    let hop: Double
    let reduceMotion: Bool
    @Environment(\.todayEngagementPose) private var pose
    @Environment(\.stationTypography) private var typography

    nonisolated var animatableData: Double {
        get { arc }
        set { arc = newValue }
    }

    var body: some View {
        let pose = pose, arc = min(1, max(0, arc)), pop = pop, hop = hop, still = reduceMotion
        let text = Text(verbatim: label).font(typography.font(.text(11, .black, tabular: true))).tracking(-0.44)
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            // The value's 13 pt line box starts at y 23.4 of the bar, so its centre is 10.9 under the medallion's.
            let labelAt = CGPoint(x: center.x, y: center.y + 10.9 - hop)
            context.drawLayer { layer in
                var medal = layer
                medal.translateBy(x: center.x, y: center.y)
                medal.scaleBy(x: 1 + pop, y: 1 + pop)
                Self.drawMedal(&medal, pose: pose, arc: arc, reduceMotion: still)

                // Erase 2 pt around the value, so the capsule shows between it and the disc.
                var knockout = layer
                knockout.blendMode = .destinationOut
                let hole = knockout.resolve(text.foregroundStyle(PublicColor.black))
                for step in 0..<16 {
                    let angle = Double(step) * .pi / 8
                    knockout.draw(hole, at: CGPoint(x: labelAt.x + 2 * cos(angle), y: labelAt.y + 2 * sin(angle)))
                }
            }
            context.draw(text.foregroundStyle(PublicColor.muted.mix(with: PublicColor.text, by: pose.tint)),
                         at: labelAt)
        }
    }

    /// Draws about the origin.
    private static func drawMedal(_ context: inout GraphicsContext, pose: TodayEngagementPose, arc: Double,
                                  reduceMotion: Bool) {
        func circle(_ radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius))
        }
        if !reduceMotion, pose.spread > 0, pose.spread < 1 {
            context.stroke(circle(11 + 7 * pose.spread),
                           with: .color(PublicColor.liveGreen.opacity(0.55 * (1 - pose.spread))), lineWidth: 1)
        }
        context.fill(circle(11), with: .color(PublicColor.ground))
        context.fill(circle(9), with: .color(PublicColor.engageMedallion))

        var open = context
        open.opacity = 1 - pose.tint
        open.stroke(circle(8.25), with: .color(PublicColor.engageMedallionRing), lineWidth: 1.5)
        if arc > 0 {
            var sweep = Path()
            sweep.addArc(center: .zero, radius: 8.25, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * arc),
                         clockwise: false)
            open.stroke(sweep, with: .color(PublicColor.liveGreen), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }

        let radius = reduceMotion ? 9 : max(0, 9 * pose.bloom)
        var disc = context
        disc.opacity = reduceMotion ? pose.tint : 1
        if radius > 0 {
            disc.fill(circle(radius), with: .linearGradient(
                Gradient(colors: [PublicColor.liveGreen, PublicColor.lampGreen]),
                startPoint: CGPoint(x: 0, y: -radius), endPoint: CGPoint(x: 0, y: radius)))
            var rim = disc
            rim.opacity *= min(1, radius / 9)
            rim.stroke(circle(7.4), with: .color(PublicColor.checkInCheckInk.opacity(0.3)), lineWidth: 1)
        }

        // The first flame turns green as soon as its arc starts.
        let flame = PublicColor.faint.mix(with: PublicColor.liveGreen, by: min(1, arc / 0.06))
        if reduceMotion {
            var before = context
            before.opacity = 1 - pose.tint
            before.fill(TodayEngagementGlyph.path(0), with: .color(flame))
            var after = context
            after.opacity = pose.tint
            after.fill(TodayEngagementGlyph.path(1), with: .color(PublicColor.checkInCheckInk))
            return
        }
        let morph = min(1.15, pose.morph)
        let ink = flame.mix(with: PublicColor.checkInCheckInk, by: min(1, max(0, (morph - 0.15) / 0.45)))
        // Squashed from its base, with a 12° twist that unwinds as it turns into the check.
        let squash = CGAffineTransform(translationX: 0, y: -4.4)
            .concatenating(CGAffineTransform(scaleX: 1 + 0.1 * pose.squash, y: 1 - 0.2 * pose.squash))
            .concatenating(CGAffineTransform(translationX: 0, y: 4.4))
        let twist = CGAffineTransform(rotationAngle: morph > 0.001 ? -12 * (1 - morph) * .pi / 180 : 0)
        context.fill(TodayEngagementGlyph.path(morph).applying(squash.concatenating(twist)), with: .color(ink))
    }
}

/// The flame (0) morphing into the check (1), both outlines resampled to the same 96 points. Drawn on the medallion's
/// 22 pt grid, about its centre.
private nonisolated enum TodayEngagementGlyph {
    static func path(_ progress: Double) -> Path {
        var path = Path()
        guard progress > 0 else { return flame }
        path.addLines(zip(flamePoints, checkPoints).map { from, to in
            CGPoint(x: from.x + (to.x - from.x) * progress, y: from.y + (to.y - from.y) * progress)
        })
        path.closeSubpath()
        return path
    }

    private static func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x - 11, y: y - 11) }

    private static let flameStart = point(11.12, 6.6)
    private static let flameCurves: [(CGPoint, CGPoint, CGPoint)] = [
        (point(11.65, 8.36), point(14.11, 9.59), point(14.11, 12.23)),
        (point(14.11, 14.08), point(12.79, 15.4), point(11.12, 15.4)),
        (point(9.45, 15.4), point(8.13, 14.08), point(8.13, 12.23)),
        (point(8.13, 11), point(8.83, 10.12), point(9.54, 9.5)),
        (point(9.62, 10.47), point(10.06, 11.18), point(10.68, 11.44)),
        (point(10.33, 9.77), point(10.59, 8.1), point(11.12, 6.6)),
    ]

    private static let flame: Path = {
        var path = Path()
        path.move(to: flameStart)
        for (first, second, end) in flameCurves { path.addCurve(to: end, control1: first, control2: second) }
        path.closeSubpath()
        return path
    }()

    private static let flamePoints: [CGPoint] = {
        var outline = [flameStart]
        for (first, second, end) in flameCurves {
            let start = outline[outline.count - 1]
            for step in 1...24 {
                let t = CGFloat(step) / 24, u = 1 - t
                let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                outline.append(CGPoint(x: a * start.x + b * first.x + c * second.x + d * end.x,
                                       y: a * start.y + b * first.y + c * second.y + d * end.y))
            }
        }
        return resampled(outline)
    }()

    /// The 2.3 pt round-capped check as an outline, wound and started to travel the least from the flame.
    private static let checkPoints: [CGPoint] = {
        var stroke = Path()
        stroke.addLines([point(7.1, 11.2), point(9.9, 13.9), point(15.1, 8.3)])
        var outline: [CGPoint] = []
        stroke.strokedPath(StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))
            .cgPath.normalized(using: .winding).flattened(threshold: 0.01).applyWithBlock { element in
                switch element.pointee.type {
                case .moveToPoint, .addLineToPoint: outline.append(element.pointee.points[0])
                default: break
                }
            }
        var points = resampled(outline)
        if area(points).sign != area(flamePoints).sign { points.reverse() }
        func travel(_ offset: Int) -> CGFloat {
            flamePoints.indices.reduce(0) { sum, index in
                let from = flamePoints[index], to = points[(index + offset) % points.count]
                return sum + (from.x - to.x) * (from.x - to.x) + (from.y - to.y) * (from.y - to.y)
            }
        }
        let best = points.indices.min { travel($0) < travel($1) } ?? 0
        return points.indices.map { points[($0 + best) % points.count] }
    }()

    /// `count` points spaced evenly around a closed outline, starting at its first.
    private static func resampled(_ outline: [CGPoint], count: Int = 96) -> [CGPoint] {
        let edges = outline.indices.map { (outline[$0], outline[($0 + 1) % outline.count]) }
        let lengths = edges.map { hypot($0.1.x - $0.0.x, $0.1.y - $0.0.y) }
        let spacing = lengths.reduce(0, +) / CGFloat(count)
        var points: [CGPoint] = []
        var edge = 0
        var before: CGFloat = 0
        for index in 0..<count {
            let at = CGFloat(index) * spacing
            while edge < edges.count - 1, before + lengths[edge] < at {
                before += lengths[edge]
                edge += 1
            }
            let (from, to) = edges[edge]
            let t = lengths[edge] > 0 ? (at - before) / lengths[edge] : 0
            points.append(CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
        }
        return points
    }

    private static func area(_ points: [CGPoint]) -> CGFloat {
        points.indices.reduce(0) { sum, index in
            let a = points[index], b = points[(index + 1) % points.count]
            return sum + a.x * b.y - b.x * a.y
        }
    }
}
