import CoreGraphics
import Foundation

/// An alpha ramp over art's visible rect, x and y running 0…1 across it: smoothstep in from the top and both sides,
/// and smoothstep out from `bottomFrom` to the foot.
nonisolated public struct PublicEdgeFade: Hashable, Sendable {
    public static let overhang = PublicEdgeFade(top: 0.20, sides: 0.16, bottomFrom: 0.5)

    public let top: CGFloat
    public let sides: CGFloat
    public let bottomFrom: CGFloat

    public init(top: CGFloat, sides: CGFloat, bottomFrom: CGFloat) {
        self.top = top
        self.sides = sides
        self.bottomFrom = bottomFrom
    }

    public func alpha(x: CGFloat, y: CGFloat) -> CGFloat {
        horizontal(x) * vertical(y)
    }

    var cacheName: String { "fade:\(top),\(sides),\(bottomFrom)" }

    static let maxMaskPixels = 16 * 1_024 * 1_024

    func clipMask(width: Int, height: Int, visible: CGRect) -> CGImage? {
        guard width > 0, height > 0 else { return nil }
        let (pixelCount, overflow) = width.multipliedReportingOverflow(by: height)
        guard !overflow, pixelCount > 0, pixelCount <= Self.maxMaskPixels else { return nil }
        guard !visible.origin.x.isNaN, !visible.origin.y.isNaN,
              !visible.size.width.isNaN, !visible.size.height.isNaN
        else { return nil }
        let area = visible.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard !area.isNull, area.minX.isFinite, area.minY.isFinite,
              area.width.isFinite, area.height.isFinite,
              area.width > 0, area.height > 0
        else { return nil }
        let columns = (0..<width).map { pixel in
            let x = (CGFloat(pixel) + 0.5 - area.minX) / area.width
            return (0...1).contains(x) ? horizontal(x) : 0
        }
        let rows = (0..<height).map { pixel in
            let y = (CGFloat(pixel) + 0.5 - area.minY) / area.height
            return (0...1).contains(y) ? vertical(y) : 0
        }
        var bytes = [UInt8](repeating: 0, count: pixelCount)
        for (row, rowAlpha) in rows.enumerated() where rowAlpha > 0 {
            for (column, columnAlpha) in columns.enumerated() where columnAlpha > 0 {
                let raw = rowAlpha * columnAlpha
                let clamped = raw.isFinite ? min(1, max(0, raw)) : 0
                bytes[row * width + column] = UInt8((clamped * 255).rounded())
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private func horizontal(_ x: CGFloat) -> CGFloat {
        guard x.isFinite else { return 0 }
        guard sides.isFinite, sides > 0 else { return 1 }
        return Self.smoothstep(x / sides) * Self.smoothstep((1 - x) / sides)
    }

    private func vertical(_ y: CGFloat) -> CGFloat {
        guard y.isFinite else { return 0 }
        let topAlpha = top.isFinite && top > 0 ? Self.smoothstep(y / top) : 1
        let bottomSpan = 1 - bottomFrom
        let bottomAlpha = bottomFrom.isFinite && bottomSpan.isFinite && bottomSpan > 0
            ? (1 - Self.smoothstep((y - bottomFrom) / bottomSpan))
            : 1
        return topAlpha * bottomAlpha
    }

    private static func smoothstep(_ value: CGFloat) -> CGFloat {
        let t = value.isFinite ? min(1, max(0, value)) : (value > 0 ? 1 : 0)
        return t * t * (3 - 2 * t)
    }
}
