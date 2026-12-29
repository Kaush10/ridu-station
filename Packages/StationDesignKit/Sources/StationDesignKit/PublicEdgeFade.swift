import CoreGraphics
import Foundation
import Synchronization

/// An alpha ramp over art's visible rect, x and y running 0…1 across it: smoothstep in from the top and both sides,
/// and smoothstep out from `bottomFrom` to the foot.
nonisolated public struct PublicEdgeFade: Hashable, Sendable {
    public static let overhang = PublicEdgeFade(top: 0.20, sides: 0.16, bottomFrom: 0.5)
    /// Linear leading fade (0 -> 0.38) matching Endgame boss cards without a live GPU `.mask`.
    public static let endgameCard = PublicEdgeFade(top: 0, sides: 0, leading: 0.38, bottomFrom: 1, linear: true)
    /// Linear horizontal fade (0 -> 0.22 and 0.78 -> 1) matching Endgame ceremony stages without a live GPU `.mask`.
    public static let endgameCeremony = PublicEdgeFade(top: 0, sides: 0.22, leading: 0, bottomFrom: 1, linear: true)

    public let top: CGFloat
    public let sides: CGFloat
    public let leading: CGFloat
    public let bottomFrom: CGFloat
    public let linear: Bool
    private(set) var mirrored = false

    func resolved(rightToLeft: Bool) -> Self {
        var fade = self
        fade.mirrored = rightToLeft && leading > 0
        return fade
    }

    public init(top: CGFloat, sides: CGFloat, leading: CGFloat = 0, bottomFrom: CGFloat, linear: Bool = false) {
        self.top = top
        self.sides = sides
        self.leading = leading
        self.bottomFrom = bottomFrom
        self.linear = linear
    }

    public func alpha(x: CGFloat, y: CGFloat) -> CGFloat {
        horizontal(x) * vertical(y)
    }

    var cacheName: String {
        if leading == 0 && !linear {
            return "fade:\(top),\(sides),\(bottomFrom)"
        }
        return "fade:\(top),\(sides),\(leading),\(bottomFrom),\(linear ? 1 : 0)\(mirrored ? "-rtl" : "")"
    }

    static let maxMaskPixels = 16 * 1_024 * 1_024

    private struct MaskKey: Hashable, Sendable {
        let top: UInt
        let sides: UInt
        let leading: UInt
        let bottomFrom: UInt
        let linear: Bool
        let mirrored: Bool
        let width: Int
        let height: Int
        let minX: CGFloat
        let minY: CGFloat
        let areaWidth: CGFloat
        let areaHeight: CGFloat
    }

    private struct CachedMask: Sendable {
        let image: CGImage
        let bytes: Int
        var lastUse: UInt64
    }

    private struct MaskCacheState: Sendable {
        var entries: [MaskKey: CachedMask] = [:]
        var totalBytes = 0
        var clock: UInt64 = 0
    }

    private static let maxMaskCacheEntries = 16
    private static let maxMaskCacheBytes = 8 * 1_024 * 1_024
    private static let maskCache = Mutex(MaskCacheState())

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

        let key = MaskKey(top: top.bitPattern, sides: sides.bitPattern, leading: leading.bitPattern,
                          bottomFrom: bottomFrom.bitPattern, linear: linear, mirrored: mirrored,
                          width: width, height: height,
                          minX: area.minX, minY: area.minY, areaWidth: area.width, areaHeight: area.height)
        if let cached = Self.maskCache.withLock({ state -> CGImage? in
            guard var entry = state.entries[key] else { return nil }
            state.clock &+= 1
            entry.lastUse = state.clock
            state.entries[key] = entry
            return entry.image
        }) {
            return cached
        }

        guard let mask = renderClipMask(width: width, height: height, pixelCount: pixelCount, area: area) else {
            return nil
        }

        if pixelCount <= Self.maxMaskCacheBytes {
            Self.maskCache.withLock { state in
                if let prev = state.entries.removeValue(forKey: key) {
                    state.totalBytes -= prev.bytes
                }
                while state.entries.count >= Self.maxMaskCacheEntries
                    || state.totalBytes + pixelCount > Self.maxMaskCacheBytes {
                    guard let oldest = state.entries.min(by: { $0.value.lastUse < $1.value.lastUse }) else { break }
                    state.entries.removeValue(forKey: oldest.key)
                    state.totalBytes -= oldest.value.bytes
                }
                state.clock &+= 1
                state.entries[key] = CachedMask(image: mask, bytes: pixelCount, lastUse: state.clock)
                state.totalBytes += pixelCount
            }
        }
        return mask
    }

    func renderClipMask(width: Int, height: Int, pixelCount: Int, area: CGRect) -> CGImage? {
        var columns = [CGFloat](repeating: 0, count: width)
        var fullRowBytes = [UInt8](repeating: 0, count: width)
        var firstActiveCol = width
        var lastActiveCol = -1
        var firstOpaqueCol = width
        var lastOpaqueCol = -1

        for pixel in 0..<width {
            let x = (CGFloat(pixel) + 0.5 - area.minX) / area.width
            guard x >= 0, x <= 1 else { continue }
            let h = horizontal(x)
            let clamped = h.isFinite ? min(1, max(0, h)) : 0
            if clamped > 0 {
                columns[pixel] = clamped
                fullRowBytes[pixel] = UInt8((clamped * 255).rounded())
                if pixel < firstActiveCol { firstActiveCol = pixel }
                lastActiveCol = pixel
                if clamped == 1 {
                    if pixel < firstOpaqueCol { firstOpaqueCol = pixel }
                    lastOpaqueCol = pixel
                }
            }
        }

        var rows = [CGFloat](repeating: 0, count: height)
        for pixel in 0..<height {
            let y = (CGFloat(pixel) + 0.5 - area.minY) / area.height
            guard y >= 0, y <= 1 else { continue }
            let v = vertical(y)
            let clamped = v.isFinite ? min(1, max(0, v)) : 0
            rows[pixel] = clamped
        }

        var data = Data(count: pixelCount)
        if firstActiveCol <= lastActiveCol {
            let hasOpaqueSpan = firstOpaqueCol <= lastOpaqueCol && firstOpaqueCol >= firstActiveCol && lastOpaqueCol <= lastActiveCol
            data.withUnsafeMutableBytes { rawBuffer in
                guard let dst = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }
                columns.withUnsafeBufferPointer { colBuf in
                    guard let colPtr = colBuf.baseAddress else { return }
                    fullRowBytes.withUnsafeBufferPointer { fullBuf in
                        guard let fullPtr = fullBuf.baseAddress else { return }
                        for row in 0..<height {
                            let rowAlpha = rows[row]
                            guard rowAlpha > 0 else { continue }
                            let rowPtr = dst + row * width
                            if rowAlpha == 1 {
                                memcpy(rowPtr + firstActiveCol, fullPtr + firstActiveCol, lastActiveCol - firstActiveCol + 1)
                            } else if hasOpaqueSpan {
                                let rowScale = rowAlpha * 255
                                let rowByte = UInt8(rowScale.rounded())
                                var c = firstActiveCol
                                while c < firstOpaqueCol {
                                    rowPtr[c] = UInt8((colPtr[c] * rowScale).rounded())
                                    c &+= 1
                                }
                                memset(rowPtr + firstOpaqueCol, Int32(rowByte), lastOpaqueCol - firstOpaqueCol + 1)
                                c = lastOpaqueCol &+ 1
                                while c <= lastActiveCol {
                                    rowPtr[c] = UInt8((colPtr[c] * rowScale).rounded())
                                    c &+= 1
                                }
                            } else {
                                let rowScale = rowAlpha * 255
                                var c = firstActiveCol
                                while c <= lastActiveCol {
                                    rowPtr[c] = UInt8((colPtr[c] * rowScale).rounded())
                                    c &+= 1
                                }
                            }
                        }
                    }
                }
            }
        }

        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private func horizontal(_ x: CGFloat) -> CGFloat {
        guard x.isFinite else { return 0 }
        var a: CGFloat = 1
        if sides.isFinite, sides > 0 {
            a *= ramp(x / sides) * ramp((1 - x) / sides)
        }
        if leading.isFinite, leading > 0 {
            a *= ramp((mirrored ? 1 - x : x) / leading)
        }
        return a
    }

    private func vertical(_ y: CGFloat) -> CGFloat {
        guard y.isFinite else { return 0 }
        let topAlpha = top.isFinite && top > 0 ? ramp(y / top) : 1
        let bottomSpan = 1 - bottomFrom
        let bottomAlpha = bottomFrom.isFinite && bottomSpan.isFinite && bottomSpan > 0
            ? (1 - ramp((y - bottomFrom) / bottomSpan))
            : 1
        return topAlpha * bottomAlpha
    }

    private func ramp(_ value: CGFloat) -> CGFloat {
        let t = value.isFinite ? min(1, max(0, value)) : (value > 0 ? 1 : 0)
        return linear ? t : t * t * (3 - 2 * t)
    }
}
