import CoreText
import SwiftUI

/// chrome.*: raised chrome, five flat tones and two offsets under one light. Each finish means one thing: polished is
/// today claimed and the only thing that shines, satin is claimed or selected, graphite is to come or still waiting.
/// The material is static. The glint is drawn parked and never moves.
nonisolated public enum PublicChromeFinish: Hashable, Sendable, CaseIterable {
    case polished, satin, graphite

    public var rim: Color {
        switch self {
        case .polished: PublicColor.chromePolishedRim
        case .satin: PublicColor.chromeSatinRim
        case .graphite: PublicColor.chromeGraphiteRim
        }
    }

    public var lit: Color {
        switch self {
        case .polished: PublicColor.chromePolishedLit
        case .satin: PublicColor.chromeSatinLit
        case .graphite: PublicColor.chromeGraphiteLit
        }
    }

    public var shade: Color {
        switch self {
        case .polished: PublicColor.chromePolishedShade
        case .satin: PublicColor.chromeSatinShade
        case .graphite: PublicColor.chromeGraphiteShade
        }
    }

    public var wall: Color {
        switch self {
        case .polished: PublicColor.chromePolishedWall
        case .satin: PublicColor.chromeSatinWall
        case .graphite: PublicColor.chromeGraphiteWall
        }
    }

    /// Flat ink for a label on the face. Today waiting writes white on graphite instead.
    public var ink: Color {
        switch self {
        case .polished: PublicColor.chromePolishedInk
        case .satin: PublicColor.chromeSatinInk
        case .graphite: PublicColor.chromeGraphiteInk
        }
    }

    /// Polished stands 2 pt, satin and graphite 1. Today's graphite tile stands 2: pass it as `lift`.
    public var lift: CGFloat { self == .polished ? 2 : 1 }
    /// Held or sunk, the face stops this far above its wall, so pressed chrome keeps its silhouette.
    static let pressedWall: CGFloat = 1.5

    public var shines: Bool { self == .polished }

    /// Where the face steps from lit to shade: .70 of a shape's height. Glyphs step at 70% of the cap height.
    public static let step: CGFloat = 0.70

    /// The glyph `figure` parks its glint on: its first digit that is not a 1 or a 7, else its first digit.
    public static func parkedGlyph(in figure: String) -> Int? {
        let characters = Array(figure)
        return characters.firstIndex { $0.isNumber && $0 != "1" && $0 != "7" } ?? characters.firstIndex(where: \.isNumber)
    }
}

public extension PublicSurface {
    /// chrome.<finish> on a shape. The face fills the frame, lit above the step and shade below; the rim is a copy of
    /// the shape 1 pt up, the wall a copy `lift` down, and the keyline grows 1 pt around both. Rim, wall and keyline
    /// draw outside the frame, like shadows. Leave the keyline off in the sunk well and the glint off on bars.
    static func chrome(_ finish: PublicChromeFinish, shape: PublicShape, lift: CGFloat? = nil, keyline: Bool = true,
                       glint: Bool = true) -> PublicSurface {
        let lift = lift ?? finish.lift
        var paints: [PublicPaint] = [.linear(angle: 180, stops: [
            .init(color: finish.lit, location: 0), .init(color: finish.lit, location: PublicChromeFinish.step),
            .init(color: finish.shade, location: PublicChromeFinish.step), .init(color: finish.shade, location: 1),
        ])]
        if glint, finish.shines { paints.append(.glint) }
        var shadows: [PublicShadow] = [.outer(0, -1, 0, 0, finish.rim), .outer(0, lift, 0, 0, finish.wall)]
        if keyline {
            shadows += [.outer(0, -1, 0, 1, PublicColor.chromeKeyline), .outer(0, lift, 0, 1, PublicColor.chromeKeyline)]
        }
        return PublicSurface(shape: shape, paints: paints, shadows: shadows)
    }

    /// chrome.slot.bar: an unobserved or missed bar, a 1 pt outline with no fill.
    static func chromeSlotBar(shape: PublicShape = .rounded(2)) -> PublicSurface {
        PublicSurface(shape: shape, paints: [],
                      shadows: [PublicShadow(inset: true, x: 0, y: 0, blur: 0, spread: 1, color: PublicColor.slotEdge)])
    }

    static let tvBezel = PublicSurface(
        shape: .rounded(16),
        paints: [.vertical([(0x1C1D20FF, 0), (0x111214FF, 0.6), (0x0D0E10FF, 1)])],
        shadows: [.inset(0, 0, 0, 1, 0x000000CC), .outer(0, 1, 0, 0, 0xFFFFFF12)]
    )

