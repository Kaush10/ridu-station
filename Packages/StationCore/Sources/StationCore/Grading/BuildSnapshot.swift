import CryptoKit
import Foundation

public struct BuildSnapshot: Hashable, Codable, Sendable {
    public struct Numbers: Hashable, Codable, Sendable {
        public let effectiveRolls: Double
        public let calibratedCeiling: Double
        public let score: Double
        public let tier: BuildGrade.Tier
        public let precision: RollPrecision

        init(_ report: BuildGrade.Report) {
            effectiveRolls = report.effectiveRolls
            calibratedCeiling = report.calibratedCeiling
            score = report.score
            tier = report.tier
            precision = report.precision
        }
    }

    public let agentID: AgentID
    public let takenAt: Date
    public let contentHash: String
    public let numbers: Numbers?
    /// The build as read; nil in archives written before Wave 3, whose diffs then show only the numbers.
    public let build: AgentBuild?

    public init(build: AgentBuild, grade: BuildGrade, takenAt: Date) {
        agentID = build.agentID
        self.takenAt = takenAt
        contentHash = Self.contentHash(of: build)
        numbers = grade.report.map(Numbers.init)
        self.build = build
    }

    private static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)

    public static func contentHash(of build: AgentBuild) -> String {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(512)
        appendCanonicalBytes(of: build, to: &bytes)
        let digest = SHA256.hash(data: bytes)
        var hex = [UInt8](repeating: 0, count: 64)
        var outIdx = 0
        for byte in digest {
            hex[outIdx] = hexDigits[Int(byte >> 4)]
            hex[outIdx &+ 1] = hexDigits[Int(byte & 0x0F)]
            outIdx &+= 2
        }
        return String(decoding: hex, as: UTF8.self)
    }

    private static func appendCanonicalBytes(of build: AgentBuild, to out: inout [UInt8]) {
        out.append(contentsOf: "engine ".utf8)
        if let engine = build.engine {
            appendInt(engine.id, to: &out); out.append(0x20)
            if let rarity = engine.rarity {
                out.append(contentsOf: rarity.rawValue.utf8)
            } else {
                out.append(0x2D) // '-'
            }
            out.append(0x20)
            appendInt(engine.level, to: &out); out.append(0x20)
            appendInt(engine.modification, to: &out); out.append(0x20)
            appendInt(engine.refinement, to: &out)
        } else {
            out.append(0x2D)
        }
        out.append(0x0A)
        for disc in build.discs {
            appendCanonicalBytes(of: disc, to: &out)
            out.append(0x0A)
        }
        out.append(contentsOf: "skills ".utf8)
        if !build.skills.isEmpty {
            let sortedSkills = build.skills.sorted { $0.key.rawValue < $1.key.rawValue }
            for (idx, entry) in sortedSkills.enumerated() {
                if idx > 0 { out.append(0x20) }
                out.append(contentsOf: entry.key.rawValue.utf8)
                out.append(0x3A) // ':'
                appendInt(entry.value, to: &out)
            }
        }
    }

    private static func appendCanonicalBytes(of disc: DriveDisc, to out: inout [UInt8]) {
        out.append(contentsOf: "disc ".utf8)
        appendInt(disc.slot.rawValue, to: &out); out.append(0x20)
        appendInt(disc.setID, to: &out); out.append(0x20)
        if let rarity = disc.rarity {
            out.append(contentsOf: rarity.rawValue.utf8)
        } else {
            out.append(0x2D)
        }
        out.append(0x20)
        appendInt(disc.level, to: &out); out.append(0x20)
        appendToken(disc.main, to: &out)
        let subCount = disc.subs.count
        if subCount == 1 {
            out.append(0x20)
            appendToken(disc.subs[0].amount, to: &out)
        } else if subCount > 1 {
            var subs = disc.subs.map(\.amount)
            subs.sort { $0.stat.rawValue < $1.stat.rawValue }
            for sub in subs {
                out.append(0x20)
                appendToken(sub, to: &out)
            }
        }
    }

    @inline(__always)
    private static func appendToken(_ amount: StatAmount, to out: inout [UInt8]) {
        out.append(contentsOf: amount.stat.rawValue.utf8)
        out.append(0x3A)
        if let scaled = Int64(exactly: (amount.value * 10_000).rounded()) {
            appendInt64(scaled, to: &out)
        } else if amount.value.isNaN {
            out.append(contentsOf: "nan".utf8)
        } else {
            out.append(0x30); out.append(0x78) // "0x"
            out.append(contentsOf: String(amount.value.bitPattern, radix: 16).utf8)
        }
    }

    @inline(__always)
    private static func appendInt(_ value: Int, to out: inout [UInt8]) {
        appendInt64(Int64(value), to: &out)
    }

    @inline(__always)
    private static func appendInt64(_ value: Int64, to out: inout [UInt8]) {
        var v: UInt64
        if value < 0 {
            out.append(0x2D)
            v = value.magnitude
        } else {
            v = UInt64(value)
        }
        if v < 10 {
            out.append(UInt8(v) &+ 0x30)
            return
        }
        var buf: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                  UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                  UInt8, UInt8, UInt8, UInt8) = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        var idx = 20
        withUnsafeMutableBytes(of: &buf) { raw in
            while v > 0 {
                idx &-= 1
                raw[idx] = UInt8(v % 10) &+ 0x30
                v /= 10
            }
            out.append(contentsOf: raw[idx..<20])
        }
    }

    /// Allocation-free check matching `canonicalText(of: lhs) == canonicalText(of: rhs)`.
    static func hasSameCanonicalDisc(_ lhs: DriveDisc, _ rhs: DriveDisc) -> Bool {
        guard lhs.slot == rhs.slot, lhs.setID == rhs.setID, lhs.rarity == rhs.rarity, lhs.level == rhs.level,
              hasSameCanonicalAmount(lhs.main, rhs.main), lhs.subs.count == rhs.subs.count else {
            return false
        }
        let n = lhs.subs.count
        if n == 0 { return true }
        var matched: UInt8 = 0
        for i in 0..<n {
            let a = lhs.subs[i].amount
            var found = false
            for j in 0..<n where (matched & (1 << j)) == 0 {
                if hasSameCanonicalAmount(a, rhs.subs[j].amount) {
                    matched |= 1 << j
                    found = true
                    break
                }
            }
            if !found { return false }
        }
        return true
    }

    @inline(__always)
    private static func hasSameCanonicalAmount(_ lhs: StatAmount, _ rhs: StatAmount) -> Bool {
        guard lhs.stat == rhs.stat else { return false }
        let lScaled = Int64(exactly: (lhs.value * 10_000).rounded())
        let rScaled = Int64(exactly: (rhs.value * 10_000).rounded())
        if let l = lScaled, let r = rScaled { return l == r }
        if lScaled != nil || rScaled != nil { return false }
        if lhs.value.isNaN && rhs.value.isNaN { return true }
        return lhs.value.bitPattern == rhs.value.bitPattern
    }

    static func canonicalText(of build: AgentBuild) -> String {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(512)
        appendCanonicalBytes(of: build, to: &bytes)
        return String(decoding: bytes, as: UTF8.self)
    }

    static func canonicalText(of disc: DriveDisc) -> String {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(128)
        appendCanonicalBytes(of: disc, to: &bytes)
        return String(decoding: bytes, as: UTF8.self)
    }
}
