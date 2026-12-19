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

    public func header() -> String {
        let t = Self.clampedTimestamp(now().timeIntervalSince1970)
        let r = String(format: "%06x", nonce() & 0xFF_FFFF)
        let digest = Insecure.MD5.hash(data: Data("salt=\(Self.salt)&t=\(t)&r=\(r)".utf8))
        return "\(t),\(r),\(digest.map { String(format: "%02x", $0) }.joined())"
    }

    private static func clampedTimestamp(_ seconds: TimeInterval) -> Int64 {
        guard !seconds.isNaN else { return 0 }
        let truncated = seconds.rounded(.towardZero)
        if truncated <= Double(Int64.min) { return Int64.min }
        if truncated >= Double(Int64.max) { return Int64.max }
        return Int64(truncated)
    }
}
