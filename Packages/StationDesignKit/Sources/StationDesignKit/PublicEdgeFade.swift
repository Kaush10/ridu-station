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

    func clipMask(width: Int, height: Int, visible: CGRect) -> CGImage? {
        let area = visible.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard width > 0, height > 0, !area.isNull, area.width > 0, area.height > 0 else { return nil }
        let columns = (0..<width).map { pixel in
            let x = (CGFloat(pixel) + 0.5 - area.minX) / area.width
            return (0...1).contains(x) ? horizontal(x) : 0
        }
        let rows = (0..<height).map { pixel in
            let y = (CGFloat(pixel) + 0.5 - area.minY) / area.height
            return (0...1).contains(y) ? vertical(y) : 0
        }
        var bytes = [UInt8](repeating: 0, count: width * height)
        for (row, rowAlpha) in rows.enumerated() where rowAlpha > 0 {
            for (column, columnAlpha) in columns.enumerated() where columnAlpha > 0 {
                bytes[row * width + column] = UInt8((rowAlpha * columnAlpha * 255).rounded())
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private func horizontal(_ x: CGFloat) -> CGFloat {
        Self.smoothstep(x / sides) * Self.smoothstep((1 - x) / sides)
    }

    private func vertical(_ y: CGFloat) -> CGFloat {
        Self.smoothstep(y / top) * (1 - Self.smoothstep((y - bottomFrom) / (1 - bottomFrom)))
    }

    private static func smoothstep(_ value: CGFloat) -> CGFloat {
        let t = value.isFinite ? min(1, max(0, value)) : (value > 0 ? 1 : 0)
        return t * t * (3 - 2 * t)
    }
}
