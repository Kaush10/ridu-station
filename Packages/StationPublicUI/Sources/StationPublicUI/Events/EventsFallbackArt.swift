import StationDesignKit
import SwiftUI

/// True while an event's artwork has nothing to show: no URL, still loading, or failed.
struct EventsArtMissing: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = nextValue() || value }
}

struct EventsArtMissingMarker: View {
    var body: some View {
        Color.clear.preference(key: EventsArtMissing.self, value: true)
    }
}

/// The station's calibration ident, shown on an event's screen when there is no artwork. It never reads as an error:
/// the station is on air, the picture is not. Small wells keep only the ring and its colour strips.
struct EventsFallbackArt: View {
    private static let smallestCard: CGFloat = 72

    var body: some View {
        GeometryReader { box in
            let size = box.size
            if min(size.width, size.height) < Self.smallestCard {
                Canvas { context, size in EventsIdentDrawing.drawMark(in: context, size: size) }
            } else {
                let wordmark = EventsIdentDrawing.wordmarkHeight(size)
                Canvas { context, size in EventsIdentDrawing.drawCard(in: context, size: size) }
                    .overlay {
                        BrushWordmark(.riduStation)
                            .fixedSize()
                            .scaleEffect(wordmark / BrushWordmark.height)
                    }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private enum EventsIdentDrawing {
    private static let inks = [PublicColor.a1Amber, PublicColor.a1Green, PublicColor.a1Cobalt, PublicColor.a1Crimson]
    private static let ground = Gradient(colors: [PublicColor.slabTop, PublicColor.recess])
    private static let dial = Gradient(colors: [PublicColor.machined, PublicColor.bezel])
    private static let plate = Gradient(colors: [PublicColor.dimMetal, PublicColor.inactiveMetal])

    /// Sets the wordmark across about two thirds of the card, and stops growing on wide iPad posters.
    static func wordmarkHeight(_ size: CGSize) -> CGFloat {
        min(size.width * 0.099, BrushWordmark.height * 1.15)
    }

    static func drawMark(in context: GraphicsContext, size: CGSize) {
        let side = min(size.width, size.height)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = side * 0.36
        fill(CGRect(origin: .zero, size: size), with: ground, in: context)
        drawDial(center: center, radius: radius, in: context)
        drawStrips(top: center.y - side * 0.15, pitch: side * 0.075, gap: 0.8, opacity: 0.72,
                   within: circle(center, radius - 3), in: context)
    }

    static func drawCard(in context: GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = min(size.height, size.width * 0.64) * 0.385
        let plateHeight = wordmarkHeight(size) * 1.6
        let plateRect = CGRect(x: 0, y: center.y - plateHeight / 2, width: size.width, height: plateHeight)
        let face = circle(center, radius * 0.8)

        fill(CGRect(origin: .zero, size: size), with: ground, in: context)
        drawEdgeScale(width: size.width, in: context)
        for reach in [1.36, 1.78] as [CGFloat] {
            context.stroke(circle(center, radius * reach), with: .color(PublicColor.white.opacity(0.07)), lineWidth: 1)
        }
        drawDial(center: center, radius: radius, in: context)
        context.stroke(circle(center, radius * 0.86), with: .color(PublicColor.white.opacity(0.12)), lineWidth: 1)
        drawDialScale(center: center, radius: radius, in: context)

        let pitch = radius * 0.062
        drawStrips(top: plateRect.minY - radius * 0.1 - pitch * 4, pitch: pitch, gap: pitch * 0.28, opacity: 0.62,
                   within: face, in: context)
        drawGrating(CGRect(x: center.x - radius * 0.8, y: plateRect.maxY + radius * 0.1,
                           width: radius * 1.6, height: radius * 0.2), within: face, in: context)
        drawPlate(plateRect, in: context)
    }

    private static func drawDial(center: CGPoint, radius: CGFloat, in context: GraphicsContext) {
        let disc = circle(center, radius)
        context.fill(disc, with: .linearGradient(dial, startPoint: CGPoint(x: center.x, y: center.y - radius),
                                                 endPoint: CGPoint(x: center.x, y: center.y + radius)))
        context.stroke(disc, with: .color(PublicColor.white.opacity(0.28)), lineWidth: 1)
    }

    /// The fine hashes around the dial, with every fifth one longer.
    private static func drawDialScale(center: CGPoint, radius: CGFloat, in context: GraphicsContext) {
        let count = radius < 56 ? 60 : 120
        var fine = Path()
        var major = Path()
        for tick in 0..<count {
            let angle = Double(tick) / Double(count) * 2 * .pi
            let direction = CGPoint(x: cos(angle), y: sin(angle))
            let isMajor = tick.isMultiple(of: 5)
            let inner = radius * (isMajor ? 0.86 : 0.89)
            let outer = radius * 0.955
            var hash = Path()
            hash.move(to: CGPoint(x: center.x + direction.x * inner, y: center.y + direction.y * inner))
            hash.addLine(to: CGPoint(x: center.x + direction.x * outer, y: center.y + direction.y * outer))
            if isMajor { major.addPath(hash) } else { fine.addPath(hash) }
        }
        context.stroke(fine, with: .color(PublicColor.white.opacity(0.2)), lineWidth: 0.7)
        context.stroke(major, with: .color(PublicColor.white.opacity(0.42)), lineWidth: 0.7)
    }

    /// The ruled scale along the top edge, counted out from the centre so both ends match.
    private static func drawEdgeScale(width: CGFloat, in context: GraphicsContext) {
        let pitch: CGFloat = 6
        let reach = Int(width / 2 / pitch)
        var scale = Path()
        for tick in -reach...reach {
            let x = width / 2 + CGFloat(tick) * pitch
            scale.move(to: CGPoint(x: x, y: 0))
            scale.addLine(to: CGPoint(x: x, y: tick.isMultiple(of: 5) ? 7 : 3.5))
        }
        context.stroke(scale, with: .color(PublicColor.white.opacity(0.16)), lineWidth: 0.7)
    }

    private static func drawStrips(top: CGFloat, pitch: CGFloat, gap: CGFloat, opacity: Double,
                                   within face: Path, in context: GraphicsContext) {
        var window = context
        window.clip(to: face)
        let span = face.boundingRect
        for (row, ink) in inks.enumerated() {
            let strip = CGRect(x: span.minX, y: top + CGFloat(row) * pitch, width: span.width, height: pitch - gap)
            window.fill(Path(strip), with: .color(ink.opacity(opacity)))
        }
    }

    /// A resolution grating: bars that widen from left to right.
    private static func drawGrating(_ rect: CGRect, within face: Path, in context: GraphicsContext) {
        var bars = Path()
        var x = rect.minX
        var pitch: CGFloat = 1.6
        while x < rect.maxX {
            bars.addRect(CGRect(x: x, y: rect.minY, width: pitch / 2, height: rect.height))
            x += pitch
            pitch *= 1.035
        }
        var window = context
        window.clip(to: face)
        window.fill(bars, with: .color(PublicColor.white.opacity(0.26)))
    }

    /// The wordmark is a dark engraving, so it sits on the ident's lightest metal.
    private static func drawPlate(_ rect: CGRect, in context: GraphicsContext) {
        fill(rect, with: plate, in: context)
        context.fill(Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 1)),
                     with: .color(PublicColor.white.opacity(0.28)))
        context.fill(Path(CGRect(x: rect.minX, y: rect.maxY - 1, width: rect.width, height: 1)),
                     with: .color(PublicColor.black.opacity(0.5)))
    }

    private static func fill(_ rect: CGRect, with gradient: Gradient, in context: GraphicsContext) {
        context.fill(Path(rect), with: .linearGradient(gradient, startPoint: CGPoint(x: rect.midX, y: rect.minY),
                                                       endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
    }

    private static func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }
}
