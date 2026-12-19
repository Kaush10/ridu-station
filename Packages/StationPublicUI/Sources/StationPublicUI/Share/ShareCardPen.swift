import StationDesignKit
import SwiftUI

nonisolated enum ShareCardInk: Sendable {
    case color(Color)
    /// A gradient across the line box, not the glyphs.
    case gradient(angle: CGFloat, stops: [Gradient.Stop])

    static func hex(_ rgba: UInt32) -> ShareCardInk { .color(Color(rgba: rgba)) }

    static func blend(_ angle: CGFloat, _ stops: [(UInt32, CGFloat)]) -> ShareCardInk {
        .gradient(angle: angle, stops: ShareCardPaint.oklab(stops))
    }
}

nonisolated struct ShareCardGlow: Sendable {
    let color: Color
    let blur: CGFloat
}

/// Draws a card's parts at their places, in the card's own points. The exporter draws a card one band at a time, so
/// every part first checks that it reaches the band.
nonisolated struct ShareCardPen {
    var context: GraphicsContext
    let visible: CGRect
    let artwork: ShareCardArtwork

    func reaches(_ rect: CGRect, by margin: CGFloat = 0) -> Bool {
        rect.insetBy(dx: -margin, dy: -margin).intersects(visible)
    }

    func clipped(to rect: CGRect, radius: CGFloat) -> ShareCardPen {
        var layer = context
        layer.clip(to: PublicShape.rounded(radius).path(in: rect))
        return ShareCardPen(context: layer, visible: visible.intersection(rect), artwork: artwork)
    }

    // MARK: Boxes

    func box(_ rect: CGRect, radius: CGFloat = 0, _ material: ShareCardMaterial) {
        guard reaches(rect, by: material.reach) else { return }
        let shape = PublicShape.rounded(radius)
        let outline = shape.path(in: rect)
        var casting = context
        if material.isTranslucent { casting.clip(to: outline, options: .inverse) }
        PublicDraw.surface(&casting, in: rect, shape: shape, paints: [], shadows: material.shadows.filter { !$0.inset })
        for paint in material.paints { fill(shape, in: rect, with: paint) }
        var bevelled = context
        PublicDraw.surface(&bevelled, in: rect, shape: shape, paints: [], shadows: material.shadows.filter(\.inset))
    }

    func box(_ rect: CGRect, radius: CGFloat = 0, _ rgba: UInt32) {
        box(rect, radius: radius, .flat(rgba))
    }

    private func fill(_ shape: PublicShape, in rect: CGRect, with paint: ShareCardPaint) {
        switch paint {
        case .surface(let paint):
            var layer = context
            PublicDraw.surface(&layer, in: rect, shape: shape, paints: [paint])
        case .radial(let glow):
            let radii = glow.radii(in: rect.size)
            guard radii.width > 0, radii.height > 0 else { return }
            var layer = context
            layer.clip(to: shape.path(in: rect))
            layer.translateBy(x: rect.minX + glow.center.x * rect.width, y: rect.minY + glow.center.y * rect.height)
            layer.scaleBy(x: 1, y: radii.height / radii.width)
            let reach = 2 * max(rect.width, rect.height) * max(1, radii.width / radii.height)
            layer.fill(Path(CGRect(x: -reach, y: -reach, width: 2 * reach, height: 2 * reach)),
                       with: .radialGradient(Gradient(stops: glow.stops), center: .zero, startRadius: 0, endRadius: radii.width))
        }
    }

    /// A pane of glass over `backdrop`, which is drawn again blurred behind it.
    func pane(_ rect: CGRect, radius: CGFloat, _ material: ShareCardMaterial, over backdrop: (ShareCardPen) -> Void) {
        guard reaches(rect, by: material.reach) else { return }
        if reaches(rect) {
            var frosted = context
            frosted.clip(to: PublicShape.rounded(radius).path(in: rect))
            frosted.addFilter(.saturation(1.65))
            frosted.addFilter(.blur(radius: Self.frost))
            let around = rect.insetBy(dx: -3 * Self.frost, dy: -3 * Self.frost)
            frosted.drawLayer { layer in
                layer.clip(to: Path(around))
                backdrop(ShareCardPen(context: layer, visible: around, artwork: artwork))
            }
        }
        box(rect, radius: radius, material)
    }

    private static let frost: CGFloat = 16

    // MARK: Text

    /// Draws one line in the box that starts at `x`, `y`. Text wider than the box shrinks to three quarters, then
    /// loses its end.
    func text(_ string: String, _ style: ShareCardTextStyle, _ ink: ShareCardInk, x: CGFloat, y: CGFloat, width: CGFloat,
              align: TextAlignment = .leading, glow: ShareCardGlow? = nil) {
        let box = CGRect(x: x, y: y, width: width, height: style.lineHeight)
        // Shaping a line costs far more than drawing it, so one that misses the band stops here.
        guard reaches(box, by: (glow?.blur ?? 0) * 1.5) else { return }
        let line = fitted(string, style, width: width)
        let left = switch align {
        case .leading: x
        case .center: x + (width - line.width) / 2
        case .trailing: x + width - line.width
        }
        var inked = context.resolve(line.text)
        switch ink {
        case .color(let color):
            inked.shading = .color(color)
        case .gradient(let angle, let stops):
            let ends = Self.gradientLine(angle: angle, in: box)
            inked.shading = .linearGradient(Gradient(stops: stops), startPoint: ends.start, endPoint: ends.end)
        }
        let top = y + style.baseline - inked.firstBaseline(in: inked.measure(in: Self.unbounded))
        if let glow {
            var halo = context
            halo.addFilter(.shadow(color: glow.color, radius: glow.blur / 2, options: .shadowOnly))
            halo.draw(inked, at: CGPoint(x: left, y: top), anchor: .topLeading)
        }
        context.draw(inked, at: CGPoint(x: left, y: top), anchor: .topLeading)
    }

    private func fitted(_ string: String, _ style: ShareCardTextStyle, width: CGFloat) -> (text: Text, width: CGFloat) {
        let natural = style.width(of: string)
        guard natural > width, width > 0 else { return (style.text(string), natural) }
        let smaller = style.scaled(max(Self.smallestFit, width / natural * 0.995))
        var string = string
        while smaller.width(of: string) > width, string.count > 1 {
            string = String(string.dropLast(string.hasSuffix("…") ? 2 : 1)).trimmingCharacters(in: .whitespaces) + "…"
        }
        return (smaller.text(string), smaller.width(of: string))
    }

    private static let unbounded = CGSize(width: 10_000, height: 1_000)
    private static let smallestFit: CGFloat = 0.75

    static func gradientLine(angle: CGFloat, in rect: CGRect) -> (start: CGPoint, end: CGPoint) {
        let radians = angle * .pi / 180
        let direction = CGPoint(x: sin(radians), y: -cos(radians))
        let half = (abs(rect.width * direction.x) + abs(rect.height * direction.y)) / 2
        return (CGPoint(x: rect.midX - direction.x * half, y: rect.midY - direction.y * half),
                CGPoint(x: rect.midX + direction.x * half, y: rect.midY + direction.y * half))
    }

    // MARK: Headings

    /// Draws a display heading with its line box's top left at `x`, `y`, smaller when it is wider than `width`.
    func heading(_ heading: ShareCardHeading, x: CGFloat, y: CGFloat, width: CGFloat) {
        guard reaches(CGRect(x: x, y: y, width: width, height: heading.lineHeight)),
              let symbol = context.resolveSymbol(id: heading) else { return }
        let scale = min(1, width / max(symbol.size.width, 1))
        let size = CGSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
        // A shrunk name keeps its feet on the same line.
        let place = CGRect(origin: CGPoint(x: x, y: y + (symbol.size.height - size.height) * 0.79), size: size)
        // SwiftUI runs a text gradient down the letters; the cards run it down the whole line.
        context.drawLayer { layer in
            layer.draw(symbol, in: place)
            layer.blendMode = .sourceAtop
            layer.fill(Path(place), with: .linearGradient(Self.poster, startPoint: place.origin,
                                                          endPoint: CGPoint(x: place.minX, y: place.maxY)))
        }
    }

    private static let poster = Gradient(stops: ShareCardPaint.oklab([(0xFFFFFFFF, 0), (0xFFFFFFFF, 0.48), (0xA9AFBAFF, 1)]))

    // MARK: Pictures

    enum Fit {
        case contain
        /// Covers the box, leaving the overflow at this point.
        case cover(UnitPoint)
    }

    /// Draws a picture. False means there is none to come, and its place needs something else.
    @discardableResult
    func picture(_ url: URL?, in rect: CGRect, _ fit: Fit = .contain, radius: CGFloat = 0) -> Bool {
        guard let image = artwork[url] else { return artwork.expects(url) }
        guard reaches(rect) else { return true }
        let source = CGSize(width: image.width, height: image.height)
        let ratios = (rect.width / source.width, rect.height / source.height)
        var layer = context
        let scale: CGFloat, anchor: UnitPoint
        switch fit {
        case .contain: (scale, anchor) = (min(ratios.0, ratios.1), .center)
        case .cover(let point):
            (scale, anchor) = (max(ratios.0, ratios.1), point)
            layer.clip(to: PublicShape.rounded(radius).path(in: rect))
        }
        let size = CGSize(width: source.width * scale, height: source.height * scale)
        let place = CGRect(x: rect.minX + (rect.width - size.width) * anchor.x,
                           y: rect.minY + (rect.height - size.height) * anchor.y, width: size.width, height: size.height)
        layer.draw(Image(decorative: image, scale: 1).interpolation(.high), in: place)
        return true
    }

    /// Draws a picture's shape in one ink.
    func stencil(_ image: CGImage, in rect: CGRect, _ ink: Color) {
        guard reaches(rect) else { return }
        var mark = context.resolve(Image(decorative: image, scale: 1).renderingMode(.template).interpolation(.high))
        mark.shading = .color(ink)
        context.draw(mark, in: rect)
    }

    // MARK: Marks

    func stroke(_ path: Path, _ color: Color, _ style: StrokeStyle) {
        guard reaches(path.boundingRect, by: style.lineWidth) else { return }
        context.stroke(path, with: .color(color), style: style)
    }

    /// A ruler: a mark every 8 points, every fourth one full height.
    func ruler(_ rect: CGRect, _ rgba: UInt32) {
        var marks = Path()
        for index in 0..<Int(rect.width / 8) {
            let x = rect.minX + 1 + CGFloat(index) * 8
            marks.move(to: CGPoint(x: x, y: rect.minY))
            marks.addLine(to: CGPoint(x: x, y: rect.minY + rect.height * (index.isMultiple(of: 4) ? 1 : 0.55)))
        }
        stroke(marks, Color(rgba: rgba), StrokeStyle(lineWidth: 1.5))
    }

    /// Newsprint dots: rows 5 points apart, every other row shifted half a step.
    func halftone(_ rect: CGRect, _ rgba: UInt32, opacity: CGFloat = 0.38) {
        let area = rect.intersection(visible.insetBy(dx: -5, dy: -5))
        guard !area.isNull else { return }
        var rows = Path()
        var index = max(0, Int((area.minY - rect.minY) / 5))
        while true {
            let y = rect.minY + 1 + CGFloat(index) * 5
            guard y <= min(area.maxY, rect.maxY - 1) else { break }
            let x = rect.minX + (index.isMultiple(of: 2) ? 1 : 2.5)
            rows.move(to: CGPoint(x: x, y: y))
            rows.addLine(to: CGPoint(x: x + rect.width - 2, y: y))
            index += 1
        }
        var layer = context
        layer.opacity = opacity
        layer.clip(to: Path(rect))
        layer.stroke(rows, with: .color(Color(rgba: rgba)), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.1, 4.9]))
    }
}
