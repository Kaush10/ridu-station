import Compression
import Foundation

/// Reads an 8-bit RGBA, non-interlaced PNG's scanlines as straight RGBA, exactly as stored. ImageIO cannot promise
/// that: iOS decodes PNGs premultiplied, which rounds low-alpha colour and breaks thresholds tuned on straight bytes.
nonisolated enum StraightPNG {
    static let maxDimension = 8192
    static let maxPixelCount = 16_777_216
    static let maxCompressedBytes = 16 * 1024 * 1024

    private static let signature: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]

    struct Pixels: Equatable {
        let width: Int
        let height: Int
        /// Tightly packed RGBA rows.
        let rgba: [UInt8]
    }

    static func decode(_ data: Data) -> Pixels? {
        data.withUnsafeBytes { raw -> Pixels? in
            let bytes = raw.bindMemory(to: UInt8.self)
            guard bytes.count >= signature.count + 12,
                  bytes[0] == 137, bytes[1] == 80, bytes[2] == 78, bytes[3] == 71,
                  bytes[4] == 13, bytes[5] == 10, bytes[6] == 26, bytes[7] == 10 else { return nil }
            var offset = signature.count
            var width = 0
            var height = 0
            var sawIHDR = false
            var singleIDATRange: Range<Int>?
            var compressed = [UInt8]()
            var multiIDAT = false
            while offset + 12 <= bytes.count {
                let rawLength = UInt32(bytes[offset]) << 24
                    | UInt32(bytes[offset &+ 1]) << 16
                    | UInt32(bytes[offset &+ 2]) << 8
                    | UInt32(bytes[offset &+ 3])
                guard rawLength <= UInt32(Int32.max) else { return nil }
                let length = Int(rawLength)
                guard length <= bytes.count - offset - 12 else { return nil }
                let tag = UInt32(bytes[offset &+ 4]) << 24
                    | UInt32(bytes[offset &+ 5]) << 16
                    | UInt32(bytes[offset &+ 6]) << 8
                    | UInt32(bytes[offset &+ 7])
                let start = offset &+ 8
                if offset == signature.count, tag != 0x49484452 { return nil }
                switch tag {
                case 0x49484452:
                    guard !sawIHDR, offset == signature.count, length == 13 else { return nil }
                    let rawWidth = UInt32(bytes[start]) << 24
                        | UInt32(bytes[start &+ 1]) << 16
                        | UInt32(bytes[start &+ 2]) << 8
                        | UInt32(bytes[start &+ 3])
                    let rawHeight = UInt32(bytes[start &+ 4]) << 24
                        | UInt32(bytes[start &+ 5]) << 16
                        | UInt32(bytes[start &+ 6]) << 8
                        | UInt32(bytes[start &+ 7])
                    guard rawWidth >= 1, rawWidth <= UInt32(maxDimension),
                          rawHeight >= 1, rawHeight <= UInt32(maxDimension) else { return nil }
                    let decodedWidth = Int(rawWidth)
                    let decodedHeight = Int(rawHeight)
                    let (pixelCount, overflow) = decodedWidth.multipliedReportingOverflow(by: decodedHeight)
                    guard !overflow, pixelCount <= maxPixelCount,
                          bytes[start &+ 8] == 8, bytes[start &+ 9] == 6,
                          bytes[start &+ 10] == 0, bytes[start &+ 11] == 0, bytes[start &+ 12] == 0 else { return nil }
                    width = decodedWidth
                    height = decodedHeight
                    sawIHDR = true
                case 0x49444154:
                    guard sawIHDR else { return nil }
                    if !multiIDAT && singleIDATRange == nil {
                        guard length <= maxCompressedBytes else { return nil }
                        singleIDATRange = start..<(start &+ length)
                    } else {
                        if !multiIDAT, let first = singleIDATRange {
                            guard length <= maxCompressedBytes - first.count else { return nil }
                            compressed.reserveCapacity(first.count + length)
                            compressed.append(contentsOf: bytes[first])
                            singleIDATRange = nil
                            multiIDAT = true
                        }
                        guard length <= maxCompressedBytes - compressed.count else { return nil }
                        compressed.append(contentsOf: bytes[start..<(start &+ length)])
                    }
                case 0x49454E44:
                    guard sawIHDR, length == 0 else { return nil }
                    if !multiIDAT, let range = singleIDATRange, let base = bytes.baseAddress {
                        return unfilter(UnsafeBufferPointer(start: base + range.lowerBound, count: range.count),
                                        width: width, height: height)
                    }
                    return compressed.withUnsafeBufferPointer { unfilter($0, width: width, height: height) }
                default:
                    break
                }
                offset = start &+ length &+ 4
            }
            return nil
        }
    }

    private static func unfilter(_ zlib: UnsafeBufferPointer<UInt8>, width: Int, height: Int) -> Pixels? {
        guard width > 0, height > 0, zlib.count > 6, let srcBase = zlib.baseAddress else { return nil }
        let cmf = srcBase[0]
        let flg = srcBase[1]
        guard cmf & 0x0F == 8, (cmf >> 4) <= 7,
              flg & 0x20 == 0,
              ((UInt16(cmf) << 8) | UInt16(flg)) % 31 == 0 else { return nil }
        let rowBytes = width &* 4
        let stride = rowBytes &+ 1
        let expected = height &* stride
        var written = 0
        let filtered = [UInt8](unsafeUninitializedCapacity: expected &+ 1) { dst, initializedCount in
            guard let dstBase = dst.baseAddress else { initializedCount = 0; return }
            written = compression_decode_buffer(dstBase, expected &+ 1, srcBase + 2,
                                                zlib.count &- 6, nil, COMPRESSION_ZLIB)
            initializedCount = min(written, expected &+ 1)
        }
        guard written == expected else { return nil }
        let trailer = zlib.count &- 4
        let expectedAdler = UInt32(srcBase[trailer]) << 24
            | UInt32(srcBase[trailer &+ 1]) << 16
            | UInt32(srcBase[trailer &+ 2]) << 8
            | UInt32(srcBase[trailer &+ 3])
        var validFilter = true
        let rgba: [UInt8] = filtered.withUnsafeBufferPointer { filtBuf in
            guard let fBase = filtBuf.baseAddress else { validFilter = false; return [] }
            guard adler32(fBase, count: expected) == expectedAdler else { validFilter = false; return [] }
            return [UInt8](unsafeUninitializedCapacity: height &* rowBytes) { outBuf, initializedCount in
                guard let dstBase = outBuf.baseAddress else { validFilter = false; initializedCount = 0; return }
                var y = 0
                while y < height {
                    let fRow = fBase + y &* stride
                    let filter = fRow[0]
                    let src = fRow + 1
                    let dst = dstBase + y &* rowBytes
                    let prev = y > 0 ? dst - rowBytes : dst
                    switch filter {
                    case 0:
                        memcpy(dst, src, rowBytes)
                    case 1:
                        dst[0] = src[0]; dst[1] = src[1]; dst[2] = src[2]; dst[3] = src[3]
                        var x = 4
                        while x < rowBytes {
                            dst[x] = src[x] &+ dst[x &- 4]
                            x &+= 1
                        }
                    case 2:
                        if y == 0 {
                            memcpy(dst, src, rowBytes)
                        } else {
                            var x = 0
                            while x < rowBytes {
                                dst[x] = src[x] &+ prev[x]
                                x &+= 1
                            }
                        }
                    case 3:
                        if y == 0 {
                            dst[0] = src[0]; dst[1] = src[1]; dst[2] = src[2]; dst[3] = src[3]
                            var x = 4
                            while x < rowBytes {
                                dst[x] = src[x] &+ (dst[x &- 4] >> 1)
                                x &+= 1
                            }
                        } else {
                            dst[0] = src[0] &+ (prev[0] >> 1)
                            dst[1] = src[1] &+ (prev[1] >> 1)
                            dst[2] = src[2] &+ (prev[2] >> 1)
                            dst[3] = src[3] &+ (prev[3] >> 1)
                            var x = 4
                            while x < rowBytes {
                                let avg = UInt8((UInt16(dst[x &- 4]) &+ UInt16(prev[x])) >> 1)
                                dst[x] = src[x] &+ avg
                                x &+= 1
                            }
                        }
                    case 4:
                        if y == 0 {
                            dst[0] = src[0]; dst[1] = src[1]; dst[2] = src[2]; dst[3] = src[3]
                            var x = 4
                            while x < rowBytes {
                                dst[x] = src[x] &+ dst[x &- 4]
                                x &+= 1
                            }
                        } else {
                            dst[0] = src[0] &+ prev[0]
                            dst[1] = src[1] &+ prev[1]
                            dst[2] = src[2] &+ prev[2]
                            dst[3] = src[3] &+ prev[3]
                            var x = 4
                            while x < rowBytes {
                                let a = Int(dst[x &- 4])
                                let b = Int(prev[x])
                                let c = Int(prev[x &- 4])
                                let p = a &+ b &- c
                                let pa = abs(p &- a)
                                let pb = abs(p &- b)
                                let pc = abs(p &- c)
                                let pred = (pa <= pb && pa <= pc) ? a : (pb <= pc ? b : c)
                                dst[x] = src[x] &+ UInt8(truncatingIfNeeded: pred)
                                x &+= 1
                            }
                        }
                    default:
                        validFilter = false
                        initializedCount = 0
                        return
                    }
                    y &+= 1
                }
                initializedCount = height &* rowBytes
            }
        }
        guard validFilter else { return nil }
        return Pixels(width: width, height: height, rgba: rgba)
    }

    private static func adler32(_ bytes: UnsafePointer<UInt8>, count: Int) -> UInt32 {
        let modulus: UInt64 = 65_521
        let weights = SIMD16<UInt32>(16, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1)
        let raw = UnsafeRawPointer(bytes)
        var s1: UInt64 = 1
        var s2: UInt64 = 0
        var index = 0
        while index < count {
            let remaining = count &- index
            let vecChunks = min(remaining >> 4, 347)
            if vecChunks > 0 {
                var vS1 = SIMD16<UInt32>.zero
                var vPS = SIMD16<UInt32>.zero
                var c = 0
                while c < vecChunks {
                    let chunk = raw.loadUnaligned(fromByteOffset: index, as: SIMD16<UInt8>.self)
                    vPS &+= vS1
                    vS1 &+= SIMD16<UInt32>(truncatingIfNeeded: chunk)
                    index &+= 16
                    c &+= 1
                }
                let sumS1 = UInt64(vS1.wrappedSum())
                let sumPS = UInt64(vPS.wrappedSum())
                let weighted = UInt64((vS1 &* weights).wrappedSum())
                s2 &+= UInt64(vecChunks &* 16) &* s1 &+ (sumPS << 4) &+ weighted
                s1 &+= sumS1
                s1 %= modulus
                s2 %= modulus
            } else {
                while index < count {
                    s1 &+= UInt64(bytes[index])
                    s2 &+= s1
                    index &+= 1
                }
                s1 %= modulus
                s2 %= modulus
            }
        }
        return UInt32((s2 << 16) | s1)
    }
}
