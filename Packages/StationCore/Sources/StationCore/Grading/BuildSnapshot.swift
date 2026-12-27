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
        mutating func writeStatic(_ s: StaticString) {
            let len = s.utf8CodeUnitCount
            ensure(len)
            memcpy(base + count, s.utf8Start, len)
            count &+= len
        }

        @inline(__always)
        mutating func writeInt(_ value: Int) {
            writeInt64(Int64(value))
        }

        @inline(__always)
        mutating func writeInt64(_ value: Int64) {
            ensure(21)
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
            var start = count
            while v > 0 {
                base[count] = UInt8(v % 10) &+ 0x30
                count &+= 1
                v /= 10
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
        mutating func writeRarity(_ rarity: Rarity?) {
            switch rarity {
            case .s: writeByte(0x53)
            case .a: writeByte(0x41)
            case .b: writeByte(0x42)
            case .unknown: writeByte(0x3F)
            case nil: writeByte(0x2D)
            }
        }

        @inline(__always)
        mutating func writeToken(_ amount: StatAmount) {
            writeStatic(amount.stat.rawValueStaticUTF8)
            writeByte(0x3A)
            if let scaled = Int64(exactly: (amount.value * 10_000).rounded()) {
                writeInt64(scaled)
            } else if amount.value.isNaN {
                writeStatic("nan")
            } else {
                writeByte(0x30); writeByte(0x78)
                let hex = String(amount.value.bitPattern, radix: 16)
                for b in hex.utf8 { writeByte(b) }
            }
        }

        mutating func writeDisc(_ disc: DriveDisc) {
            writeStatic("disc ")
            writeInt(disc.slot.rawValue); writeByte(0x20)
            writeInt(disc.setID); writeByte(0x20)
            writeRarity(disc.rarity); writeByte(0x20)
            writeInt(disc.level); writeByte(0x20)
            writeToken(disc.main)
            let subCount = disc.subs.count
            if subCount == 1 {
                writeByte(0x20)
                writeToken(disc.subs[0].amount)
            } else if subCount > 1 && subCount <= 4 {
                var s0 = disc.subs[0].amount
                var s1 = disc.subs[1].amount
                if s1.stat.rawValueOrder < s0.stat.rawValueOrder { swap(&s0, &s1) }
                if subCount == 2 {
                    writeByte(0x20); writeToken(s0)
                    writeByte(0x20); writeToken(s1)
                } else if subCount == 3 {
                    var s2 = disc.subs[2].amount
                    if s2.stat.rawValueOrder < s1.stat.rawValueOrder { swap(&s1, &s2) }
                    if s1.stat.rawValueOrder < s0.stat.rawValueOrder { swap(&s0, &s1) }
                    writeByte(0x20); writeToken(s0)
                    writeByte(0x20); writeToken(s1)
                    writeByte(0x20); writeToken(s2)
                } else {
                    var s2 = disc.subs[2].amount
                    var s3 = disc.subs[3].amount
                    if s2.stat.rawValueOrder < s1.stat.rawValueOrder { swap(&s1, &s2) }
                    if s1.stat.rawValueOrder < s0.stat.rawValueOrder { swap(&s0, &s1) }
                    if s3.stat.rawValueOrder < s2.stat.rawValueOrder { swap(&s2, &s3) }
                    if s2.stat.rawValueOrder < s1.stat.rawValueOrder { swap(&s1, &s2) }
                    if s1.stat.rawValueOrder < s0.stat.rawValueOrder { swap(&s0, &s1) }
                    writeByte(0x20); writeToken(s0)
                    writeByte(0x20); writeToken(s1)
                    writeByte(0x20); writeToken(s2)
                    writeByte(0x20); writeToken(s3)
                }
            } else if subCount > 4 {
                var subs = disc.subs.map(\.amount)
                subs.sort { $0.stat.rawValueOrder < $1.stat.rawValueOrder }
                for sub in subs {
                    writeByte(0x20)
                    writeToken(sub)
                }
            }
        }

        mutating func writeBuild(_ build: AgentBuild) {
            writeStatic("engine ")
            if let engine = build.engine {
                writeInt(engine.id); writeByte(0x20)
                writeRarity(engine.rarity); writeByte(0x20)
                writeInt(engine.level); writeByte(0x20)
                writeInt(engine.modification); writeByte(0x20)
                writeInt(engine.refinement)
            } else {
                writeByte(0x2D)
            }
            writeByte(0x0A)
            for disc in build.discs {
                writeDisc(disc)
                writeByte(0x0A)
            }
            writeStatic("skills ")
            if !build.skills.isEmpty {
                var first = true
                for kind in SkillKind.alphabeticalOrder {
                    guard let value = build.skills[kind] else { continue }
                    if !first { writeByte(0x20) }
                    first = false
                    writeStatic(kind.rawValueStaticUTF8)
                    writeByte(0x3A)
                    writeInt(value)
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
            var outIdx = 0
            for byte in digest {
                buffer[outIdx] = hexDigits[Int(byte >> 4)]
                buffer[outIdx &+ 1] = hexDigits[Int(byte & 0x0F)]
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
        let bytes = withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 256) { buf -> [UInt8] in
            var writer = CanonicalByteWriter(base: buf.baseAddress!, capacity: 256, sink: ArrayByteSink(reserveCapacity: 128))
            writer.writeDisc(disc)
            writer.flush()
            return writer.sink.bytes
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
