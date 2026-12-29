import SwiftUI

/// The outline of a surface. CSS corners are circular arcs.
nonisolated public enum PublicShape: Hashable, Sendable {
    /// One radius on every corner, clamped to half the short side (so 999 is a capsule).
    case rounded(CGFloat)
    case continuous(CGFloat)
    /// Top-left, top-right, bottom-right, bottom-left.
    case corners(CGFloat, CGFloat, CGFloat, CGFloat)

    public static let capsule = PublicShape.rounded(999)

    /// The outline in `rect`, grown by `grow` points on every side as a CSS spread grows it.
    public func path(in rect: CGRect, grow: CGFloat = 0) -> Path {
        guard !rect.isNull, !rect.isInfinite,
              rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.size.width.isFinite, rect.size.height.isFinite,
              rect.size.width > 0, rect.size.height > 0,
              grow.isFinite
        else { return Path() }
        let box = rect.insetBy(dx: -grow, dy: -grow)
        guard !box.isNull, !box.isInfinite,
              box.origin.x.isFinite, box.origin.y.isFinite,
              box.size.width.isFinite, box.size.height.isFinite,
              box.size.width > 0, box.size.height > 0
        else { return Path() }
        let limit = min(box.width, box.height) / 2
        func fit(_ radius: CGFloat) -> CGFloat {
            guard radius.isFinite else { return radius == .infinity ? limit : 0 }
            return radius <= 0 ? 0 : min(max(0, radius + grow), limit)
        }
        switch self {
        case .rounded(let radius):
            return Path(roundedRect: box, cornerRadius: fit(radius), style: .circular)
        case .continuous(let radius):
            return Path(roundedRect: box, cornerRadius: fit(radius), style: .continuous)
        case .corners(let tl, let tr, let br, let bl):
            return Path(roundedRect: box, cornerRadii: RectangleCornerRadii(topLeading: fit(tl), bottomLeading: fit(bl),
                                                                            bottomTrailing: fit(br), topTrailing: fit(tr)),
                        style: .circular)
        }
    }
}

nonisolated public enum PublicPaint: Hashable, Sendable {
    case solid(Color)
    /// `linear-gradient(<angle>deg, …)`: 180 runs top to bottom, 90 left to right.
    case linear(angle: CGFloat, stops: [Gradient.Stop])
    /// `repeating-linear-gradient(<angle>deg, …)` with one band from `from` to `to` in each `period`.
    case stripes(angle: CGFloat, color: Color, from: CGFloat, to: CGFloat, period: CGFloat)
    /// `chrome.glint`, parked: ice, white, shade and white bands across a 115° line, the white band centred at .26 of
    /// it. Band widths scale with u = min(height, 44).
    case glint

    /// A top-to-bottom gradient from RGBA stops.
    public static func vertical(_ stops: [(UInt32, CGFloat)]) -> PublicPaint {
        .linear(angle: 180, stops: stops.map { Gradient.Stop(color: Color(rgba: $0.0), location: $0.1) })
    }

    /// A left-to-right gradient from `#RRGGBBAA` stops.
    public static func horizontal(_ stops: [(UInt32, CGFloat)]) -> PublicPaint {
        .linear(angle: 90, stops: stops.map { Gradient.Stop(color: Color(rgba: $0.0), location: $0.1) })
    }
}

/// One CSS `box-shadow` layer. In a list the first is drawn on top, as in CSS.
nonisolated public struct PublicShadow: Hashable, Sendable {
    public var inset: Bool
    public var x: CGFloat
    public var y: CGFloat
    public var blur: CGFloat
    public var spread: CGFloat
    public var color: Color

    /// `inset x y blur spread #RRGGBBAA`.
    public static func inset(_ x: CGFloat, _ y: CGFloat, _ blur: CGFloat, _ spread: CGFloat, _ rgba: UInt32) -> PublicShadow {
        PublicShadow(inset: true, x: x, y: y, blur: blur, spread: spread, color: Color(rgba: rgba))
    }

    /// `x y blur spread #RRGGBBAA`.
    public static func outer(_ x: CGFloat, _ y: CGFloat, _ blur: CGFloat, _ spread: CGFloat, _ rgba: UInt32) -> PublicShadow {
        outer(x, y, blur, spread, Color(rgba: rgba))
    }

    public static func outer(_ x: CGFloat, _ y: CGFloat, _ blur: CGFloat, _ spread: CGFloat, _ color: Color) -> PublicShadow {
        PublicShadow(inset: false, x: x, y: y, blur: blur, spread: spread, color: color)
    }

    var reach: CGFloat {
        guard !inset else { return 0 }
        let raw = spread + max(abs(x), abs(y)) + blur * 1.5
        return raw.isFinite ? max(0, raw) : 0
    }
}

