import StationDesignKit
import SwiftUI

/// A fill for a part of a card: the shared surface paints, plus the radial glows behind the art.
nonisolated enum ShareCardPaint: Sendable {
    case surface(PublicPaint)
    case radial(Radial)

    struct Radial: Sendable {
        enum Extent: Sendable {
            /// Radii as fractions of the box's width and height.
            case fraction(CGFloat, CGFloat)
            /// An ellipse through the farthest corner.
            case farthestCorner
            /// A circle through the farthest corner.
            case circle
        }

        let center: UnitPoint
        let extent: Extent
        let stops: [Gradient.Stop]

        func radii(in size: CGSize) -> CGSize {
            let x = max(center.x, 1 - center.x) * size.width, y = max(center.y, 1 - center.y) * size.height
            switch extent {
            case .fraction(let width, let height): return CGSize(width: width * size.width, height: height * size.height)
            case .farthestCorner: return CGSize(width: x * 2.squareRoot(), height: y * 2.squareRoot())
            case .circle: return CGSize(width: hypot(x, y), height: hypot(x, y))
            }
        }
    }

    static func solid(_ rgba: UInt32) -> ShareCardPaint { .surface(.solid(Color(rgba: rgba))) }

    /// A straight gradient blended in Oklab, as the cards were mixed: sRGB blending greys the middle of a saturated ramp.
    static func blend(_ angle: CGFloat, _ stops: [(UInt32, CGFloat)]) -> ShareCardPaint {
        .surface(.linear(angle: angle, stops: oklab(stops)))
    }

    /// A straight gradient blended in sRGB.
    static func linear(_ angle: CGFloat, _ stops: [(UInt32, CGFloat)]) -> ShareCardPaint {
        .surface(.linear(angle: angle, stops: plain(stops)))
    }

    static func stripes(_ angle: CGFloat, _ rgba: UInt32, from: CGFloat = 0, to: CGFloat, every period: CGFloat) -> ShareCardPaint {
        .surface(.stripes(angle: angle, color: Color(rgba: rgba), from: from, to: to, period: period))
    }

    /// The dark line the picture tube leaves on every third row.
    static let scanlines = stripes(180, 0x0000002E, to: 1, every: 3)

    static func plain(_ stops: [(UInt32, CGFloat)]) -> [Gradient.Stop] {
        stops.map { Gradient.Stop(color: Color(rgba: $0.0), location: $0.1) }
    }

    /// Enough in-between stops that a straight sRGB blend between neighbours follows the Oklab ramp.
    static func oklab(_ stops: [(UInt32, CGFloat)]) -> [Gradient.Stop] {
        guard let first = stops.first else { return [] }
        var result = [Gradient.Stop(color: Color(rgba: first.0), location: first.1)]
        for (from, to) in zip(stops, stops.dropFirst()) {
            if to.1 > from.1, from.0 != to.0 {
                let a = Oklab(from.0), b = Oklab(to.0)
                for step in 1..<subdivisions {
                    let progress = CGFloat(step) / CGFloat(subdivisions)
                    result.append(Gradient.Stop(color: a.mixed(with: b, by: progress).color,
                                                location: from.1 + (to.1 - from.1) * progress))
                }
            }
            result.append(Gradient.Stop(color: Color(rgba: to.0), location: to.1))
        }
        return result
    }

    private static let subdivisions = 12
}

/// A colour in Oklab with its opacity multiplied in, which is how CSS mixes translucent stops.
private nonisolated struct Oklab {
    private var components: SIMD4<Double>

    init(_ rgba: UInt32) {
        func linear(_ shift: UInt32) -> Double {
            let value = Double((rgba >> shift) & 255) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let (r, g, b) = (linear(24), linear(16), linear(8))
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let alpha = Double(rgba & 255) / 255
        components = SIMD4(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                           1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                           0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s, 1) * alpha
    }

    func mixed(with other: Oklab, by progress: Double) -> Oklab {
        var mixed = self
        mixed.components = components + (other.components - components) * progress
        return mixed
    }

    var color: Color {
        let alpha = components.w
        guard alpha > 0 else { return .clear }
        let (lightness, a, b) = (components.x / alpha, components.y / alpha, components.z / alpha)
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        func encoded(_ value: Double) -> UInt32 {
            let value = min(max(value, 0), 1)
            let encoded = value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055
            return UInt32((encoded * 255).rounded())
        }
        let rgba = encoded(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s) << 24
            | encoded(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s) << 16
            | encoded(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s) << 8
            | UInt32((alpha * 255).rounded())
        return Color(rgba: rgba)
    }
}

/// How one kind of box is made: its fills from the bottom up, then its bevels and shadows.
nonisolated struct ShareCardMaterial: Sendable {
    var paints: [ShareCardPaint] = []
    var shadows: [PublicShadow] = []
    /// A see-through box must not show its own cast shadow through itself.
    var isTranslucent = false

    var reach: CGFloat {
        shadows.filter { !$0.inset }.map { $0.spread + max(abs($0.x), abs($0.y)) + $0.blur * 1.5 }.max() ?? 0
    }

    static let wellShadows: [PublicShadow] = [
        .inset(0, 2, 5, 0, 0x000000BF), .inset(0, 0, 0, 1, 0x00000099), .outer(0, 1, 0, 0, 0xFFFFFF12),
    ]
    static let slabShadows: [PublicShadow] = [
        .inset(0, 1, 0, 0, 0xFFFFFF33), .inset(0, 0, 0, 1, 0xFFFFFF14), .inset(0, -2, 3, 0, 0x00000059),
        .outer(0, 0, 0, 1, 0x000000FF), .outer(0, 4, 8, 0, 0x00000088),
    ]
    static let glassShadows: [PublicShadow] = [
        .inset(0, 1, 0, 0, 0xFFFFFF5C), .inset(0, -0.5, 0, 0, 0xFFFFFF24), .inset(0, 0, 0, 1, 0xFFFFFF2E),
        .outer(0, 4, 14, 0, 0x00000052),
    ]

    static func flat(_ rgba: UInt32) -> ShareCardMaterial { ShareCardMaterial(paints: [.solid(rgba)]) }
    static func well(_ paints: [ShareCardPaint]) -> ShareCardMaterial { ShareCardMaterial(paints: paints, shadows: wellShadows) }
    static func slab(_ paints: [ShareCardPaint]) -> ShareCardMaterial { ShareCardMaterial(paints: paints, shadows: slabShadows) }
    static func glass(_ paints: [ShareCardPaint]) -> ShareCardMaterial {
        ShareCardMaterial(paints: paints, shadows: glassShadows, isTranslucent: true)
    }
}
