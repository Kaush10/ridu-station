import CryptoKit
import Foundation

public struct HoYoLABDynamicSecret: Sendable {
    // HoYoLAB overseas web DS salt (genshin.py constants.DS_SALT[OVERSEAS]).
    static let salt = "6s25p5ox5y14umn1p61aqyyvbvvl3lrt"

    private let now: @Sendable () -> Date
    private let nonce: @Sendable () -> UInt32

    public init(now: @escaping @Sendable () -> Date = { Date() },
                nonce: @escaping @Sendable () -> UInt32 = { UInt32.random(in: 0...0xFF_FFFF) }) {
        self.now = now
        self.nonce = nonce
    }

    private static let saltPrefix: [UInt8] = Array("salt=\(salt)&t=".utf8)
    private static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)

    public func header() -> String {
        let t = Self.clampedTimestamp(now().timeIntervalSince1970)
        let rVal = nonce() & 0xFF_FFFF
        return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 96) { buf in
            guard let base = buf.baseAddress else { return "" }
            var len = 0
            for byte in Self.saltPrefix {
                base[len] = byte
                len &+= 1
            }
            let tStart = len
            len = Self.writeInt64(t, into: base, at: len)
            let tLen = len &- tStart
            base[len] = 0x26; base[len &+ 1] = 0x72; base[len &+ 2] = 0x3D // "&r="
            len &+= 3
            let rStart = len
            base[len]      = Self.hexDigits[Int((rVal >> 20) & 0xF)]
            base[len &+ 1] = Self.hexDigits[Int((rVal >> 16) & 0xF)]
            base[len &+ 2] = Self.hexDigits[Int((rVal >> 12) & 0xF)]
            base[len &+ 3] = Self.hexDigits[Int((rVal >>  8) & 0xF)]
            base[len &+ 4] = Self.hexDigits[Int((rVal >>  4) & 0xF)]
            base[len &+ 5] = Self.hexDigits[Int( rVal        & 0xF)]
            len &+= 6

            var hasher = Insecure.MD5()
            hasher.update(bufferPointer: UnsafeRawBufferPointer(start: base, count: len))
            let digest = hasher.finalize()

            let outLen = tLen &+ 1 &+ 6 &+ 1 &+ 32
            return String(unsafeUninitializedCapacity: outLen) { out in
                guard let dst = out.baseAddress else { return 0 }
                memcpy(dst, base + tStart, tLen)
                var pos = tLen
                dst[pos] = 0x2C // ','
                pos &+= 1
                memcpy(dst + pos, base + rStart, 6)
                pos &+= 6
                dst[pos] = 0x2C // ','
                pos &+= 1
                for byte in digest {
                    dst[pos]      = Self.hexDigits[Int(byte >> 4)]
                    dst[pos &+ 1] = Self.hexDigits[Int(byte & 0x0F)]
                    pos &+= 2
                }
                return outLen
            }
        }
    }

    @inline(__always)
    private static func writeInt64(_ value: Int64, into base: UnsafeMutablePointer<UInt8>, at offset: Int) -> Int {
        var pos = offset
        var v: UInt64
        if value < 0 {
            base[pos] = 0x2D
            pos &+= 1
            v = value.magnitude
        } else {
            v = UInt64(value)
        }
        if v < 10 {
            base[pos] = UInt8(v) &+ 0x30
            return pos &+ 1
        }
        var start = pos
        while v > 0 {
            base[pos] = UInt8(v % 10) &+ 0x30
            pos &+= 1
            v /= 10
        }
        var end = pos &- 1
        while start < end {
            let tmp = base[start]
            base[start] = base[end]
            base[end] = tmp
            start &+= 1
            end &-= 1
        }
        return pos
    }

    private static func clampedTimestamp(_ seconds: TimeInterval) -> Int64 {
        guard !seconds.isNaN else { return 0 }
        let truncated = seconds.rounded(.towardZero)
        if truncated <= Double(Int64.min) { return Int64.min }
        if truncated >= Double(Int64.max) { return Int64.max }
        return Int64(truncated)
    }
}