nonisolated public enum PublicDraw {
    public static func surface(_ context: inout GraphicsContext, in rect: CGRect, shape: PublicShape, paints: [PublicPaint],
                        shadows: [PublicShadow] = []) {
        let outline = shape.path(in: rect)
        for shadow in shadows.reversed() where !shadow.inset {
            guard shadow.x.isFinite, shadow.y.isFinite, shadow.spread.isFinite, shadow.blur.isFinite else { continue }
            let cast = shape.path(in: rect.offsetBy(dx: shadow.x, dy: shadow.y), grow: shadow.spread)
            if shadow.blur > 0 {
                var layer = context
                layer.addFilter(.blur(radius: shadow.blur / 2))
                layer.fill(cast, with: .color(shadow.color))
            } else {
                context.fill(cast, with: .color(shadow.color))
            }
        }
        for paint in paints { fill(&context, outline, in: rect, with: paint) }
        insetShadows(&context, in: rect, shape: shape, shadows: shadows)
    }

    static func insetShadows(_ context: inout GraphicsContext, in rect: CGRect, shape: PublicShape, shadows: [PublicShadow]) {
        let outline = shape.path(in: rect)
        for shadow in shadows.reversed() where shadow.inset {
            guard shadow.x.isFinite, shadow.y.isFinite, shadow.spread.isFinite, shadow.blur.isFinite else { continue }
            var layer = context
            layer.clip(to: outline)
            if shadow.blur > 0 { layer.addFilter(.blur(radius: shadow.blur / 2)) }
            layer.fill(insetShadowRing(in: rect, shape: shape, shadow: shadow),
                       with: .color(shadow.color), style: FillStyle(eoFill: true))
        }
    }

    static func insetShadowRing(in rect: CGRect, shape: PublicShape, shadow: PublicShadow) -> Path {
        guard !rect.isNull, !rect.isInfinite,
              rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.size.width.isFinite, rect.size.height.isFinite,
              shadow.x.isFinite, shadow.y.isFinite, shadow.spread.isFinite, shadow.blur.isFinite
        else { return Path() }
        let hole = shape.path(in: rect.offsetBy(dx: shadow.x, dy: shadow.y), grow: -shadow.spread)
        let margin = abs(shadow.x) + abs(shadow.y) + max(0, -shadow.spread) + max(0, shadow.blur) * 2 + 4
        guard margin.isFinite else { return Path() }
        var ring = Path(rect.insetBy(dx: -margin, dy: -margin))
        ring.addPath(hole)
        return ring
    }

    static func fill(_ context: inout GraphicsContext, _ path: Path, in rect: CGRect, with paint: PublicPaint) {
        switch paint {
        case .solid(let color):
            context.fill(path, with: .color(color))
        case .linear(let angle, let stops):
            guard angle.isFinite, !rect.isNull, !rect.isInfinite,
                  rect.origin.x.isFinite, rect.origin.y.isFinite,
                  rect.width.isFinite, rect.height.isFinite
            else { return }
            let line = gradientLine(angle: angle, in: rect)
            context.fill(path, with: .linearGradient(Gradient(stops: stops), startPoint: line.start, endPoint: line.end))
        case .stripes(let angle, let color, let from, let to, let period):
            let bands = stripeBands(angle: angle, from: from, to: to, period: period, in: rect)
            guard !bands.isEmpty else { return }
            var layer = context
            layer.clip(to: path)
            layer.fill(bands, with: .color(color))
        case .glint:
            let line = gradientLine(angle: glintAngle, in: rect)
            let length = hypot(line.end.x - line.start.x, line.end.y - line.start.y)
            let stops = glintStops(center: glintPark * length, unit: min(rect.height, 44), length: length)
            guard !stops.isEmpty else { return }
            context.fill(path, with: .linearGradient(Gradient(stops: stops), startPoint: line.start, endPoint: line.end))
        }
    }

    static let maxStripeCount = 2_048

    static func stripeBands(angle: CGFloat, from: CGFloat, to: CGFloat, period: CGFloat, in rect: CGRect) -> Path {
        guard angle.isFinite, from.isFinite, to.isFinite, period.isFinite, period > 0, to > from,
              !rect.isNull, !rect.isInfinite, rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.size.width.isFinite, rect.size.height.isFinite, rect.size.width > 0, rect.size.height > 0
        else { return Path() }
        let line = gradientLine(angle: angle, in: rect)
        let dx = line.end.x - line.start.x, dy = line.end.y - line.start.y
        let length = hypot(dx, dy)
        let half = rect.width + rect.height
        guard length.isFinite, length > 0, half.isFinite, half > 0 else { return Path() }
        let along = CGPoint(x: dx / length, y: dy / length)
        let across = CGPoint(x: -along.y, y: along.x)
        var bands = Path()
        var offset: CGFloat = 0
        var count = 0
        while offset < length, count < Self.maxStripeCount {
            let a = offset + from, b = min(offset + to, length)
            if a.isFinite, b.isFinite, b > a {
                let p = CGPoint(x: line.start.x + along.x * a, y: line.start.y + along.y * a)
                let q = CGPoint(x: line.start.x + along.x * b, y: line.start.y + along.y * b)
                bands.move(to: CGPoint(x: p.x - across.x * half, y: p.y - across.y * half))
                bands.addLine(to: CGPoint(x: p.x + across.x * half, y: p.y + across.y * half))
                bands.addLine(to: CGPoint(x: q.x + across.x * half, y: q.y + across.y * half))
                bands.addLine(to: CGPoint(x: q.x - across.x * half, y: q.y - across.y * half))
                bands.closeSubpath()
            }
            let next = offset + period
            guard next.isFinite, next > offset else { break }
            offset = next
            count += 1
        }
        return bands
    }

    /// The glint's hard stops along a gradient line of `length` points, its white band centred at `center` points and
    /// its bands `unit` wide per 1.
    static func glintStops(center: CGFloat, unit: CGFloat, length: CGFloat) -> [Gradient.Stop] {
        guard length.isFinite, length > 0, center.isFinite, unit.isFinite, unit >= 0 else { return [] }
        let white = center - 0.085 * unit
        let edges = [white - 0.07 * unit, white, center + 0.085 * unit, center + 0.145 * unit, center + 0.19 * unit]
            .map { value -> CGFloat in
                let ratio = value / length
                guard ratio.isFinite else { return value > 0 ? 1 : 0 }
                return min(max(ratio, 0), 1)
            }
        let bands = [PublicColor.chromeGlint, PublicColor.white, PublicColor.chromePolishedShade, PublicColor.white]
        var stops = [Gradient.Stop(color: .clear, location: 0), Gradient.Stop(color: .clear, location: edges[0])]
        for (index, color) in bands.enumerated() {
            stops += [Gradient.Stop(color: color, location: edges[index]), Gradient.Stop(color: color, location: edges[index + 1])]
        }
        return stops + [Gradient.Stop(color: .clear, location: edges[4]), Gradient.Stop(color: .clear, location: 1)]
    }

    static let glintAngle: CGFloat = 115
    static let glintPark: CGFloat = 0.26

    static func gradientLine(angle: CGFloat, in rect: CGRect) -> (start: CGPoint, end: CGPoint) {
        guard angle.isFinite, !rect.isNull, !rect.isInfinite,
              rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.width.isFinite, rect.height.isFinite
        else { return (.zero, .zero) }
        let radians = angle * .pi / 180
        let direction = CGPoint(x: sin(radians), y: -cos(radians))
        let length = abs(rect.width * sin(radians)) + abs(rect.height * cos(radians))
        let center = CGPoint(x: rect.midX, y: rect.midY)
        guard length.isFinite, center.x.isFinite, center.y.isFinite else { return (.zero, .zero) }
        return (CGPoint(x: center.x - direction.x * length / 2, y: center.y - direction.y * length / 2),
                CGPoint(x: center.x + direction.x * length / 2, y: center.y + direction.y * length / 2))
    }
}