    /// The dark battery tab's frame, square on top and 16 at the foot.
    static let batteryTabFrame = PublicSurface(
        shape: .corners(0, 0, 16, 16),
        paints: [.linear(angle: 180, stops: [.init(color: PublicColor.tabFrameTop, location: 0),
                                             .init(color: PublicColor.tabFrameMid, location: 0.6),
                                             .init(color: PublicColor.tabFrameBottom, location: 1)])],
        shadows: [.inset(0, 0, 0, 1, 0xFFFFFF0A), .outer(0, 0, 0, 1, 0x000000FF), .outer(0, 10, 18, -10, 0x000000B3)])

    /// The tab's face, set 10 pt in from the frame's sides: square on top and 6 at the foot.
    static let batteryTabFace = PublicSurface(
        shape: .corners(0, 0, 6, 6),
        paints: [.linear(angle: 180, stops: [.init(color: PublicColor.tabFaceTop, location: 0),
                                             .init(color: PublicColor.tabFaceMid, location: 0.6),
                                             .init(color: PublicColor.artGround, location: 1)])],
        shadows: [.inset(0, 1, 2, 0, 0x00000080), .inset(0, 0, 0, 1, 0xFFFFFF08), .outer(0, 1, 0, 0, 0xFFFFFF0D)])

    /// The Stats / Calendar toggle's track. Its selected segment is a satin chip.
    static let toggleTrack = PublicSurface(
        shape: .rounded(9), paints: [.solid(PublicColor.black)],
        shadows: [PublicShadow(inset: true, x: 0, y: 0, blur: 0, spread: 1, color: PublicColor.toggleTrackEdge)])
}

/// chrome.slot: a day with no claim, flat with a 1 pt dashed edge. No chip, no lift.
public struct PublicChromeSlot: View {
    private let shape: PublicShape

    public init(shape: PublicShape = .rounded(6)) {
        self.shape = shape
    }

    public var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(shape.path(in: rect), with: .color(PublicColor.slotFill))
            context.stroke(shape.path(in: rect, grow: -0.5), with: .color(PublicColor.slotEdge),
                           style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Custom metals share the Today lettering's rim, cap-height split and sidewall.
nonisolated public struct PublicChromeTones: Sendable {
    let rim: Color
    let lit: Color
    let shade: Color
    let wall: Color
    let step: CGFloat

    public init(rim: Color, lit: Color, shade: Color, wall: Color, step: CGFloat) {
        self.rim = rim
        self.lit = lit
        self.shade = shade
        self.wall = wall
        self.step = step
    }
}

public extension View {
    func publicChromeText(_ tones: PublicChromeTones, font: StationFontSpec, lift: CGFloat) -> some View {
        modifier(PublicChromeText(tones: tones, spec: font, parkedGlyph: nil, keyline: 0, lift: lift))
    }

    /// chrome.<finish> on the Text inside, set in `font`: keyline stamps `keyline` pt out (0 in the sunk well, 2 on a
    /// hero figure), the wall a copy `lift` down (1 under 24 pt), the rim a copy 1 pt up, the face lit over shade
    /// stepped at 70% of the cap height, and on polished the glint parked on `figure`'s glyph from
    /// `PublicChromeFinish.parkedGlyph`.
    func publicChromeText(_ finish: PublicChromeFinish, font: StationFontSpec, figure: String, keyline: CGFloat = 1,
                          lift: CGFloat? = nil) -> some View {
        let tones = PublicChromeTones(rim: finish.rim, lit: finish.lit, shade: finish.shade, wall: finish.wall,
                                      step: PublicChromeFinish.step)
        return modifier(PublicChromeText(tones: tones, spec: font,
                                         parkedGlyph: finish.shines ? PublicChromeFinish.parkedGlyph(in: figure) : nil,
                                         keyline: keyline, lift: lift ?? finish.lift))
    }
}

private struct PublicChromeText: ViewModifier {
    let tones: PublicChromeTones
    let spec: StationFontSpec
    let parkedGlyph: Int?
    let keyline: CGFloat
    let lift: CGFloat
    @Environment(\.stationTypography) private var typography
    @Environment(\.fontResolutionContext) private var fontContext
    @Environment(\.publicChromePressed) private var held
    @Environment(\.publicChromeSunk) private var sunk
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let pressed = held || sunk
        let font = typography.font(spec)
        content
            .font(font)
            .foregroundStyle(PublicColor.white)
            .textRenderer(PublicChromeTextRenderer(
                tones: tones, unit: spec.size, capHeight: CTFontGetCapHeight(font.resolve(in: fontContext).ctFont),
                keyline: keyline, lift: spec.size < 24 ? 1 : lift, parkedGlyph: parkedGlyph,
                press: pressed ? 1 : 0, travels: !reduceMotion))
            .animation(reduceMotion ? PublicMotion.chromePressReduced
                                    : pressed ? PublicMotion.chromePress : PublicMotion.chromeRelease,
                       value: pressed)
    }
}

struct PublicChromeTextRenderer: TextRenderer {
    let tones: PublicChromeTones
    /// The glint's band unit: the font size.
    let unit: CGFloat
    let capHeight: CGFloat
    let keyline: CGFloat
    let lift: CGFloat
    let parkedGlyph: Int?
    /// chromePress: 0 at rest, 1 held. The face sinks to `pressedWall` above the wall and the rim's highlight goes
    /// out. The horizon and glint belong to the room, so they hold still while the face moves under them. Without
    /// travel (Reduce Motion) the face stays put, dims 5% and only the rim goes out.
    var press: CGFloat = 0
    var travels = true

