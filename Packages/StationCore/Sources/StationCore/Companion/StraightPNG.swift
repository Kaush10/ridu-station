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
            guard raw.count >= signature.count + 12,
                  raw[0..<signature.count].elementsEqual(signature) else { return nil }
            var offset = signature.count
            var width = 0
            var height = 0
            var sawIHDR = false
            var compressed = [UInt8]()
            while offset + 12 <= raw.count {
                let rawLength = UInt32(raw[offset]) << 24
                    | UInt32(raw[offset + 1]) << 16
                    | UInt32(raw[offset + 2]) << 8
                    | UInt32(raw[offset + 3])
                guard rawLength <= UInt32(Int32.max) else { return nil }
                let length = Int(rawLength)
                guard length <= raw.count - offset - 12 else { return nil }
                let type = String(decoding: raw[(offset + 4)..<(offset + 8)], as: UTF8.self)
                let start = offset + 8
                if offset == signature.count, type != "IHDR" { return nil }
                switch type {
                case "IHDR":
                    guard !sawIHDR, offset == signature.count, length == 13 else { return nil }
                    let rawWidth = UInt32(raw[start]) << 24
                        | UInt32(raw[start + 1]) << 16
                        | UInt32(raw[start + 2]) << 8
                        | UInt32(raw[start + 3])
                    let rawHeight = UInt32(raw[start + 4]) << 24
                        | UInt32(raw[start + 5]) << 16
                        | UInt32(raw[start + 6]) << 8
                        | UInt32(raw[start + 7])
                    guard rawWidth >= 1, rawWidth <= UInt32(maxDimension),
                          rawHeight >= 1, rawHeight <= UInt32(maxDimension) else { return nil }
                    let decodedWidth = Int(rawWidth)
                    let decodedHeight = Int(rawHeight)
                    let (pixelCount, overflow) = decodedWidth.multipliedReportingOverflow(by: decodedHeight)
                    // Bit depth 8, colour type 6 (RGBA), deflate, adaptive filtering, no interlace.
                    guard !overflow, pixelCount <= maxPixelCount,
                          raw[start + 8] == 8, raw[start + 9] == 6,
                          raw[start + 10] == 0, raw[start + 11] == 0, raw[start + 12] == 0 else { return nil }
                    width = decodedWidth
                    height = decodedHeight
                    sawIHDR = true
                case "IDAT":
                    guard sawIHDR, length <= maxCompressedBytes - compressed.count else { return nil }
                    compressed.append(contentsOf: raw[start..<(start + length)])
                case "IEND":
                    guard sawIHDR, length == 0 else { return nil }
                    return unfilter(compressed, width: width, height: height)
                default:
                    break
                }
                offset = start + length + 4
            }
            return nil
        }
    }

    private static func unfilter(_ zlib: [UInt8], width: Int, height: Int) -> Pixels? {
        // A zlib stream: a 2-byte RFC 1950 header, raw deflate, and a 4-byte big-endian Adler-32.
        guard width > 0, height > 0, zlib.count > 6 else { return nil }
        let cmf = zlib[0]
        let flg = zlib[1]
        guard cmf & 0x0F == 8, (cmf >> 4) <= 7,
              flg & 0x20 == 0,
              ((UInt16(cmf) << 8) | UInt16(flg)) % 31 == 0 else { return nil }
        let rowBytes = width * 4
        let expected = height * (rowBytes + 1)
        var filtered = [UInt8](repeating: 0, count: expected + 1)
        let written = zlib.withUnsafeBufferPointer { source in
            filtered.withUnsafeMutableBufferPointer { destination in
                guard let srcBase = source.baseAddress, let dstBase = destination.baseAddress else { return 0 }
                return compression_decode_buffer(dstBase, expected + 1, srcBase + 2,
                                                 source.count - 6, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expected else { return nil }
        let trailer = zlib.count - 4
        let expectedAdler = UInt32(zlib[trailer]) << 24
            | UInt32(zlib[trailer + 1]) << 16
            | UInt32(zlib[trailer + 2]) << 8
            | UInt32(zlib[trailer + 3])
        guard adler32(filtered, count: expected) == expectedAdler else { return nil }
        var rgba = [UInt8](repeating: 0, count: height * rowBytes)
        for y in 0..<height {
            let filter = filtered[y * (rowBytes + 1)]
            let input = y * (rowBytes + 1) + 1
            let row = y * rowBytes
            for x in 0..<rowBytes {
                let raw = Int(filtered[input + x])
                let left = x >= 4 ? Int(rgba[row + x - 4]) : 0
                let up = y > 0 ? Int(rgba[row - rowBytes + x]) : 0
                let upLeft = x >= 4 && y > 0 ? Int(rgba[row - rowBytes + x - 4]) : 0
                let predictor: Int
                switch filter {
                case 0: predictor = 0
                case 1: predictor = left
                case 2: predictor = up
                case 3: predictor = (left + up) / 2
                case 4:
                    let estimate = left + up - upLeft
                    let toLeft = abs(estimate - left)
                    let toUp = abs(estimate - up)
                    let toUpLeft = abs(estimate - upLeft)
                    predictor = toLeft <= toUp && toLeft <= toUpLeft ? left : (toUp <= toUpLeft ? up : upLeft)
                default: return nil
                }
                rgba[row + x] = UInt8(truncatingIfNeeded: raw + predictor)
            }
        }
        return Pixels(width: width, height: height, rgba: rgba)
    }

    private static func adler32(_ bytes: [UInt8], count: Int) -> UInt32 {
        let modulus: UInt32 = 65_521
        let blockSize = 4096
        var s1: UInt32 = 1
        var s2: UInt32 = 0
        var index = 0
        while index < count {
            let end = min(index + blockSize, count)
            while index < end {
                s1 += UInt32(bytes[index])
                s2 += s1
                index += 1
            }
            s1 %= modulus
            s2 %= modulus
        }
        return (s2 << 16) | s1
    }
}