nonisolated public enum StationSheetSurface: Hashable, Sendable {
    case glass
    case solid
}

extension EnvironmentValues {
    @Entry public var stationSheetSurface: StationSheetSurface = .solid
}

nonisolated public enum PublicGlassRole: Hashable, Sendable {
    case group
    case tile
    case well
    case key
    case pill
}

public struct PublicSurface: View, Equatable {
    public var shape: PublicShape
    public var paints: [PublicPaint]
    public var shadows: [PublicShadow]
    public var glassRole: PublicGlassRole?

    #if os(iOS)
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    #endif

    public init(shape: PublicShape, paints: [PublicPaint], shadows: [PublicShadow] = [],
                glassRole: PublicGlassRole? = nil) {
        self.shape = shape
        self.paints = paints
        self.shadows = shadows
        self.glassRole = glassRole
    }

    nonisolated public static func == (a: PublicSurface, b: PublicSurface) -> Bool {
        a.shape == b.shape && a.paints == b.paints && a.shadows == b.shadows && a.glassRole == b.glassRole
    }

    var outset: CGFloat { (shadows.map(\.reach).max() ?? 0).rounded(.up) }

    /// Surfaces with only solid/linear fills and zero-blur inset shadows render directly as native GPU vector shapes
    /// without `GeometryReader`, `ImageRenderer`, or occupying `PublicSurfaceRasterCache` slots.
    var isDirectVector: Bool {
        paints.allSatisfy {
            switch $0 {
            case .solid, .linear: true
            case .stripes, .glint: false
            }
        } && shadows.allSatisfy { $0.inset && $0.blur <= 0 }
    }

