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
        init(effectiveRolls: Double, calibratedCeiling: Double, score: Double,
             tier: BuildGrade.Tier, precision: RollPrecision) {
            self.effectiveRolls = effectiveRolls
            self.calibratedCeiling = calibratedCeiling
            self.score = score
            self.tier = tier
            self.precision = precision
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

    init(decodedAgentID: AgentID, takenAt: Date, contentHash: String, numbers: Numbers?, build: AgentBuild?) {
        agentID = decodedAgentID
        self.takenAt = takenAt
        self.contentHash = contentHash
        self.numbers = numbers
        self.build = build
    }

    private static let hexDigits: StaticString = "0123456789abcdef"
    private static let digitPairs: StaticString =
        "00010203040506070809101112131415161718192021222324252627282930313233343536373839404142434445464748495051525354555657585960616263646566676869707172737475767778798081828384858687888990919293949596979899"

    private protocol CanonicalByteSink {
        mutating func consume(_ buffer: UnsafeRawBufferPointer)
    }

    private struct SHA256Sink: CanonicalByteSink {
        var hasher = SHA256()

        @inline(__always)
        mutating func consume(_ buffer: UnsafeRawBufferPointer) {
            hasher.update(bufferPointer: buffer)
        }
    }

    private struct ArrayByteSink: CanonicalByteSink {
        var bytes: [UInt8]

        init(reserveCapacity capacity: Int) {
            bytes = []
            bytes.reserveCapacity(capacity)
        }

        @inline(__always)
        mutating func consume(_ buffer: UnsafeRawBufferPointer) {
            bytes.append(contentsOf: buffer.bindMemory(to: UInt8.self))
        }
    }

    /// Fixed-capacity stack byte writer shared by `contentHash(of:)` and `canonicalText(of:)`.
    private struct CanonicalByteWriter<Sink: CanonicalByteSink> {
        let base: UnsafeMutablePointer<UInt8>
        let capacity: Int
        var count = 0
        var sink: Sink

        init(base: UnsafeMutablePointer<UInt8>, capacity: Int, sink: Sink) {
            self.base = base
            self.capacity = capacity
            self.sink = sink
        }

        @inline(__always)
        mutating func flush() {
            if count > 0 {
                sink.consume(UnsafeRawBufferPointer(start: base, count: count))
                count = 0
            }
        }

        @inline(__always)
        mutating func ensure(_ needed: Int) {
            if count &+ needed > capacity { flush() }
        }

        @inline(__always)
        mutating func writeByte(_ b: UInt8) {
            ensure(1)
            base[count] = b
            count &+= 1
        }

        @inline(__always)
        mutating func writeByteUnchecked(_ b: UInt8) {
            base[count] = b
            count &+= 1
        }

        @inline(__always)
        mutating func writeStaticUnchecked(_ s: StaticString) {
            let len = s.utf8CodeUnitCount
            let src = s.utf8Start
            let dst = base + count
            if len <= 16 {
                var i = 0
                while i < len {
                    dst[i] = src[i]
                    i &+= 1
                }
            } else {
                memcpy(dst, src, len)
            }
            count &+= len
        }

        @inline(__always)
        mutating func writeStatic(_ s: StaticString) {
            let len = s.utf8CodeUnitCount
            ensure(len)
            writeStaticUnchecked(s)
        }

        @inline(__always)
        mutating func writeInt(_ value: Int) {
            writeInt64(Int64(value))
        }

        @inline(__always)
        mutating func writeInt64Unchecked(_ value: Int64) {
            var v: UInt64
            if value < 0 {
                base[count] = 0x2D
                count &+= 1
                v = value.magnitude
            } else {
                v = UInt64(value)
            }
            if v < 10 {
                base[count] = UInt8(v) &+ 0x30
                count &+= 1
                return
            }
            let pairs = BuildSnapshot.digitPairs.utf8Start
            if v < 100 {
                let idx = Int(v) &* 2
                base[count] = pairs[idx]
                base[count &+ 1] = pairs[idx &+ 1]
                count &+= 2
                return
            }
            if v < 10_000 {
                let hi = Int(v / 100)
                let lo = Int(v &- UInt64(hi &* 100)) &* 2
                if hi >= 10 {
                    let hIdx = hi &* 2
                    base[count] = pairs[hIdx]
                    base[count &+ 1] = pairs[hIdx &+ 1]
                    base[count &+ 2] = pairs[lo]
                    base[count &+ 3] = pairs[lo &+ 1]
                    count &+= 4
                } else {
                    base[count] = UInt8(hi) &+ 0x30
                    base[count &+ 1] = pairs[lo]
                    base[count &+ 2] = pairs[lo &+ 1]
                    count &+= 3
                }
                return
            }
            var start = count
            while v >= 100 {
                let q = v / 100
                let rem = Int(v &- q &* 100) &* 2
                base[count] = pairs[rem &+ 1]
                base[count &+ 1] = pairs[rem]
                count &+= 2
                v = q
            }
            if v >= 10 {
                let idx = Int(v) &* 2
                base[count] = pairs[idx &+ 1]
                base[count &+ 1] = pairs[idx]
                count &+= 2
            } else if v > 0 {
                base[count] = UInt8(v) &+ 0x30
                count &+= 1
            }
            var end = count &- 1
            while start < end {
                let tmp = base[start]
                base[start] = base[end]
                base[end] = tmp
                start &+= 1
                end &-= 1
            }
        }

        @inline(__always)
        mutating func writeInt64(_ value: Int64) {
            ensure(21)
            writeInt64Unchecked(value)
        }

        @inline(__always)
        mutating func writeRarityUnchecked(_ rarity: Rarity?) {
            switch rarity {
            case .s: writeByteUnchecked(0x53)
            case .a: writeByteUnchecked(0x41)
            case .b: writeByteUnchecked(0x42)
            case .unknown: writeByteUnchecked(0x3F)
            case nil: writeByteUnchecked(0x2D)
            }
        }

        @inline(__always)
        mutating func writeRarity(_ rarity: Rarity?) {
            ensure(1)
            writeRarityUnchecked(rarity)
        }

        @inline(__always)
        mutating func writeTokenUnchecked(_ amount: StatAmount) {
            writeStaticUnchecked(amount.stat.rawValueStaticUTF8)
            writeByteUnchecked(0x3A)
            if let scaled = Int64(exactly: (amount.value * 10_000).rounded()) {
                writeInt64Unchecked(scaled)
            } else if amount.value.isNaN {
                writeStaticUnchecked("nan")
            } else {
                writeByteUnchecked(0x30); writeByteUnchecked(0x78)
                let hex = String(amount.value.bitPattern, radix: 16)
                for b in hex.utf8 { writeByteUnchecked(b) }
            }
        }

        @inline(__always)
        mutating func writeToken(_ amount: StatAmount) {
            ensure(44)
            writeTokenUnchecked(amount)
        }

        mutating func writeDisc(_ disc: DriveDisc) {
            let subCount = disc.subs.count
            if subCount <= 4 {
                ensure(280)
                writeStaticUnchecked("disc ")
                writeInt64Unchecked(Int64(disc.slot.rawValue)); writeByteUnchecked(0x20)
                writeInt64Unchecked(Int64(disc.setID)); writeByteUnchecked(0x20)
                writeRarityUnchecked(disc.rarity); writeByteUnchecked(0x20)
                writeInt64Unchecked(Int64(disc.level)); writeByteUnchecked(0x20)
                writeTokenUnchecked(disc.main)
                if subCount == 1 {
                    writeByteUnchecked(0x20)
                    writeTokenUnchecked(disc.subs[0].amount)
                } else if subCount > 1 {
                    var s0 = disc.subs[0].amount
                    var s1 = disc.subs[1].amount
                    if s1.stat.rawValueOrder < s0.stat.rawValueOrder { swap(&s0, &s1) }
                    if subCount == 2 {
                        writeByteUnchecked(0x20); writeTokenUnchecked(s0)
                        writeByteUnchecked(0x20); writeTokenUnchecked(s1)
                    } else if subCount == 3 {
                        var s2 = disc.subs[2].amount
                        if s2.stat.rawValueOrder < s1.stat.rawValueOrder { swap(&s1, &s2) }
                        if s1.stat.rawValueOrder < s0.stat.rawValueOrder { swap(&s0, &s1) }
                        writeByteUnchecked(0x20); writeTokenUnchecked(s0)
                        writeByteUnchecked(0x20); writeTokenUnchecked(s1)
                        writeByteUnchecked(0x20); writeTokenUnchecked(s2)
                    } else {
                        var s2 = disc.subs[2].amount
                        var s3 = disc.subs[3].amount
                        if s2.stat.rawValueOrder < s1.stat.rawValueOrder { swap(&s1, &s2) }
                        if s1.stat.rawValueOrder < s0.stat.rawValueOrder { swap(&s0, &s1) }
                        if s3.stat.rawValueOrder < s2.stat.rawValueOrder { swap(&s2, &s3) }
                        if s2.stat.rawValueOrder < s1.stat.rawValueOrder { swap(&s1, &s2) }
                        if s1.stat.rawValueOrder < s0.stat.rawValueOrder { swap(&s0, &s1) }
                        writeByteUnchecked(0x20); writeTokenUnchecked(s0)
                        writeByteUnchecked(0x20); writeTokenUnchecked(s1)
                        writeByteUnchecked(0x20); writeTokenUnchecked(s2)
                        writeByteUnchecked(0x20); writeTokenUnchecked(s3)
                    }
                }
                return
            }
            writeStatic("disc ")
            writeInt(disc.slot.rawValue); writeByte(0x20)
            writeInt(disc.setID); writeByte(0x20)
            writeRarity(disc.rarity); writeByte(0x20)
            writeInt(disc.level); writeByte(0x20)
            writeToken(disc.main)
            var subs = disc.subs.map(\.amount)
            subs.sort { $0.stat.rawValueOrder < $1.stat.rawValueOrder }
            for sub in subs {
                writeByte(0x20)
                writeToken(sub)
            }
        }

        mutating func writeBuild(_ build: AgentBuild) {
            ensure(128)
            writeStaticUnchecked("engine ")
            if let engine = build.engine {
                writeInt64Unchecked(Int64(engine.id)); writeByteUnchecked(0x20)
                writeRarityUnchecked(engine.rarity); writeByteUnchecked(0x20)
                writeInt64Unchecked(Int64(engine.level)); writeByteUnchecked(0x20)
                writeInt64Unchecked(Int64(engine.modification)); writeByteUnchecked(0x20)
                writeInt64Unchecked(Int64(engine.refinement))
            } else {
                writeByteUnchecked(0x2D)
            }
            writeByteUnchecked(0x0A)
            for disc in build.discs {
                writeDisc(disc)
                writeByte(0x0A)
            }
            ensure(200)
            writeStaticUnchecked("skills ")
            if !build.skills.isEmpty {
                var sAssist: Int?, sBasic: Int?, sChain: Int?, sCore: Int?, sDodge: Int?, sSpecial: Int?
                for (kind, value) in build.skills {
                    switch kind {
                    case .assist: sAssist = value
                    case .basic: sBasic = value
                    case .chain: sChain = value
                    case .core: sCore = value
                    case .dodge: sDodge = value
                    case .special: sSpecial = value
                    }
                }
                var first = true
                if let v = sAssist {
                    first = false; writeStaticUnchecked("assist"); writeByteUnchecked(0x3A); writeInt64Unchecked(Int64(v))
                }
                if let v = sBasic {
                    if !first { writeByteUnchecked(0x20) }
                    first = false; writeStaticUnchecked("basic"); writeByteUnchecked(0x3A); writeInt64Unchecked(Int64(v))
                }
                if let v = sChain {
                    if !first { writeByteUnchecked(0x20) }
                    first = false; writeStaticUnchecked("chain"); writeByteUnchecked(0x3A); writeInt64Unchecked(Int64(v))
                }
                if let v = sCore {
                    if !first { writeByteUnchecked(0x20) }
                    first = false; writeStaticUnchecked("core"); writeByteUnchecked(0x3A); writeInt64Unchecked(Int64(v))
                }
                if let v = sDodge {
                    if !first { writeByteUnchecked(0x20) }
                    first = false; writeStaticUnchecked("dodge"); writeByteUnchecked(0x3A); writeInt64Unchecked(Int64(v))
                }
                if let v = sSpecial {
                    if !first { writeByteUnchecked(0x20) }
                    writeStaticUnchecked("special"); writeByteUnchecked(0x3A); writeInt64Unchecked(Int64(v))
                }
            }
        }
    }

    public static func contentHash(of build: AgentBuild) -> String {
        let digest = withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 1024) { buf -> SHA256Digest in
            var writer = CanonicalByteWriter(base: buf.baseAddress!, capacity: 1024, sink: SHA256Sink())
            writer.writeBuild(build)
            writer.flush()
            return writer.sink.hasher.finalize()
        }
        return String(unsafeUninitializedCapacity: 64) { buffer in
            let table = hexDigits.utf8Start
            var outIdx = 0
            for byte in digest {
                buffer[outIdx] = table[Int(byte >> 4)]
                buffer[outIdx &+ 1] = table[Int(byte & 0x0F)]
                outIdx &+= 2
            }
            return 64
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
        var sameOrder = true
        var idx = 0
        while idx < n {
            if !hasSameCanonicalAmount(lhs.subs[idx].amount, rhs.subs[idx].amount) {
                sameOrder = false
                break
            }
            idx &+= 1
        }
        if sameOrder { return true }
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
        let bytes = withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 1024) { buf -> [UInt8] in
            var writer = CanonicalByteWriter(base: buf.baseAddress!, capacity: 1024, sink: ArrayByteSink(reserveCapacity: 512))
            writer.writeBuild(build)
            writer.flush()
            return writer.sink.bytes
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    static func canonicalText(of disc: DriveDisc) -> String {
        let bytes = withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 320) { buf -> [UInt8] in
            var writer = CanonicalByteWriter(base: buf.baseAddress!, capacity: 320, sink: ArrayByteSink(reserveCapacity: 128))
            writer.writeDisc(disc)
            writer.flush()
            return writer.sink.bytes
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