    var animatableData: CGFloat {
        get { press }
        set { press = newValue }
    }

    var displayPadding: EdgeInsets {
        EdgeInsets(top: 1 + keyline, leading: keyline, bottom: lift + keyline, trailing: keyline)
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let lines = Array(layout)
        let bounds = lines.reduce(CGRect.null) { $0.union($1.typographicBounds.rect) }
        guard !bounds.isNull else { return }
        let reach = keyline + lift + 2
        let canvas = Path(bounds.insetBy(dx: -reach, dy: -reach))

        func plate(_ offsets: [CGSize], _ color: Color) {
            var layer = context
            layer.clipToLayer { mask in
                for offset in offsets {
                    var copy = mask
                    copy.translateBy(x: offset.width, y: offset.height)
                    for line in lines { copy.draw(line) }
                }
            }
            layer.fill(canvas, with: .color(color))
        }

        if keyline > 0 {
            let k = keyline
            plate([CGSize(width: -k, height: -1), CGSize(width: k, height: -1), CGSize(width: 0, height: -1 - k),
                   CGSize(width: -k, height: lift), CGSize(width: k, height: lift), CGSize(width: 0, height: lift + k)],
                  PublicColor.chromeKeyline)
        }
        let sink = travels ? press * max(0, lift - PublicChromeFinish.pressedWall) : 0
        plate([CGSize(width: 0, height: lift)], tones.wall)
        plate([CGSize(width: 0, height: -1 + sink)], tones.rim.opacity(1 - press))

        var face = context
        face.clipToLayer { mask in
            mask.translateBy(x: 0, y: sink)
            for line in lines { mask.draw(line) }
        }
        if !travels { face.opacity = 1 - 0.05 * press }
        for line in lines {
            let box = line.typographicBounds.rect.insetBy(dx: -reach, dy: -reach)
            let step = line.typographicBounds.origin.y - (1 - tones.step) * capHeight
            face.fill(Path(CGRect(x: box.minX, y: box.minY, width: box.width, height: step - box.minY)),
                      with: .color(tones.lit))
            face.fill(Path(CGRect(x: box.minX, y: step, width: box.width, height: box.maxY - step)),
                      with: .color(tones.shade))
        }

        guard let parkedGlyph else { return }
        let glyphs = lines.flatMap { line in line.flatMap { run in run.map(\.typographicBounds) } }
        guard glyphs.indices.contains(parkedGlyph) else { return }
        let glyph = glyphs[parkedGlyph]
        let center = CGPoint(x: glyph.rect.midX, y: glyph.origin.y - capHeight / 2)
        let line = PublicDraw.gradientLine(angle: PublicDraw.glintAngle, in: bounds)
        let length = hypot(line.end.x - line.start.x, line.end.y - line.start.y)
        guard length > 0 else { return }
        let along = CGPoint(x: (line.end.x - line.start.x) / length, y: (line.end.y - line.start.y) / length)
        let offset = (center.x - line.start.x) * along.x + (center.y - line.start.y) * along.y
        let stops = PublicDraw.glintStops(center: offset, unit: unit, length: length)
        face.fill(canvas, with: .linearGradient(Gradient(stops: stops), startPoint: line.start, endPoint: line.end))
    }
}