    public var body: some View {
        if isDirectVector {
            canvas
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        } else {
            drawing
                .padding(-outset)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var drawing: some View {
        #if os(iOS)
        GeometryReader { box in
            let scale = displayScale
            if let image = PublicSurfaceRasterCache.shared.image(for: self, size: box.size, scale: scale,
                                                                colorScheme: colorScheme, contrast: colorSchemeContrast) {
                Image(decorative: image, scale: scale)
                    .resizable()
                    .frame(width: box.size.width, height: box.size.height)
            } else {
                canvas
            }
        }
        #else
        canvas
        #endif
    }

    /// Small controls draw the face and its bevel together even on their first offscreen layout.
    public var direct: some View {
        Face(surface: self).equatable()
    }

    /// Renders this surface at an already-known size without wrapping it in a `GeometryReader`.
    public func sized(_ size: CGSize) -> some View {
        FixedSizedSurface(surface: self, contentSize: size).equatable()
    }

    private struct FixedSizedSurface: View, Equatable {
        let surface: PublicSurface
        let contentSize: CGSize
        @Environment(\.displayScale) private var displayScale
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.colorSchemeContrast) private var colorSchemeContrast

        nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.surface == rhs.surface && lhs.contentSize == rhs.contentSize
        }

        var body: some View {
            if surface.isDirectVector {
                surface.canvas
                    .frame(width: contentSize.width, height: contentSize.height)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            } else {
                let outset = surface.outset
                let rasterSize = CGSize(width: contentSize.width + 2 * outset, height: contentSize.height + 2 * outset)
                Group {
                    if let image = PublicSurfaceRasterCache.shared.image(
                        for: surface, size: rasterSize, scale: displayScale,
                        colorScheme: colorScheme, contrast: colorSchemeContrast
                    ) {
                        Image(decorative: image, scale: displayScale)
                            .resizable()
                            .frame(width: rasterSize.width, height: rasterSize.height)
                    } else {
                        surface.canvas.frame(width: rasterSize.width, height: rasterSize.height)
                    }
                }
                .frame(width: contentSize.width, height: contentSize.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    private struct Face: View, Equatable {
        let surface: PublicSurface

        var body: some View {
            surface.canvas
                .padding(-surface.outset)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    var canvas: Canvas<EmptyView> {
        let outset = outset, shape = shape, paints = paints, shadows = shadows
        return Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: outset, dy: outset)
            PublicDraw.surface(&context, in: rect, shape: shape, paints: paints, shadows: shadows)
        }
    }
}

/// A surface behind a view at the view's size. On iOS, cached rasters render in a single geometry pass without
/// tearing down view identity on resize; canvas fallbacks keep a per-size identity so resized canvases redraw cleanly.
public struct PublicSurfaceGround: ViewModifier {
    let surface: PublicSurface
    @Environment(\.stationSheetSurface) private var sheetSurface

    public func body(content: Content) -> some View {
        let resolved = surface.resolved(for: sheetSurface)
        content.background {
            if resolved.isDirectVector {
                resolved.direct
            } else {
                GeometryReader { box in
                    #if os(iOS)
                    SizedPublicSurface(surface: resolved, contentSize: box.size, sheetSurface: sheetSurface).equatable()
                    #else
                    resolved.equatable().id(SurfaceKey(size: box.size, sheetSurface: sheetSurface)).transition(.identity)
                    #endif
                }
            }
        }
    }

    #if !os(iOS)
    private struct SurfaceKey: Hashable {
        let size: CGSize
        let sheetSurface: StationSheetSurface
    }
    #endif
}

struct SizedPublicSurface: View, Equatable {
    let surface: PublicSurface
    let contentSize: CGSize
    let sheetSurface: StationSheetSurface
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.surface == rhs.surface && lhs.contentSize == rhs.contentSize && lhs.sheetSurface == rhs.sheetSurface
    }

    private struct CanvasKey: Hashable {
        let size: CGSize
        let sheetSurface: StationSheetSurface
    }

    var body: some View {
        let outset = surface.outset
        let rasterSize = CGSize(width: contentSize.width + 2 * outset, height: contentSize.height + 2 * outset)
        Group {
            if let image = PublicSurfaceRasterCache.shared.image(for: surface, size: rasterSize, scale: displayScale,
                                                                 colorScheme: colorScheme, contrast: colorSchemeContrast) {
                Image(decorative: image, scale: displayScale)
                    .resizable()
                    .frame(width: rasterSize.width, height: rasterSize.height)
            } else if sheetSurface == .solid, surface == .slab() {
                // Tall cards can exceed the single-image budget. The backing provides its own shadow margins.
                PublicSlabBacking(cornerRadius: PublicRadius.slab)
                    .raster(in: contentSize, scale: displayScale, colorScheme: colorScheme, contrast: colorSchemeContrast)
                    .padding(outset)
            } else if PublicMorphSurface.supportsNineSlice(surface) {
                PublicMorphSurface(surface)
                    .equatable()
                    .padding(outset)
            } else {
                surface.canvas
                    .id(CanvasKey(size: contentSize, sheetSurface: sheetSurface))
                    .transition(.identity)
            }
        }
        .padding(-outset)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

public extension View {
    func publicSurface(_ surface: PublicSurface) -> ModifiedContent<Self, PublicSurfaceGround> {
        modifier(PublicSurfaceGround(surface: surface))
    }

    /// A cached shadow of a known outline, independent of the content drawn above it.
    func publicCastShadow(_ color: Color, radius: CGFloat, y: CGFloat = 0, shape: PublicShape) -> some View {
        publicSurface(PublicSurface(shape: shape, paints: [], shadows: [.outer(0, y, 2 * radius, 0, color)]))
    }
}

/// A text glow (CSS `text-shadow`) drawn into the text's own bitmap by a renderer, not as a layer shadow, which Core
/// Animation would draw offscreen on every frame.
struct PublicGlowRenderer: TextRenderer {
    var color: Color
    var radius: CGFloat
    var x: CGFloat = 0
    var y: CGFloat = 0

    var displayPadding: EdgeInsets {
        let raw = (radius * 3 + max(abs(x), abs(y))).rounded(.up)
        let reach = raw.isFinite ? max(0, raw) : 0
        return EdgeInsets(top: reach, leading: reach, bottom: reach, trailing: reach)
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var glow = context
        glow.addFilter(.shadow(color: color, radius: radius, x: x, y: y, options: .shadowOnly))
        for line in layout { glow.draw(line) }
    }
}

public extension View {
    /// A glow under this text, drawn from a hidden copy so the text itself and its content transitions are untouched.
    func publicGlow(_ color: Color, radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> some View {
        background {
            textRenderer(PublicGlowRenderer(color: color, radius: radius, x: x, y: y))
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
    }
}
