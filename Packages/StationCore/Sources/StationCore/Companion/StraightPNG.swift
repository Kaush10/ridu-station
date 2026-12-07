import Compression
import Foundation

/// Reads an 8-bit RGBA, non-interlaced PNG's scanlines as straight RGBA, exactly as stored. ImageIO cannot promise
/// that: iOS decodes PNGs premultiplied, which rounds low-alpha colour and breaks thresholds tuned on straight bytes.
nonisolated enum StraightPNG {
    struct Pixels: Equatable {
        let width: Int
        let height: Int
        /// Tightly packed RGBA rows.
        let rgba: [UInt8]
    }

    static func decode(_ data: Data) -> Pixels? {
        let bytes = [UInt8](data)
        guard bytes.count > 8, bytes[0..<8] == [137, 80, 78, 71, 13, 10, 26, 10] else { return nil }
        var offset = 8
        var width = 0
        var height = 0
        var compressed = [UInt8]()
        while offset + 8 <= bytes.count {
            let length = Int(bytes[offset]) << 24 | Int(bytes[offset + 1]) << 16 | Int(bytes[offset + 2]) << 8
                | Int(bytes[offset + 3])
            let type = String(decoding: bytes[(offset + 4)..<(offset + 8)], as: UTF8.self)
            let start = offset + 8
            guard length >= 0, start + length + 4 <= bytes.count else { return nil }
            let body = bytes[start..<(start + length)]
            switch type {
            case "IHDR":
                guard length == 13 else { return nil }
                let b = Array(body)
                width = Int(b[0]) << 24 | Int(b[1]) << 16 | Int(b[2]) << 8 | Int(b[3])
                height = Int(b[4]) << 24 | Int(b[5]) << 16 | Int(b[6]) << 8 | Int(b[7])
                // Bit depth 8, colour type 6 (RGBA), deflate, adaptive filtering, no interlace.
                guard b[8] == 8, b[9] == 6, b[10] == 0, b[11] == 0, b[12] == 0,
                      (1...8192).contains(width), (1...8192).contains(height) else { return nil }
            case "IDAT":
                compressed.append(contentsOf: body)
            case "IEND":
                return unfilter(compressed, width: width, height: height)
            default:
                break
            }
            offset = start + length + 4
        }
        return nil
    }

    private static func unfilter(_ zlib: [UInt8], width: Int, height: Int) -> Pixels? {
        // A zlib stream: a 2-byte header, raw deflate, a 4-byte Adler-32. Compression's ZLIB is the raw deflate.
        guard width > 0, height > 0, zlib.count > 6, zlib[0] & 0x0F == 8 else { return nil }
        let rowBytes = width * 4
        let expected = height * (rowBytes + 1)
        var filtered = [UInt8](repeating: 0, count: expected)
        let written = zlib.withUnsafeBufferPointer { source in
            filtered.withUnsafeMutableBufferPointer { destination in
                compression_decode_buffer(destination.baseAddress!, expected, source.baseAddress! + 2,
                                          source.count - 6, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expected else { return nil }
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
}
