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
        withUnsafeTemporaryAllocation(of: Double.self, capacity: width &+ height) { scalarBuf -> CGImage? in
            withUnsafeTemporaryAllocation(of: UInt8.self, capacity: width) { fullRowBuf -> CGImage? in
                guard let colPtr = scalarBuf.baseAddress,
                      let fullPtr = fullRowBuf.baseAddress else { return nil }
                let rowAlphas = colPtr + width
                var firstActiveCol = width
                var lastActiveCol = -1
                var firstOpaqueCol = width
                var lastOpaqueCol = -1

                let areaW = Double(area.width)
                let areaMinX = Double(area.minX)
                var pixel = 0
                while pixel < width {
                    let x = (Double(pixel) + 0.5 - areaMinX) / areaW
                    if x >= 0 && x <= 1 {
                        let h = Double(horizontal(CGFloat(x)))
                        let clamped = h.isFinite ? min(1.0, max(0.0, h)) : 0.0
                        colPtr[pixel] = clamped
                        if clamped > 0 {
                            fullPtr[pixel] = UInt8((clamped * 255.0).rounded())
                            if pixel < firstActiveCol { firstActiveCol = pixel }
                            lastActiveCol = pixel
                            if clamped == 1.0 {
                                if pixel < firstOpaqueCol { firstOpaqueCol = pixel }
                                lastOpaqueCol = pixel
                            }
                        } else {
                            fullPtr[pixel] = 0
                        }
                    } else {
                        colPtr[pixel] = 0
                        fullPtr[pixel] = 0
                    }
                    pixel &+= 1
                }

                let areaH = Double(area.height)
                let areaMinY = Double(area.minY)
                pixel = 0
                while pixel < height {
                    let y = (Double(pixel) + 0.5 - areaMinY) / areaH
                    if y >= 0 && y <= 1 {
                        let v = Double(vertical(CGFloat(y)))
                        rowAlphas[pixel] = v.isFinite ? min(1.0, max(0.0, v)) : 0.0
                    } else {
                        rowAlphas[pixel] = 0.0
                    }
                    pixel &+= 1
                }

                let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: pixelCount)
                if firstActiveCol > lastActiveCol {
                    memset(dst, 0, pixelCount)
                } else {
                    let hasOpaqueSpan = firstOpaqueCol <= lastOpaqueCol
                        && firstOpaqueCol >= firstActiveCol && lastOpaqueCol <= lastActiveCol
                    let activeCount = lastActiveCol &- firstActiveCol &+ 1
                    let rightZeroStart = lastActiveCol &+ 1
                    let rightZeroCount = width &- rightZeroStart
                    let opaqueCount = hasOpaqueSpan ? (lastOpaqueCol &- firstOpaqueCol &+ 1) : 0
                    var row = 0
                    while row < height {
                        let rowPtr = dst + row &* width
                        let rowAlpha = rowAlphas[row]
                        if rowAlpha <= 0 {
                            memset(rowPtr, 0, width)
                        } else {
                            if firstActiveCol > 0 { memset(rowPtr, 0, firstActiveCol) }
                            if rowAlpha == 1.0 {
                                memcpy(rowPtr + firstActiveCol, fullPtr + firstActiveCol, activeCount)
                            } else if hasOpaqueSpan {
                                let rowScale = rowAlpha * 255.0
                                let rowScaleV = SIMD2<Double>(repeating: rowScale)
                                let rowByte = UInt8(rowScale.rounded())
                                var c = firstActiveCol
                                while c &+ 1 < firstOpaqueCol {
                                    let v = (SIMD2<Double>(colPtr[c], colPtr[c &+ 1]) * rowScaleV).rounded(.toNearestOrAwayFromZero)
                                    rowPtr[c] = UInt8(v[0])
                                    rowPtr[c &+ 1] = UInt8(v[1])
                                    c &+= 2
                                }
                                if c < firstOpaqueCol {
                                    rowPtr[c] = UInt8((colPtr[c] * rowScale).rounded())
                                }
                                memset(rowPtr + firstOpaqueCol, Int32(rowByte), opaqueCount)
                                c = lastOpaqueCol &+ 1
                                while c &+ 1 <= lastActiveCol {
                                    let v = (SIMD2<Double>(colPtr[c], colPtr[c &+ 1]) * rowScaleV).rounded(.toNearestOrAwayFromZero)
                                    rowPtr[c] = UInt8(v[0])
                                    rowPtr[c &+ 1] = UInt8(v[1])
                                    c &+= 2
                                }
                                if c <= lastActiveCol {
                                    rowPtr[c] = UInt8((colPtr[c] * rowScale).rounded())
                                }
                            } else {
                                let rowScale = rowAlpha * 255.0
                                let rowScaleV = SIMD2<Double>(repeating: rowScale)
                                var c = firstActiveCol
                                while c &+ 1 <= lastActiveCol {
                                    let v = (SIMD2<Double>(colPtr[c], colPtr[c &+ 1]) * rowScaleV).rounded(.toNearestOrAwayFromZero)
                                    rowPtr[c] = UInt8(v[0])
                                    rowPtr[c &+ 1] = UInt8(v[1])
                                    c &+= 2
                                }
                                if c <= lastActiveCol {
                                    rowPtr[c] = UInt8((colPtr[c] * rowScale).rounded())
                                }
                            }
                            if rightZeroCount > 0 { memset(rowPtr + rightZeroStart, 0, rightZeroCount) }
                        }
                        row &+= 1
                    }
                }
                let data = Data(bytesNoCopy: dst, count: pixelCount, deallocator: .custom { raw, _ in
                    raw.deallocate()
                })
                guard let provider = CGDataProvider(data: data as CFData) else { return nil }
                return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                               space: CGColorSpaceCreateDeviceGray(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
            }
        }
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
