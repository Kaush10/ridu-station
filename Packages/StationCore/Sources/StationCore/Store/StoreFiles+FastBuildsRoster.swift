import Foundation

enum FastStoreBuildsRosterCodec {
    static let minDateRef = GameClock.supportedInstants.lowerBound.timeIntervalSinceReferenceDate
    static let maxDateRef = GameClock.supportedInstants.upperBound.timeIntervalSinceReferenceDate
    private static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)
    private static let twoDigits: [UInt8] = Array(
        "0001020304050607080910111213141516171819202122232425262728293031323334353637383940414243444546474849"
        + "5051525354555657585960616263646566676869707172737475767778798081828384858687888990919293949596979899"
    ).map { UInt8($0.asciiValue!) }

    struct SpliceSlot {
        enum Kind {
            case tracks
            case histories
            case rosterBuilds(GameUID)
        }

        let range: Range<Int>
        let indent: Int
        let kind: Kind
    }

    struct ExtractedArchiveSections {
        var replacements: [Range<Int>]
        var histories: [GameUID: PullHistory]?
        var tracks: [GameUID: [AgentID: BuildSnapshotHistory.Track]]?
        var rosterBuilds: [GameUID: [AgentID: AgentRoster.Builds]]?
    }

    struct ByteWriter {
        var buffer: UnsafeMutablePointer<UInt8>
        var capacity: Int
        var count = 0

        init(initialCapacity: Int) {
            let cap = max(256, initialCapacity)
            buffer = .allocate(capacity: cap)
            capacity = cap
        }

        @inline(__always)
        mutating func ensure(_ needed: Int) {
            if count &+ needed <= capacity { return }
            grow(needed)
        }

        private mutating func grow(_ needed: Int) {
            var newCap = capacity &* 2
            while newCap < count &+ needed { newCap &*= 2 }
            let next = UnsafeMutablePointer<UInt8>.allocate(capacity: newCap)
            memcpy(next, buffer, count)
            buffer.deallocate()
            buffer = next
            capacity = newCap
        }

        @inline(__always)
        mutating func byte(_ b: UInt8) {
            ensure(1)
            buffer[count] = b
            count &+= 1
        }

        @inline(__always)
        mutating func bytes(_ src: UnsafePointer<UInt8>, count len: Int) {
            guard len > 0 else { return }
            ensure(len)
            memcpy(buffer + count, src, len)
            count &+= len
        }

        @inline(__always)
        mutating func literal(_ s: StaticString) {
            let len = s.utf8CodeUnitCount
            guard len > 0 else { return }
            ensure(len)
            let dst = buffer + count
            let src = s.utf8Start
            if len <= 16 {
                var k = 0
                while k < len { dst[k] = src[k]; k &+= 1 }
            } else {
                memcpy(dst, src, len)
            }
            count &+= len
        }

        @inline(__always)
        mutating func spaces(_ n: Int) {
            guard n > 0 else { return }
            ensure(n)
            memset(buffer + count, 0x20, n)
            count &+= n
        }

        @inline(__always)
        mutating func newlineIndent(_ n: Int) {
            ensure(n &+ 1)
            buffer[count] = 0x0A
            if n > 0 { memset(buffer + count + 1, 0x20, n) }
            count &+= n &+ 1
        }

        @inline(__always)
        mutating func uint64(_ value: UInt64) {
            ensure(20)
            if value < 10 {
                buffer[count] = UInt8(value) &+ 0x30
                count &+= 1
                return
            }
            if value < 100 {
                let idx = Int(value) &* 2
                buffer[count] = FastStoreBuildsRosterCodec.twoDigits[idx]
                buffer[count &+ 1] = FastStoreBuildsRosterCodec.twoDigits[idx &+ 1]
                count &+= 2
                return
            }
            var v = value
            var tmp: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                      UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)
                = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
            var pos = 20
            withUnsafeMutableBytes(of: &tmp) { raw in
                guard let dst = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                FastStoreBuildsRosterCodec.twoDigits.withUnsafeBufferPointer { tbl in
                    guard let digits = tbl.baseAddress else { return }
                    while v >= 100 {
                        let q = v / 100
                        let r = Int(v &- q &* 100) &* 2
                        pos &-= 2
                        dst[pos] = digits[r]
                        dst[pos &+ 1] = digits[r &+ 1]
                        v = q
                    }
                    if v < 10 {
                        pos &-= 1
                        dst[pos] = UInt8(v) &+ 0x30
                    } else {
                        let r = Int(v) &* 2
                        pos &-= 2
                        dst[pos] = digits[r]
                        dst[pos &+ 1] = digits[r &+ 1]
                    }
                }
                let len = 20 &- pos
                memcpy(buffer + count, dst + pos, len)
                count &+= len
            }
        }

        @inline(__always)
        mutating func int(_ value: Int) {
            if value < 0 {
                byte(0x2D)
                uint64(UInt64(value.magnitude))
            } else {
                uint64(UInt64(value))
            }
        }

        @inline(__always)
        mutating func int64(_ value: Int64) {
            if value < 0 {
                byte(0x2D)
                uint64(UInt64(value.magnitude))
            } else {
                uint64(UInt64(value))
            }
        }

        @inline(__always)
        mutating func double(_ value: Double) -> Bool {
            guard value.isFinite, abs(value) < 1e15 else { return false }
            if value == 0 {
                if value.sign == .minus { literal("-0") } else { byte(0x30) }
                return true
            }
            let trunc = value.rounded(.towardZero)
            if trunc == value, let whole = Int64(exactly: trunc) {
                int64(whole)
                return true
            }
            var s = String(value)
            s.withUTF8 { utf8 in
                if let p = utf8.baseAddress { bytes(p, count: utf8.count) }
            }
            return true
        }

        @inline(__always)
        mutating func gameDate(_ date: Date) -> Bool {
            let ref = date.timeIntervalSinceReferenceDate
            guard ref.isFinite, ref >= FastStoreBuildsRosterCodec.minDateRef,
                  ref < FastStoreBuildsRosterCodec.maxDateRef else { return false }
            return double(ref)
        }

        @inline(__always)
        mutating func quotedString(_ string: String) {
            byte(0x22)
            var s = string
            s.withUTF8 { utf8 in
                guard let base = utf8.baseAddress else { return }
                let len = utf8.count
                var k = 0
                while k < len {
                    let b = base[k]
                    if b == 0x22 || b == 0x5C || b < 0x20 { break }
                    k &+= 1
                }
                if k == len {
                    bytes(base, count: len)
                    return
                }
                if k > 0 { bytes(base, count: k) }
                ensure((len &- k) &* 6)
                while k < len {
                    let b = base[k]
                    if b == 0x22 {
                        buffer[count] = 0x5C; buffer[count &+ 1] = 0x22; count &+= 2
                    } else if b == 0x5C {
                        buffer[count] = 0x5C; buffer[count &+ 1] = 0x5C; count &+= 2
                    } else if b < 0x20 {
                        switch b {
                        case 0x08: buffer[count] = 0x5C; buffer[count &+ 1] = 0x62; count &+= 2
                        case 0x0C: buffer[count] = 0x5C; buffer[count &+ 1] = 0x66; count &+= 2
                        case 0x0A: buffer[count] = 0x5C; buffer[count &+ 1] = 0x6E; count &+= 2
                        case 0x0D: buffer[count] = 0x5C; buffer[count &+ 1] = 0x72; count &+= 2
                        case 0x09: buffer[count] = 0x5C; buffer[count &+ 1] = 0x74; count &+= 2
                        default:
                            buffer[count] = 0x5C; buffer[count &+ 1] = 0x75
                            buffer[count &+ 2] = 0x30; buffer[count &+ 3] = 0x30
                            buffer[count &+ 4] = FastStoreBuildsRosterCodec.hexDigits[Int(b >> 4)]
                            buffer[count &+ 5] = FastStoreBuildsRosterCodec.hexDigits[Int(b & 0x0F)]
                            count &+= 6
                        }
                    } else {
                        buffer[count] = b; count &+= 1
                    }
                    k &+= 1
                }
            }
            byte(0x22)
        }

        mutating func finishAsData() -> Data {
            let ptr = buffer
            let len = count
            return Data(bytesNoCopy: ptr, count: len, deallocator: .custom { raw, _ in
                raw.deallocate()
            })
        }

        mutating func discard() {
            buffer.deallocate()
        }
    }

    static func encodeSpliced(
        into baseData: Data,
        nestedUnder outerKey: StaticString?,
        tracks: [GameUID: [AgentID: BuildSnapshotHistory.Track]],
        histories: [GameUID: PullHistory],
        cachedHistories: Data?,
        cachedHistoriesIndent: Int?,
        captureHistoriesCache: Bool,
        rosterBuilds: [GameUID: [AgentID: AgentRoster.Builds]]
    ) -> (data: Data, historiesIndent: Int?, historiesBytes: Data?)? {
        guard let slots = findEmptySlots(in: baseData, nestedUnder: outerKey,
                                         wantTracks: !tracks.isEmpty,
                                         wantHistories: !histories.isEmpty,
                                         wantRosterUIDs: rosterBuilds) else {
            return nil
        }
        guard !slots.isEmpty else { return nil }

        var estimated = baseData.count
        for agents in tracks.values {
            for track in agents.values {
                estimated &+= track.snapshots.count * 10_500 + 256
            }
        }
        for builds in rosterBuilds.values {
            estimated &+= builds.count * 10_500 + 256
        }
        var totalPulls = 0
        for h in histories.values { totalPulls &+= h.records.count }
        estimated &+= cachedHistories?.count ?? (totalPulls * 240 + histories.count * 48 + 64)

        var writer = ByteWriter(initialCapacity: estimated)
        var encodedHistories: Data?
        var historiesIndent: Int?
        var ok = true

        baseData.withUnsafeBytes { raw in
            guard let basePtr = raw.bindMemory(to: UInt8.self).baseAddress else { ok = false; return }
            var cursor = 0
            for slot in slots {
                if slot.range.lowerBound < cursor { ok = false; return }
                writer.bytes(basePtr + cursor, count: slot.range.lowerBound &- cursor)
                switch slot.kind {
                case .tracks:
                    if !writeTracks(tracks, indent: slot.indent, to: &writer) { ok = false; return }
                case .histories:
                    historiesIndent = slot.indent
                    if let cachedHistories, cachedHistoriesIndent == slot.indent {
                        cachedHistories.withUnsafeBytes { hRaw in
                            if let hp = hRaw.bindMemory(to: UInt8.self).baseAddress {
                                writer.bytes(hp, count: hRaw.count)
                            }
                        }
                        encodedHistories = cachedHistories
                    } else {
                        let start = writer.count
                        if !writeHistories(histories, indent: slot.indent, to: &writer) { ok = false; return }
                        if captureHistoriesCache {
                            encodedHistories = Data(bytes: writer.buffer + start, count: writer.count &- start)
                        }
                    }
                case .rosterBuilds(let uid):
                    guard let agentBuilds = rosterBuilds[uid] else { ok = false; return }
                    if !writeRosterBuilds(agentBuilds, indent: slot.indent, to: &writer) { ok = false; return }
                }
                cursor = slot.range.upperBound
            }
            if cursor < raw.count {
                writer.bytes(basePtr + cursor, count: raw.count &- cursor)
            }
        }
        guard ok else {
            writer.discard()
            return nil
        }
        return (writer.finishAsData(), historiesIndent, encodedHistories)
    }

    private static func sortedAgentIDKeys<V>(_ dict: [AgentID: V]) -> [(id: AgentID, key: String)] {
        dict.keys.map { ($0, String($0.rawValue)) }.sorted { $0.key < $1.key }
    }

    private static func writeTracks(
        _ tracks: [GameUID: [AgentID: BuildSnapshotHistory.Track]],
        indent: Int,
        to w: inout ByteWriter
    ) -> Bool {
        let sortedUIDs = tracks.keys.sorted { $0.rawValue < $1.rawValue }
        guard !sortedUIDs.isEmpty else {
            w.byte(0x7B); w.byte(0x0A); w.newlineIndent(indent); w.byte(0x7D)
            return true
        }
        let uidIndent = indent &+ 2
        let agentIndent = indent &+ 4
        let trackFieldIndent = indent &+ 6
        let snapIndent = indent &+ 8
        w.byte(0x7B)
        for (uIdx, uid) in sortedUIDs.enumerated() {
            guard let agents = tracks[uid] else { continue }
            w.newlineIndent(uidIndent)
            w.quotedString(uid.rawValue)
            w.literal(" : {")
            let sortedAgents = sortedAgentIDKeys(agents)
            if sortedAgents.isEmpty {
                w.byte(0x0A); w.newlineIndent(uidIndent); w.byte(0x7D)
            } else {
                for (aIdx, entry) in sortedAgents.enumerated() {
                    guard let track = agents[entry.id] else { continue }
                    w.newlineIndent(agentIndent)
                    w.byte(0x22); w.quotedRawASCII(entry.key); w.literal("\" : {")
                    var needComma = false
                    if let pin = track.pin {
                        w.newlineIndent(trackFieldIndent)
                        w.literal("\"pin\" : {")
                        w.newlineIndent(snapIndent)
                        w.literal("\"contentHash\" : ")
                        w.quotedString(pin.contentHash)
                        w.byte(0x2C)
                        w.newlineIndent(snapIndent)
                        w.literal("\"takenAt\" : ")
                        guard w.gameDate(pin.takenAt) else { return false }
                        w.newlineIndent(trackFieldIndent)
                        w.byte(0x7D)
                        needComma = true
                    }
                    if needComma { w.byte(0x2C) }
                    w.newlineIndent(trackFieldIndent)
                    w.literal("\"snapshots\" : [")
                    if track.snapshots.isEmpty {
                        w.byte(0x0A); w.newlineIndent(trackFieldIndent); w.byte(0x5D)
                    } else {
                        for (sIdx, snap) in track.snapshots.enumerated() {
                            w.newlineIndent(snapIndent)
                            guard writeBuildSnapshot(snap, indent: snapIndent, to: &w) else { return false }
                            if sIdx &+ 1 < track.snapshots.count { w.byte(0x2C) }
                        }
                        w.newlineIndent(trackFieldIndent)
                        w.byte(0x5D)
                    }
                    w.newlineIndent(agentIndent)
                    w.byte(0x7D)
                    if aIdx &+ 1 < sortedAgents.count { w.byte(0x2C) }
                }
                w.newlineIndent(uidIndent)
                w.byte(0x7D)
            }
            if uIdx &+ 1 < sortedUIDs.count { w.byte(0x2C) }
        }
        w.newlineIndent(indent)
        w.byte(0x7D)
        return true
    }

    private static func writeBuildSnapshot(_ snap: BuildSnapshot, indent: Int, to w: inout ByteWriter) -> Bool {
        let fieldIndent = indent &+ 2
        w.byte(0x7B)
        w.newlineIndent(fieldIndent)
        w.literal("\"agentID\" : ")
        w.int(snap.agentID.rawValue)
        if let build = snap.build {
            w.byte(0x2C)
            w.newlineIndent(fieldIndent)
            w.literal("\"build\" : ")
            guard writeAgentBuild(build, indent: fieldIndent, to: &w) else { return false }
        }
        w.byte(0x2C)
        w.newlineIndent(fieldIndent)
        w.literal("\"contentHash\" : ")
        w.quotedString(snap.contentHash)
        if let numbers = snap.numbers {
            let numIndent = fieldIndent &+ 2
            w.byte(0x2C)
            w.newlineIndent(fieldIndent)
            w.literal("\"numbers\" : {")
            w.newlineIndent(numIndent)
            w.literal("\"calibratedCeiling\" : ")
            guard w.double(numbers.calibratedCeiling) else { return false }
            w.byte(0x2C)
            w.newlineIndent(numIndent)
            w.literal("\"effectiveRolls\" : ")
            guard w.double(numbers.effectiveRolls) else { return false }
            w.byte(0x2C)
            w.newlineIndent(numIndent)
            w.literal("\"precision\" : \"")
            switch numbers.precision {
            case .ungradedHoYoLABOnly: w.literal("ungradedHoYoLABOnly")
            case .inferredFixedStep: w.literal("inferredFixedStep")
            case .exactEnka: w.literal("exactEnka")
            }
            w.literal("\",")
            w.newlineIndent(numIndent)
            w.literal("\"score\" : ")
            guard w.double(numbers.score) else { return false }
            w.byte(0x2C)
            w.newlineIndent(numIndent)
            w.literal("\"tier\" : \"")
            switch numbers.tier {
            case .b: w.byte(0x42)
            case .a: w.byte(0x41)
            case .s: w.byte(0x53)
            case .ss: w.literal("SS")
            case .sss: w.literal("SSS")
            case .god: w.literal("GOD")
            case .zero: w.literal("ZERO")
            }
            w.byte(0x22)
            w.newlineIndent(fieldIndent)
            w.byte(0x7D)
        }
        w.byte(0x2C)
        w.newlineIndent(fieldIndent)
        w.literal("\"takenAt\" : ")
        guard w.gameDate(snap.takenAt) else { return false }
        w.newlineIndent(indent)
        w.byte(0x7D)
        return true
    }

    private static func writeRosterBuilds(
        _ agentBuilds: [AgentID: AgentRoster.Builds],
        indent: Int,
        to w: inout ByteWriter
    ) -> Bool {
        let sortedAgents = sortedAgentIDKeys(agentBuilds)
        guard !sortedAgents.isEmpty else {
            w.byte(0x7B); w.byte(0x0A); w.newlineIndent(indent); w.byte(0x7D)
            return true
        }
        let agentIndent = indent &+ 2
        let srcIndent = indent &+ 4
        let readIndent = indent &+ 6
        w.byte(0x7B)
        for (aIdx, entry) in sortedAgents.enumerated() {
            guard let pair = agentBuilds[entry.id] else { continue }
            w.newlineIndent(agentIndent)
            w.byte(0x22); w.quotedRawASCII(entry.key); w.literal("\" : {")
            var wroteAny = false
            if let enka = pair.enka {
                w.newlineIndent(srcIndent)
                w.literal("\"enka\" : {")
                w.newlineIndent(readIndent)
                w.literal("\"readAt\" : ")
                guard w.gameDate(enka.readAt) else { return false }
                w.byte(0x2C)
                w.newlineIndent(readIndent)
                w.literal("\"value\" : ")
                guard writeAgentBuild(enka.value, indent: readIndent, to: &w) else { return false }
                w.newlineIndent(srcIndent)
                w.byte(0x7D)
                wroteAny = true
            }
            if let hoyo = pair.hoyolab {
                if wroteAny { w.byte(0x2C) }
                w.newlineIndent(srcIndent)
                w.literal("\"hoyolab\" : {")
                w.newlineIndent(readIndent)
                w.literal("\"readAt\" : ")
                guard w.gameDate(hoyo.readAt) else { return false }
                w.byte(0x2C)
                w.newlineIndent(readIndent)
                w.literal("\"value\" : ")
                guard writeAgentBuild(hoyo.value, indent: readIndent, to: &w) else { return false }
                w.newlineIndent(srcIndent)
                w.byte(0x7D)
                wroteAny = true
            }
            if !wroteAny {
                w.byte(0x0A)
            }
            w.newlineIndent(agentIndent)
            w.byte(0x7D)
            if aIdx &+ 1 < sortedAgents.count { w.byte(0x2C) }
        }
        w.newlineIndent(indent)
        w.byte(0x7D)
        return true
    }

    private static func writeAgentBuild(_ build: AgentBuild, indent: Int, to w: inout ByteWriter) -> Bool {
        let fIndent = indent &+ 2
        let dIndent = indent &+ 4
        let dfIndent = indent &+ 6
        let sIndent = indent &+ 8
        let sfIndent = indent &+ 10
        let amtIndent = indent &+ 12

        w.byte(0x7B)
        w.newlineIndent(fIndent)
        w.literal("\"agentID\" : ")
        w.int(build.agentID.rawValue)
        w.byte(0x2C)
        w.newlineIndent(fIndent)
        w.literal("\"discs\" : [")
        if build.discs.isEmpty {
            w.byte(0x0A); w.newlineIndent(fIndent); w.byte(0x5D)
        } else {
            for (dIdx, disc) in build.discs.enumerated() {
                w.newlineIndent(dIndent)
                w.byte(0x7B)
                w.newlineIndent(dfIndent)
                w.literal("\"level\" : ")
                w.int(disc.level)
                w.byte(0x2C)
                w.newlineIndent(dfIndent)
                w.literal("\"main\" : {")
                w.newlineIndent(sIndent)
                w.literal("\"stat\" : \"")
                w.literal(disc.main.stat.rawValueStaticUTF8)
                w.literal("\",")
                w.newlineIndent(sIndent)
                w.literal("\"value\" : ")
                guard w.double(disc.main.value) else { return false }
                w.newlineIndent(dfIndent)
                w.byte(0x7D)
                if let rarity = disc.rarity {
                    w.byte(0x2C)
                    w.newlineIndent(dfIndent)
                    w.literal("\"rarity\" : \"")
                    writeRarityByte(rarity, to: &w)
                    w.byte(0x22)
                }
                w.byte(0x2C)
                w.newlineIndent(dfIndent)
                w.literal("\"setID\" : ")
                w.int(disc.setID)
                w.byte(0x2C)
                w.newlineIndent(dfIndent)
                w.literal("\"slot\" : ")
                w.int(disc.slot.rawValue)
                w.byte(0x2C)
                w.newlineIndent(dfIndent)
                w.literal("\"subs\" : [")
                if disc.subs.isEmpty {
                    w.byte(0x0A); w.newlineIndent(dfIndent); w.byte(0x5D)
                } else {
                    for (subIdx, sub) in disc.subs.enumerated() {
                        w.newlineIndent(sIndent)
                        w.byte(0x7B)
                        w.newlineIndent(sfIndent)
                        w.literal("\"amount\" : {")
                        w.newlineIndent(amtIndent)
                        w.literal("\"stat\" : \"")
                        w.literal(sub.amount.stat.rawValueStaticUTF8)
                        w.literal("\",")
                        w.newlineIndent(amtIndent)
                        w.literal("\"value\" : ")
                        guard w.double(sub.amount.value) else { return false }
                        w.newlineIndent(sfIndent)
                        w.literal("},")
                        w.newlineIndent(sfIndent)
                        w.literal("\"rolls\" : ")
                        switch sub.rolls {
                        case .exact(let c): w.int(c)
                        case .unknown: w.literal("null")
                        }
                        w.newlineIndent(sIndent)
                        w.byte(0x7D)
                        if subIdx &+ 1 < disc.subs.count { w.byte(0x2C) }
                    }
                    w.newlineIndent(dfIndent)
                    w.byte(0x5D)
                }
                w.newlineIndent(dIndent)
                w.byte(0x7D)
                if dIdx &+ 1 < build.discs.count { w.byte(0x2C) }
            }
            w.newlineIndent(fIndent)
            w.byte(0x5D)
        }
        if let engine = build.engine {
            w.byte(0x2C)
            w.newlineIndent(fIndent)
            w.literal("\"engine\" : {")
            w.newlineIndent(dIndent)
            w.literal("\"id\" : ")
            w.int(engine.id)
            w.byte(0x2C)
            w.newlineIndent(dIndent)
            w.literal("\"level\" : ")
            w.int(engine.level)
            w.byte(0x2C)
            w.newlineIndent(dIndent)
            w.literal("\"modification\" : ")
            w.int(engine.modification)
            if let rarity = engine.rarity {
                w.byte(0x2C)
                w.newlineIndent(dIndent)
                w.literal("\"rarity\" : \"")
                writeRarityByte(rarity, to: &w)
                w.byte(0x22)
            }
            w.byte(0x2C)
            w.newlineIndent(dIndent)
            w.literal("\"refinement\" : ")
            w.int(engine.refinement)
            w.newlineIndent(fIndent)
            w.byte(0x7D)
        }
        w.byte(0x2C)
        w.newlineIndent(fIndent)
        w.literal("\"level\" : ")
        w.int(build.level)
        w.byte(0x2C)
        w.newlineIndent(fIndent)
        w.literal("\"mindscape\" : ")
        w.int(build.mindscape)
        w.byte(0x2C)
        w.newlineIndent(fIndent)
        w.literal("\"skills\" : {")
        if build.skills.isEmpty {
            w.byte(0x0A); w.newlineIndent(fIndent); w.byte(0x7D)
        } else {
            var sAssist: Int?, sBasic: Int?, sChain: Int?, sCore: Int?, sDodge: Int?, sSpecial: Int?
            for (k, v) in build.skills {
                switch k {
                case .assist: sAssist = v
                case .basic: sBasic = v
                case .chain: sChain = v
                case .core: sCore = v
                case .dodge: sDodge = v
                case .special: sSpecial = v
                }
            }
            var first = true
            @inline(__always) func emitSkill(_ name: StaticString, _ val: Int?) {
                guard let val else { return }
                if !first { w.byte(0x2C) }
                first = false
                w.newlineIndent(dIndent)
                w.byte(0x22); w.literal(name); w.literal("\" : "); w.int(val)
            }
            emitSkill("assist", sAssist)
            emitSkill("basic", sBasic)
            emitSkill("chain", sChain)
            emitSkill("core", sCore)
            emitSkill("dodge", sDodge)
            emitSkill("special", sSpecial)
            w.newlineIndent(fIndent)
            w.byte(0x7D)
        }
        w.byte(0x2C)
        w.newlineIndent(fIndent)
        switch build.source {
        case .enka: w.literal("\"source\" : \"enka\",")
        case .hoyolab: w.literal("\"source\" : \"hoyolab\",")
        }
        w.newlineIndent(fIndent)
        w.literal("\"stats\" : {")
        if build.stats.isEmpty {
            w.byte(0x0A); w.newlineIndent(fIndent); w.byte(0x7D)
        } else {
            var statList: [(StatKind, Double)] = []
            statList.reserveCapacity(build.stats.count)
            for (k, v) in build.stats { statList.append((k, v)) }
            statList.sort { $0.0.rawValueOrder < $1.0.rawValueOrder }
            for (idx, item) in statList.enumerated() {
                w.newlineIndent(dIndent)
                w.byte(0x22); w.literal(item.0.rawValueStaticUTF8); w.literal("\" : ")
                guard w.double(item.1) else { return false }
                if idx &+ 1 < statList.count { w.byte(0x2C) }
            }
            w.newlineIndent(fIndent)
            w.byte(0x7D)
        }
        w.newlineIndent(indent)
        w.byte(0x7D)
        return true
    }

    @inline(__always)
    private static func writeRarityByte(_ rarity: Rarity, to w: inout ByteWriter) {
        switch rarity {
        case .s: w.byte(0x53)
        case .a: w.byte(0x41)
        case .b: w.byte(0x42)
        case .unknown: w.byte(0x3F)
        }
    }

    private static func writeHistories(_ histories: [GameUID: PullHistory], indent: Int, to w: inout ByteWriter) -> Bool {
        let sortedUIDs = histories.keys.sorted { $0.rawValue < $1.rawValue }
        guard !sortedUIDs.isEmpty else {
            w.byte(0x7B); w.byte(0x0A); w.newlineIndent(indent); w.byte(0x7D)
            return true
        }
        let uidIndent = indent &+ 2
        let recIndent = indent &+ 4
        let fieldIndent = indent &+ 6
        let pfxOpenChannel = Array(repeating: UInt8(0x20), count: recIndent) + [0x7B, 0x0A]
            + Array(repeating: UInt8(0x20), count: fieldIndent) + Array(#""channel" : "#.utf8)
        let pfxID = [UInt8(0x2C), 0x0A] + Array(repeating: UInt8(0x20), count: fieldIndent) + Array(#""id" : ""#.utf8)
        let pfxItemID = [UInt8(0x22), 0x2C, 0x0A] + Array(repeating: UInt8(0x20), count: fieldIndent) + Array(#""itemID" : "#.utf8)
        let pfxKindAgent = [UInt8(0x2C), 0x0A] + Array(repeating: UInt8(0x20), count: fieldIndent)
            + Array(#""kind" : "agent","#.utf8) + [0x0A] + Array(repeating: UInt8(0x20), count: fieldIndent)
            + Array(#""name" : ""#.utf8)
        let pfxKindWEngine = [UInt8(0x2C), 0x0A] + Array(repeating: UInt8(0x20), count: fieldIndent)
            + Array(#""kind" : "wEngine","#.utf8) + [0x0A] + Array(repeating: UInt8(0x20), count: fieldIndent)
            + Array(#""name" : ""#.utf8)
        let pfxKindBangboo = [UInt8(0x2C), 0x0A] + Array(repeating: UInt8(0x20), count: fieldIndent)
            + Array(#""kind" : "bangboo","#.utf8) + [0x0A] + Array(repeating: UInt8(0x20), count: fieldIndent)
            + Array(#""name" : ""#.utf8)
        let pfxRarityS = [UInt8(0x22), 0x2C, 0x0A] + Array(repeating: UInt8(0x20), count: fieldIndent)
            + Array(#""rarity" : "S","#.utf8) + [0x0A] + Array(repeating: UInt8(0x20), count: fieldIndent)
            + Array(#""time" : "#.utf8)
        let pfxRarityA = [UInt8(0x22), 0x2C, 0x0A] + Array(repeating: UInt8(0x20), count: fieldIndent)
            + Array(#""rarity" : "A","#.utf8) + [0x0A] + Array(repeating: UInt8(0x20), count: fieldIndent)
            + Array(#""time" : "#.utf8)
        let pfxRarityB = [UInt8(0x22), 0x2C, 0x0A] + Array(repeating: UInt8(0x20), count: fieldIndent)
            + Array(#""rarity" : "B","#.utf8) + [0x0A] + Array(repeating: UInt8(0x20), count: fieldIndent)
            + Array(#""time" : "#.utf8)
        let pfxRarityU = [UInt8(0x22), 0x2C, 0x0A] + Array(repeating: UInt8(0x20), count: fieldIndent)
            + Array(#""rarity" : "?","#.utf8) + [0x0A] + Array(repeating: UInt8(0x20), count: fieldIndent)
            + Array(#""time" : "#.utf8)
        let recCloseComma = [UInt8(0x0A)] + Array(repeating: UInt8(0x20), count: recIndent) + [0x7D, 0x2C, 0x0A]
        let recCloseEnd = [UInt8(0x0A)] + Array(repeating: UInt8(0x20), count: recIndent) + [0x7D, 0x0A]

        w.byte(0x7B); w.byte(0x0A)
        for (uidIdx, uid) in sortedUIDs.enumerated() {
            guard let history = histories[uid] else { continue }
            w.spaces(uidIndent)
            w.quotedString(uid.rawValue)
            w.literal(" : [")
            let records = history.records
            if records.isEmpty {
                w.byte(0x0A); w.byte(0x0A); w.spaces(uidIndent); w.byte(0x5D)
            } else {
                w.byte(0x0A)
                let lastIdx = records.count &- 1
                var ok = true
                pfxOpenChannel.withUnsafeBufferPointer { bOpen in
                    pfxID.withUnsafeBufferPointer { bID in
                        pfxItemID.withUnsafeBufferPointer { bItem in
                            pfxKindAgent.withUnsafeBufferPointer { bKA in
                                pfxKindWEngine.withUnsafeBufferPointer { bKW in
                                    pfxKindBangboo.withUnsafeBufferPointer { bKB in
                                        pfxRarityS.withUnsafeBufferPointer { bRS in
                                            pfxRarityA.withUnsafeBufferPointer { bRA in
                                                pfxRarityB.withUnsafeBufferPointer { bRB in
                                                    pfxRarityU.withUnsafeBufferPointer { bRU in
                                                        recCloseComma.withUnsafeBufferPointer { bCC in
                                                            recCloseEnd.withUnsafeBufferPointer { bCE in
                                                                for recIdx in records.indices {
                                                                    let rec = records[recIdx]
                                                                    let ref = rec.timeReferenceInterval
                                                                    guard ref.isFinite, ref >= minDateRef, ref < maxDateRef else {
                                                                        ok = false; return
                                                                    }
                                                                    w.bytes(bOpen.baseAddress!, count: bOpen.count)
                                                                    w.int(rec.channel.rawValue)
                                                                    w.bytes(bID.baseAddress!, count: bID.count)
                                                                    w.uint64(rec.id.rawValue)
                                                                    w.bytes(bItem.baseAddress!, count: bItem.count)
                                                                    w.int(rec.itemID)
                                                                    switch rec.kind {
                                                                    case .agent: w.bytes(bKA.baseAddress!, count: bKA.count)
                                                                    case .wEngine: w.bytes(bKW.baseAddress!, count: bKW.count)
                                                                    case .bangboo: w.bytes(bKB.baseAddress!, count: bKB.count)
                                                                    }
                                                                    writeEscapedUnquoted(rec.name, to: &w)
                                                                    switch rec.rarity {
                                                                    case .s: w.bytes(bRS.baseAddress!, count: bRS.count)
                                                                    case .a: w.bytes(bRA.baseAddress!, count: bRA.count)
                                                                    case .b: w.bytes(bRB.baseAddress!, count: bRB.count)
                                                                    case .unknown: w.bytes(bRU.baseAddress!, count: bRU.count)
                                                                    }
                                                                    let trunc = ref.rounded(.towardZero)
                                                                    if trunc == ref, let whole = Int64(exactly: trunc) {
                                                                        w.int64(whole)
                                                                    } else {
                                                                        guard w.double(ref) else { ok = false; return }
                                                                    }
                                                                    if recIdx < lastIdx {
                                                                        w.bytes(bCC.baseAddress!, count: bCC.count)
                                                                    } else {
                                                                        w.bytes(bCE.baseAddress!, count: bCE.count)
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                guard ok else { return false }
                w.spaces(uidIndent)
                w.byte(0x5D)
            }
            if uidIdx &+ 1 < sortedUIDs.count { w.byte(0x2C) }
            w.byte(0x0A)
        }
        w.spaces(indent); w.byte(0x7D)
        return true
    }

    @inline(__always)
    private static func writeEscapedUnquoted(_ string: String, to w: inout ByteWriter) {
        var s = string
        s.withUTF8 { utf8 in
            guard let base = utf8.baseAddress else { return }
            let len = utf8.count
            var k = 0
            while k < len {
                let b = base[k]
                if b == 0x22 || b == 0x5C || b < 0x20 { break }
                k &+= 1
            }
            if k == len {
                w.bytes(base, count: len)
                return
            }
            if k > 0 { w.bytes(base, count: k) }
            w.ensure((len &- k) &* 6)
            while k < len {
                let b = base[k]
                if b == 0x22 {
                    w.buffer[w.count] = 0x5C; w.buffer[w.count &+ 1] = 0x22; w.count &+= 2
                } else if b == 0x5C {
                    w.buffer[w.count] = 0x5C; w.buffer[w.count &+ 1] = 0x5C; w.count &+= 2
                } else if b < 0x20 {
                    switch b {
                    case 0x08: w.buffer[w.count] = 0x5C; w.buffer[w.count &+ 1] = 0x62; w.count &+= 2
                    case 0x0C: w.buffer[w.count] = 0x5C; w.buffer[w.count &+ 1] = 0x66; w.count &+= 2
                    case 0x0A: w.buffer[w.count] = 0x5C; w.buffer[w.count &+ 1] = 0x6E; w.count &+= 2
                    case 0x0D: w.buffer[w.count] = 0x5C; w.buffer[w.count &+ 1] = 0x72; w.count &+= 2
                    case 0x09: w.buffer[w.count] = 0x5C; w.buffer[w.count &+ 1] = 0x74; w.count &+= 2
                    default:
                        w.buffer[w.count] = 0x5C; w.buffer[w.count &+ 1] = 0x75
                        w.buffer[w.count &+ 2] = 0x30; w.buffer[w.count &+ 3] = 0x30
                        w.buffer[w.count &+ 4] = hexDigits[Int(b >> 4)]
                        w.buffer[w.count &+ 5] = hexDigits[Int(b & 0x0F)]
                        w.count &+= 6
                    }
                } else {
                    w.buffer[w.count] = b; w.count &+= 1
                }
                k &+= 1
            }
        }
    }

    private static func findEmptySlots(
        in data: Data,
        nestedUnder outerKey: StaticString?,
        wantTracks: Bool,
        wantHistories: Bool,
        wantRosterUIDs: [GameUID: [AgentID: AgentRoster.Builds]]
    ) -> [SpliceSlot]? {
        data.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            let count = raw.count
            var i = 0
            PlainJSON.skipWS(ptr, count, &i)
            if let outerKey {
                guard i < count, ptr[i] == 0x7B else { return nil }
                i &+= 1
                while true {
                    PlainJSON.skipWS(ptr, count, &i)
                    guard i < count else { return nil }
                    if ptr[i] == 0x7D { return nil }
                    let kStart = i
                    guard PlainJSON.skipPlainString(ptr, count, &i) else { return nil }
                    let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
                    PlainJSON.skipWS(ptr, count, &i)
                    guard i < count, ptr[i] == 0x3A else { return nil }
                    i &+= 1
                    PlainJSON.skipWS(ptr, count, &i)
                    if PlainJSON.equalsLiteral(ptr, keyStart, keyLen, outerKey) {
                        return findSlotsInArchive(ptr, count, &i, wantTracks: wantTracks,
                                                  wantHistories: wantHistories, wantRosterUIDs: wantRosterUIDs)
                    }
                    guard PlainJSON.skipJSONValue(ptr, count, &i) else { return nil }
                    PlainJSON.skipWS(ptr, count, &i)
                    guard i < count else { return nil }
                    if ptr[i] == 0x2C { i &+= 1; continue }
                    return nil
                }
            }
            return findSlotsInArchive(ptr, count, &i, wantTracks: wantTracks,
                                      wantHistories: wantHistories, wantRosterUIDs: wantRosterUIDs)
        }
    }

    private static func lineIndent(_ ptr: UnsafePointer<UInt8>, before keyStart: Int) -> Int {
        var indent = 0
        var back = keyStart &- 1
        while back >= 0 && ptr[back] == 0x20 {
            indent &+= 1
            back &-= 1
        }
        return indent
    }

    private static func consumeEmptyObject(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Range<Int>? {
        let start = i
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, count, &i)
        guard i < count, ptr[i] == 0x7D else { return nil }
        i &+= 1
        return start..<i
    }

    private static func findSlotsInArchive(
        _ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int,
        wantTracks: Bool, wantHistories: Bool,
        wantRosterUIDs: [GameUID: [AgentID: AgentRoster.Builds]]
    ) -> [SpliceSlot]? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var slots: [SpliceSlot] = []
        var foundTracks = false
        var foundHistories = false
        var foundRosterCount = 0
        let expectedRosterCount = wantRosterUIDs.count

        while true {
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x7D { i &+= 1; break }
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)

            if wantTracks && keyLen == 6 && PlainJSON.equalsLiteral(ptr, keyStart, 6, "builds") {
                guard !foundTracks, let slot = findEmptyFieldInObject(ptr, count, &i, key: "tracks", kind: .tracks) else {
                    return nil
                }
                slots.append(slot)
                foundTracks = true
            } else if wantHistories && keyLen == 5 && PlainJSON.equalsLiteral(ptr, keyStart, 5, "pulls") {
                guard !foundHistories, let slot = findEmptyFieldInObject(ptr, count, &i, key: "histories", kind: .histories) else {
                    return nil
                }
                slots.append(slot)
                foundHistories = true
            } else if expectedRosterCount > 0 && keyLen == 6 && PlainJSON.equalsLiteral(ptr, keyStart, 6, "roster") {
                guard findEmptyRosterBuildSlots(ptr, count, &i, wantRosterUIDs: wantRosterUIDs, into: &slots, found: &foundRosterCount) else {
                    return nil
                }
            } else {
                guard PlainJSON.skipJSONValue(ptr, count, &i) else { return nil }
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }

        if wantTracks && !foundTracks { return nil }
        if wantHistories && !foundHistories { return nil }
        if foundRosterCount != expectedRosterCount { return nil }
        return slots
    }

    private static func findEmptyFieldInObject(
        _ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int,
        key targetKey: StaticString, kind: SpliceSlot.Kind
    ) -> SpliceSlot? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var found: SpliceSlot?
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x7D { i &+= 1; break }
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            if PlainJSON.equalsLiteral(ptr, keyStart, keyLen, targetKey) {
                guard found == nil, let range = consumeEmptyObject(ptr, count, &i) else { return nil }
                found = SpliceSlot(range: range, indent: lineIndent(ptr, before: kStart), kind: kind)
            } else {
                guard PlainJSON.skipJSONValue(ptr, count, &i) else { return nil }
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }
        return found
    }

    private static func findEmptyRosterBuildSlots(
        _ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int,
        wantRosterUIDs: [GameUID: [AgentID: AgentRoster.Builds]],
        into slots: inout [SpliceSlot],
        found: inout Int
    ) -> Bool {
        guard i < count, ptr[i] == 0x7B else { return false }
        i &+= 1
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return false }
            if ptr[i] == 0x7D { i &+= 1; return true }
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i) else { return false }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return false }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            if keyLen == 5 && PlainJSON.equalsLiteral(ptr, keyStart, 5, "byUID") {
                guard i < count, ptr[i] == 0x7B else { return false }
                i &+= 1
                while true {
                    PlainJSON.skipWS(ptr, count, &i)
                    guard i < count else { return false }
                    if ptr[i] == 0x7D { i &+= 1; break }
                    let uStart = i
                    guard PlainJSON.skipPlainString(ptr, count, &i) else { return false }
                    let uidStr = String(decoding: UnsafeBufferPointer(start: ptr + uStart + 1, count: (i &- 1) &- (uStart &+ 1)), as: UTF8.self)
                    PlainJSON.skipWS(ptr, count, &i)
                    guard i < count, ptr[i] == 0x3A else { return false }
                    i &+= 1
                    PlainJSON.skipWS(ptr, count, &i)
                    if let uid = GameUID(rawValue: uidStr), wantRosterUIDs[uid] != nil {
                        guard let slot = findEmptyFieldInObject(ptr, count, &i, key: "builds", kind: .rosterBuilds(uid)) else {
                            return false
                        }
                        slots.append(slot)
                        found &+= 1
                    } else {
                        guard PlainJSON.skipJSONValue(ptr, count, &i) else { return false }
                    }
                    PlainJSON.skipWS(ptr, count, &i)
                    guard i < count else { return false }
                    if ptr[i] == 0x2C { i &+= 1; continue }
                    if ptr[i] == 0x7D { i &+= 1; break }
                    return false
                }
            } else {
                guard PlainJSON.skipJSONValue(ptr, count, &i) else { return false }
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return false }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; return true }
            return false
        }
    }

    static func extractSections(
        from data: Data,
        nestedUnder outerKey: StaticString?,
        parseHistories: (UnsafePointer<UInt8>, Int, inout Int) -> [GameUID: PullHistory]?
    ) -> ExtractedArchiveSections? {
        data.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            let count = raw.count
            var i = 0
            PlainJSON.skipWS(ptr, count, &i)
            if let outerKey {
                guard i < count, ptr[i] == 0x7B else { return nil }
                i &+= 1
                var found: ExtractedArchiveSections?
                while true {
                    PlainJSON.skipWS(ptr, count, &i)
                    guard i < count else { return nil }
                    if ptr[i] == 0x7D { i &+= 1; break }
                    let kStart = i
                    guard PlainJSON.skipPlainString(ptr, count, &i) else { return nil }
                    let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
                    PlainJSON.skipWS(ptr, count, &i)
                    guard i < count, ptr[i] == 0x3A else { return nil }
                    i &+= 1
                    PlainJSON.skipWS(ptr, count, &i)
                    if PlainJSON.equalsLiteral(ptr, keyStart, keyLen, outerKey) {
                        guard found == nil, let inner = extractArchiveObject(ptr, count, &i, parseHistories: parseHistories) else {
                            return nil
                        }
                        found = inner
                    } else {
                        guard PlainJSON.skipJSONValue(ptr, count, &i) else { return nil }
                    }
                    PlainJSON.skipWS(ptr, count, &i)
                    guard i < count else { return nil }
                    if ptr[i] == 0x2C { i &+= 1; continue }
                    if ptr[i] == 0x7D { i &+= 1; break }
                    return nil
                }
                return found
            }
            return extractArchiveObject(ptr, count, &i, parseHistories: parseHistories)
        }
    }

    static func patchPlaceholders(in data: Data, ranges: [Range<Int>]) -> Data {
        var removed = 0
        for r in ranges { removed &+= r.count }
        let outLen = data.count &- removed &+ ranges.count &* 2
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: max(1, outLen))
        data.withUnsafeBytes { raw in
            guard let src = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var srcCursor = 0
            var dstCursor = 0
            for r in ranges {
                let prefix = r.lowerBound &- srcCursor
                if prefix > 0 {
                    memcpy(buf + dstCursor, src + srcCursor, prefix)
                    dstCursor &+= prefix
                }
                buf[dstCursor] = 0x7B
                buf[dstCursor &+ 1] = 0x7D
                dstCursor &+= 2
                srcCursor = r.upperBound
            }
            let tail = raw.count &- srcCursor
            if tail > 0 {
                memcpy(buf + dstCursor, src + srcCursor, tail)
            }
        }
        return Data(bytesNoCopy: buf, count: outLen, deallocator: .custom { raw, _ in
            raw.deallocate()
        })
    }

    private static func extractArchiveObject(
        _ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int,
        parseHistories: (UnsafePointer<UInt8>, Int, inout Int) -> [GameUID: PullHistory]?
    ) -> ExtractedArchiveSections? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var out = ExtractedArchiveSections(replacements: [], histories: nil, tracks: nil, rosterBuilds: nil)
        var seenBuilds = false, seenPulls = false, seenRoster = false

        while true {
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x7D { i &+= 1; break }
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)

            if keyLen == 6 && PlainJSON.equalsLiteral(ptr, keyStart, 6, "builds") {
                guard !seenBuilds else { return nil }
                seenBuilds = true
                let saved = i
                if let parsed = extractBuildsTracks(ptr, count, &i) {
                    if !parsed.tracks.isEmpty {
                        out.replacements.append(parsed.range)
                        out.tracks = parsed.tracks
                    }
                } else {
                    i = saved
                    guard PlainJSON.skipJSONValue(ptr, count, &i) else { return nil }
                }
            } else if keyLen == 5 && PlainJSON.equalsLiteral(ptr, keyStart, 5, "pulls") {
                guard !seenPulls else { return nil }
                seenPulls = true
                let saved = i
                if let parsed = extractPullsHistories(ptr, count, &i, parseHistories: parseHistories) {
                    if !parsed.histories.isEmpty {
                        out.replacements.append(parsed.range)
                        out.histories = parsed.histories
                    }
                } else {
                    i = saved
                    guard PlainJSON.skipJSONValue(ptr, count, &i) else { return nil }
                }
            } else if keyLen == 6 && PlainJSON.equalsLiteral(ptr, keyStart, 6, "roster") {
                guard !seenRoster else { return nil }
                seenRoster = true
                let saved = i
                var rRanges: [Range<Int>] = []
                var rBuilds: [GameUID: [AgentID: AgentRoster.Builds]] = [:]
                if extractRosterBuilds(ptr, count, &i, ranges: &rRanges, into: &rBuilds) {
                    if !rRanges.isEmpty {
                        out.replacements.append(contentsOf: rRanges)
                        out.rosterBuilds = rBuilds
                    }
                } else {
                    i = saved
                    guard PlainJSON.skipJSONValue(ptr, count, &i) else { return nil }
                }
            } else {
                guard PlainJSON.skipJSONValue(ptr, count, &i) else { return nil }
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }

        guard !out.replacements.isEmpty else { return nil }
        return out
    }

    private static func extractPullsHistories(
        _ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int,
        parseHistories: (UnsafePointer<UInt8>, Int, inout Int) -> [GameUID: PullHistory]?
    ) -> (range: Range<Int>, histories: [GameUID: PullHistory])? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var range: Range<Int>?
        var histories: [GameUID: PullHistory]?
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x7D { i &+= 1; break }
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            if keyLen == 9 && PlainJSON.equalsLiteral(ptr, keyStart, 9, "histories") {
                guard range == nil else { return nil }
                let valStart = i
                guard let parsed = parseHistories(ptr, count, &i) else { return nil }
                range = valStart..<i
                histories = parsed
            } else {
                guard PlainJSON.skipJSONValue(ptr, count, &i) else { return nil }
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }
        guard let range, let histories else { return nil }
        return (range, histories)
    }

    private static func extractBuildsTracks(
        _ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int
    ) -> (range: Range<Int>, tracks: [GameUID: [AgentID: BuildSnapshotHistory.Track]])? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var range: Range<Int>?
        var tracks: [GameUID: [AgentID: BuildSnapshotHistory.Track]]?
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x7D { i &+= 1; break }
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            if keyLen == 6 && PlainJSON.equalsLiteral(ptr, keyStart, 6, "tracks") {
                guard range == nil else { return nil }
                let valStart = i
                guard let parsed = parseTracksObject(ptr, count, &i) else { return nil }
                range = valStart..<i
                tracks = parsed
            } else {
                guard PlainJSON.skipJSONValue(ptr, count, &i) else { return nil }
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }
        guard let range, let tracks else { return nil }
        return (range, tracks)
    }

    private static func parseTracksObject(
        _ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int
    ) -> [GameUID: [AgentID: BuildSnapshotHistory.Track]]? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, count, &i)
        guard i < count else { return nil }
        var result: [GameUID: [AgentID: BuildSnapshotHistory.Track]] = [:]
        if ptr[i] == 0x7D { i &+= 1; return result }
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            let uStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
            let uidStr = asciiString(ptr, uStart &+ 1, i &- 1)
            guard let uid = GameUID(rawValue: uidStr), result[uid] == nil else { return nil }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            guard let agents = parseAgentTrackMap(ptr, count, &i) else { return nil }
            if !agents.isEmpty { result[uid] = agents }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; return result }
            return nil
        }
    }

    private static func parseAgentTrackMap(
        _ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int
    ) -> [AgentID: BuildSnapshotHistory.Track]? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, count, &i)
        guard i < count else { return nil }
        var valid: [AgentID: BuildSnapshotHistory.Track] = [:]
        if ptr[i] == 0x7D { i &+= 1; return valid }
        valid.reserveCapacity(40)
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            guard let agentRaw = parseQuotedInt(ptr, count, &i) else { return nil }
            let agent = AgentID(agentRaw)
            guard valid[agent] == nil else { return nil }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            guard var track = parseTrack(ptr, count, &i, agent: agent) else { return nil }
            if let pin = track.pin, !track.snapshots.contains(where: pin.matches) { return nil }
            var alreadyNormalized = true
            var prevDate: Date?
            var prevHash = ""
            for snap in track.snapshots {
                if snap.agentID != agent || (snap.build?.agentID ?? agent) != agent {
                    alreadyNormalized = false; break
                }
                if let pDate = prevDate {
                    if pDate > snap.takenAt || (pDate == snap.takenAt && prevHash >= snap.contentHash)
                        || prevHash == snap.contentHash {
                        alreadyNormalized = false; break
                    }
                }
                prevDate = snap.takenAt
                prevHash = snap.contentHash
            }
            if !alreadyNormalized { track.normalize(for: agent) }
            if !track.snapshots.isEmpty { valid[agent] = track }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; return valid }
            return nil
        }
    }

    private static func parseTrack(
        _ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int, agent _: AgentID
    ) -> BuildSnapshotHistory.Track? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, count, &i)
        guard i < count else { return nil }
        var snapshots: [BuildSnapshot]?
        var pin: BuildSnapshotHistory.Pin?
        var seen: UInt8 = 0
        if ptr[i] != 0x7D {
            while true {
                PlainJSON.skipWS(ptr, count, &i)
                let kStart = i
                guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
                let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
                PlainJSON.skipWS(ptr, count, &i)
                guard i < count, ptr[i] == 0x3A else { return nil }
                i &+= 1
                PlainJSON.skipWS(ptr, count, &i)
                if keyLen == 9 && PlainJSON.equalsLiteral(ptr, keyStart, 9, "snapshots") {
                    guard (seen & 1) == 0, let parsed = parseSnapshotArray(ptr, count, &i) else { return nil }
                    snapshots = parsed; seen |= 1
                } else if keyLen == 3 && PlainJSON.equalsLiteral(ptr, keyStart, 3, "pin") {
                    guard (seen & 2) == 0 else { return nil }
                    if !PlainJSON.consumeNull(ptr, count, &i) {
                        guard let parsed = parsePin(ptr, count, &i) else { return nil }
                        pin = parsed
                    }
                    seen |= 2
                } else {
                    return nil
                }
                PlainJSON.skipWS(ptr, count, &i)
                guard i < count else { return nil }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { break }
                return nil
            }
        }
        i &+= 1
        guard let snapshots else { return nil }
        return BuildSnapshotHistory.Track(snapshots: snapshots, pin: pin)
    }

    private static func parsePin(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> BuildSnapshotHistory.Pin? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var seen: UInt8 = 0
        var hash: String?
        var takenAt: Date?
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            if keyLen == 11 && PlainJSON.equalsLiteral(ptr, keyStart, 11, "contentHash") {
                guard (seen & 1) == 0 else { return nil }
                let sStart = i
                guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
                hash = asciiString(ptr, sStart &+ 1, i &- 1); seen |= 1
            } else if keyLen == 7 && PlainJSON.equalsLiteral(ptr, keyStart, 7, "takenAt") {
                guard (seen & 2) == 0, let d = parseGameDate(ptr, count, &i) else { return nil }
                takenAt = d; seen |= 2
            } else {
                return nil
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }
        guard seen == 3, let hash, let takenAt else { return nil }
        return BuildSnapshotHistory.Pin(takenAt: takenAt, contentHash: hash)
    }

    private static func parseSnapshotArray(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> [BuildSnapshot]? {
        guard i < count, ptr[i] == 0x5B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, count, &i)
        guard i < count else { return nil }
        var out: [BuildSnapshot] = []
        if ptr[i] == 0x5D { i &+= 1; return out }
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            guard let snap = parseBuildSnapshot(ptr, count, &i) else { return nil }
            out.append(snap)
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x5D { i &+= 1; return out }
            return nil
        }
    }

    private static func parseBuildSnapshot(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> BuildSnapshot? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var seen: UInt8 = 0
        var agentID = 0
        var build: AgentBuild?
        var contentHash: String?
        var numbers: BuildSnapshot.Numbers?
        var takenAt: Date?

        while true {
            PlainJSON.skipWS(ptr, count, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            switch keyLen {
            case 5 where PlainJSON.equalsLiteral(ptr, keyStart, 5, "build"):
                guard (seen & 2) == 0 else { return nil }
                if !PlainJSON.consumeNull(ptr, count, &i) {
                    guard let b = parseAgentBuild(ptr, count, &i) else { return nil }
                    build = b
                }
                seen |= 2
            case 7:
                if PlainJSON.equalsLiteral(ptr, keyStart, 7, "agentID") {
                    guard (seen & 1) == 0, let v = PlainJSON.parseSignedInt(ptr, count, &i) else { return nil }
                    agentID = v; seen |= 1
                } else if PlainJSON.equalsLiteral(ptr, keyStart, 7, "numbers") {
                    guard (seen & 8) == 0 else { return nil }
                    if !PlainJSON.consumeNull(ptr, count, &i) {
                        guard let n = parseSnapshotNumbers(ptr, count, &i) else { return nil }
                        numbers = n
                    }
                    seen |= 8
                } else if PlainJSON.equalsLiteral(ptr, keyStart, 7, "takenAt") {
                    guard (seen & 16) == 0, let d = parseGameDate(ptr, count, &i) else { return nil }
                    takenAt = d; seen |= 16
                } else {
                    return nil
                }
            case 11 where PlainJSON.equalsLiteral(ptr, keyStart, 11, "contentHash"):
                guard (seen & 4) == 0 else { return nil }
                let sStart = i
                guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
                contentHash = asciiString(ptr, sStart &+ 1, i &- 1); seen |= 4
            default:
                return nil
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }
        guard (seen & 21) == 21, let contentHash, let takenAt else { return nil }
        return BuildSnapshot(decodedAgentID: AgentID(agentID), takenAt: takenAt,
                             contentHash: contentHash, numbers: numbers, build: build)
    }

    private static func parseSnapshotNumbers(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> BuildSnapshot.Numbers? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var seen: UInt8 = 0
        var ceiling = 0.0, effective = 0.0, score = 0.0
        var tier: BuildGrade.Tier?
        var precision: RollPrecision?
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            switch keyLen {
            case 4 where PlainJSON.equalsLiteral(ptr, keyStart, 4, "tier"):
                guard (seen & 16) == 0 else { return nil }
                let sStart = i
                guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
                let vs = sStart &+ 1, vl = (i &- 1) &- vs
                let parsed: BuildGrade.Tier? = switch vl {
                case 1: ptr[vs] == 0x42 ? .b : (ptr[vs] == 0x41 ? .a : (ptr[vs] == 0x53 ? .s : nil))
                case 2: PlainJSON.equalsLiteral(ptr, vs, 2, "SS") ? .ss : nil
                case 3: PlainJSON.equalsLiteral(ptr, vs, 3, "SSS") ? .sss : (PlainJSON.equalsLiteral(ptr, vs, 3, "GOD") ? .god : nil)
                case 4: PlainJSON.equalsLiteral(ptr, vs, 4, "ZERO") ? .zero : nil
                default: nil
                }
                guard let parsed else { return nil }
                tier = parsed; seen |= 16
            case 5 where PlainJSON.equalsLiteral(ptr, keyStart, 5, "score"):
                guard (seen & 8) == 0, let v = parseDouble(ptr, count, &i) else { return nil }
                score = v; seen |= 8
            case 9 where PlainJSON.equalsLiteral(ptr, keyStart, 9, "precision"):
                guard (seen & 4) == 0 else { return nil }
                let sStart = i
                guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
                let vs = sStart &+ 1, vl = (i &- 1) &- vs
                if vl == 9 && PlainJSON.equalsLiteral(ptr, vs, 9, "exactEnka") { precision = .exactEnka }
                else if vl == 17 && PlainJSON.equalsLiteral(ptr, vs, 17, "inferredFixedStep") { precision = .inferredFixedStep }
                else if vl == 19 && PlainJSON.equalsLiteral(ptr, vs, 19, "ungradedHoYoLABOnly") { precision = .ungradedHoYoLABOnly }
                else { return nil }
                seen |= 4
            case 14 where PlainJSON.equalsLiteral(ptr, keyStart, 14, "effectiveRolls"):
                guard (seen & 2) == 0, let v = parseDouble(ptr, count, &i) else { return nil }
                effective = v; seen |= 2
            case 17 where PlainJSON.equalsLiteral(ptr, keyStart, 17, "calibratedCeiling"):
                guard (seen & 1) == 0, let v = parseDouble(ptr, count, &i) else { return nil }
                ceiling = v; seen |= 1
            default:
                return nil
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }
        guard seen == 31, let tier, let precision else { return nil }
        return BuildSnapshot.Numbers(effectiveRolls: effective, calibratedCeiling: ceiling,
                                     score: score, tier: tier, precision: precision)
    }

    private static func extractRosterBuilds(
        _ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int,
        ranges: inout [Range<Int>],
        into byUID: inout [GameUID: [AgentID: AgentRoster.Builds]]
    ) -> Bool {
        guard i < count, ptr[i] == 0x7B else { return false }
        i &+= 1
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return false }
            if ptr[i] == 0x7D { i &+= 1; return true }
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i) else { return false }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return false }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            if keyLen == 5 && PlainJSON.equalsLiteral(ptr, keyStart, 5, "byUID") {
                guard i < count, ptr[i] == 0x7B else { return false }
                i &+= 1
                PlainJSON.skipWS(ptr, count, &i)
                guard i < count else { return false }
                if ptr[i] == 0x7D { i &+= 1 } else {
                    while true {
                        PlainJSON.skipWS(ptr, count, &i)
                        let uStart = i
                        guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return false }
                        let uidStr = asciiString(ptr, uStart &+ 1, i &- 1)
                        guard let uid = GameUID(rawValue: uidStr), byUID[uid] == nil else { return false }
                        PlainJSON.skipWS(ptr, count, &i)
                        guard i < count, ptr[i] == 0x3A else { return false }
                        i &+= 1
                        PlainJSON.skipWS(ptr, count, &i)
                        guard extractSingleRosterBuilds(ptr, count, &i, uid: uid, ranges: &ranges, into: &byUID) else {
                            return false
                        }
                        PlainJSON.skipWS(ptr, count, &i)
                        guard i < count else { return false }
                        if ptr[i] == 0x2C { i &+= 1; continue }
                        if ptr[i] == 0x7D { i &+= 1; break }
                        return false
                    }
                }
            } else {
                guard PlainJSON.skipJSONValue(ptr, count, &i) else { return false }
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return false }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; return true }
            return false
        }
    }

    private static func extractSingleRosterBuilds(
        _ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int,
        uid: GameUID,
        ranges: inout [Range<Int>],
        into byUID: inout [GameUID: [AgentID: AgentRoster.Builds]]
    ) -> Bool {
        guard i < count, ptr[i] == 0x7B else { return false }
        i &+= 1
        PlainJSON.skipWS(ptr, count, &i)
        guard i < count else { return false }
        if ptr[i] == 0x7D { i &+= 1; return true }
        var sawBuilds = false
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i) else { return false }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return false }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            if keyLen == 6 && PlainJSON.equalsLiteral(ptr, keyStart, 6, "builds") {
                guard !sawBuilds else { return false }
                sawBuilds = true
                let valStart = i
                guard let parsed = parseRosterBuildsMap(ptr, count, &i) else { return false }
                if !parsed.isEmpty {
                    ranges.append(valStart..<i)
                    byUID[uid] = parsed
                }
            } else {
                guard PlainJSON.skipJSONValue(ptr, count, &i) else { return false }
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return false }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; return true }
            return false
        }
    }

    private static func parseRosterBuildsMap(
        _ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int
    ) -> [AgentID: AgentRoster.Builds]? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, count, &i)
        guard i < count else { return nil }
        var map: [AgentID: AgentRoster.Builds] = [:]
        if ptr[i] == 0x7D { i &+= 1; return map }
        map.reserveCapacity(40)
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            guard let agentRaw = parseQuotedInt(ptr, count, &i) else { return nil }
            let agent = AgentID(agentRaw)
            guard map[agent] == nil else { return nil }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            guard let builds = parseAgentRosterBuildsPair(ptr, count, &i, expectedAgent: agent) else { return nil }
            map[agent] = builds
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; return map }
            return nil
        }
    }

    private static func parseAgentRosterBuildsPair(
        _ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int, expectedAgent: AgentID
    ) -> AgentRoster.Builds? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, count, &i)
        guard i < count else { return nil }
        var enka: AgentRoster.Read<AgentBuild>?
        var hoyolab: AgentRoster.Read<AgentBuild>?
        var seen: UInt8 = 0
        if ptr[i] != 0x7D {
            while true {
                PlainJSON.skipWS(ptr, count, &i)
                let kStart = i
                guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
                let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
                PlainJSON.skipWS(ptr, count, &i)
                guard i < count, ptr[i] == 0x3A else { return nil }
                i &+= 1
                PlainJSON.skipWS(ptr, count, &i)
                if keyLen == 4 && PlainJSON.equalsLiteral(ptr, keyStart, 4, "enka") {
                    guard (seen & 1) == 0 else { return nil }
                    if !PlainJSON.consumeNull(ptr, count, &i) {
                        guard let read = parseReadAgentBuild(ptr, count, &i),
                              read.value.agentID == expectedAgent, read.value.source == .enka else { return nil }
                        enka = read
                    }
                    seen |= 1
                } else if keyLen == 7 && PlainJSON.equalsLiteral(ptr, keyStart, 7, "hoyolab") {
                    guard (seen & 2) == 0 else { return nil }
                    if !PlainJSON.consumeNull(ptr, count, &i) {
                        guard let read = parseReadAgentBuild(ptr, count, &i),
                              read.value.agentID == expectedAgent, read.value.source == .hoyolab else { return nil }
                        hoyolab = read
                    }
                    seen |= 2
                } else {
                    return nil
                }
                PlainJSON.skipWS(ptr, count, &i)
                guard i < count else { return nil }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { break }
                return nil
            }
        }
        i &+= 1
        return AgentRoster.Builds(enka: enka, hoyolab: hoyolab)
    }

    private static func parseReadAgentBuild(
        _ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int
    ) -> AgentRoster.Read<AgentBuild>? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var seen: UInt8 = 0
        var readAt: Date?
        var value: AgentBuild?
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            if keyLen == 6 && PlainJSON.equalsLiteral(ptr, keyStart, 6, "readAt") {
                guard (seen & 1) == 0, let d = parseGameDate(ptr, count, &i) else { return nil }
                readAt = d; seen |= 1
            } else if keyLen == 5 && PlainJSON.equalsLiteral(ptr, keyStart, 5, "value") {
                guard (seen & 2) == 0, let b = parseAgentBuild(ptr, count, &i) else { return nil }
                value = b; seen |= 2
            } else {
                return nil
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }
        guard seen == 3, let readAt, let value else { return nil }
        return AgentRoster.Read(value, readAt: readAt)
    }

    private static func parseAgentBuild(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> AgentBuild? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var seen: UInt8 = 0
        var agentID = 0
        var discs: [DriveDisc]?
        var engine: EquippedEngine?
        var level = 0
        var mindscape = 0
        var skills: [SkillKind: Int]?
        var source: BuildSource?
        var stats: StatSheet?

        while true {
            PlainJSON.skipWS(ptr, count, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            switch keyLen {
            case 5:
                if PlainJSON.equalsLiteral(ptr, keyStart, 5, "discs") {
                    guard (seen & 2) == 0, let parsed = parseDiscArray(ptr, count, &i) else { return nil }
                    discs = parsed; seen |= 2
                } else if PlainJSON.equalsLiteral(ptr, keyStart, 5, "level") {
                    guard (seen & 8) == 0, let v = PlainJSON.parseSignedInt(ptr, count, &i) else { return nil }
                    level = v; seen |= 8
                } else if PlainJSON.equalsLiteral(ptr, keyStart, 5, "stats") {
                    guard (seen & 128) == 0, let parsed = parseStatSheet(ptr, count, &i) else { return nil }
                    stats = parsed; seen |= 128
                } else {
                    return nil
                }
            case 6:
                if PlainJSON.equalsLiteral(ptr, keyStart, 6, "engine") {
                    guard (seen & 4) == 0 else { return nil }
                    if !PlainJSON.consumeNull(ptr, count, &i) {
                        guard let parsed = parseEquippedEngine(ptr, count, &i) else { return nil }
                        engine = parsed
                    }
                    seen |= 4
                } else if PlainJSON.equalsLiteral(ptr, keyStart, 6, "skills") {
                    guard (seen & 32) == 0, let parsed = parseSkillsMap(ptr, count, &i) else { return nil }
                    skills = parsed; seen |= 32
                } else if PlainJSON.equalsLiteral(ptr, keyStart, 6, "source") {
                    guard (seen & 64) == 0 else { return nil }
                    let sStart = i
                    guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
                    let vs = sStart &+ 1, vl = (i &- 1) &- vs
                    if vl == 4 && PlainJSON.equalsLiteral(ptr, vs, 4, "enka") { source = .enka }
                    else if vl == 7 && PlainJSON.equalsLiteral(ptr, vs, 7, "hoyolab") { source = .hoyolab }
                    else { return nil }
                    seen |= 64
                } else {
                    return nil
                }
            case 7 where PlainJSON.equalsLiteral(ptr, keyStart, 7, "agentID"):
                guard (seen & 1) == 0, let v = PlainJSON.parseSignedInt(ptr, count, &i) else { return nil }
                agentID = v; seen |= 1
            case 9 where PlainJSON.equalsLiteral(ptr, keyStart, 9, "mindscape"):
                guard (seen & 16) == 0, let v = PlainJSON.parseSignedInt(ptr, count, &i) else { return nil }
                mindscape = v; seen |= 16
            default:
                return nil
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }

        guard (seen & 0xFB) == 0xFB, let discs, let skills, let source, let stats else { return nil }
        return AgentBuild(agentID: AgentID(agentID), source: source, level: level, mindscape: mindscape,
                          engine: engine, discs: discs, skills: skills, stats: stats)
    }

    private static func parseDiscArray(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> [DriveDisc]? {
        guard i < count, ptr[i] == 0x5B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, count, &i)
        guard i < count else { return nil }
        var out: [DriveDisc] = []
        if ptr[i] == 0x5D { i &+= 1; return out }
        out.reserveCapacity(6)
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            guard let disc = parseDriveDisc(ptr, count, &i) else { return nil }
            out.append(disc)
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x5D { i &+= 1; return out }
            return nil
        }
    }

    private static func parseDriveDisc(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> DriveDisc? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var seen: UInt8 = 0
        var level = 0, setID = 0, slotRaw = 0
        var main: StatAmount?
        var rarity: Rarity?
        var subs: [DiscSubstat]?

        while true {
            PlainJSON.skipWS(ptr, count, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            switch keyLen {
            case 4:
                if PlainJSON.equalsLiteral(ptr, keyStart, 4, "main") {
                    guard (seen & 2) == 0, let m = parseStatAmount(ptr, count, &i) else { return nil }
                    main = m; seen |= 2
                } else if PlainJSON.equalsLiteral(ptr, keyStart, 4, "slot") {
                    guard (seen & 16) == 0, let v = PlainJSON.parseSignedInt(ptr, count, &i) else { return nil }
                    slotRaw = v; seen |= 16
                } else if PlainJSON.equalsLiteral(ptr, keyStart, 4, "subs") {
                    guard (seen & 32) == 0, let parsed = parseSubstatArray(ptr, count, &i) else { return nil }
                    subs = parsed; seen |= 32
                } else {
                    return nil
                }
            case 5:
                if PlainJSON.equalsLiteral(ptr, keyStart, 5, "level") {
                    guard (seen & 1) == 0, let v = PlainJSON.parseSignedInt(ptr, count, &i) else { return nil }
                    level = v; seen |= 1
                } else if PlainJSON.equalsLiteral(ptr, keyStart, 5, "setID") {
                    guard (seen & 8) == 0, let v = PlainJSON.parseSignedInt(ptr, count, &i) else { return nil }
                    setID = v; seen |= 8
                } else {
                    return nil
                }
            case 6 where PlainJSON.equalsLiteral(ptr, keyStart, 6, "rarity"):
                guard (seen & 4) == 0 else { return nil }
                if !PlainJSON.consumeNull(ptr, count, &i) {
                    guard let r = parseRarity(ptr, count, &i) else { return nil }
                    rarity = r
                }
                seen |= 4
            default:
                return nil
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }

        guard (seen & 0x3B) == 0x3B, let slot = DiscSlot(rawValue: slotRaw), let main, let subs else { return nil }
        return DriveDisc(slot: slot, setID: setID, rarity: rarity, level: level, main: main, subs: subs)
    }

    private static func parseSubstatArray(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> [DiscSubstat]? {
        guard i < count, ptr[i] == 0x5B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, count, &i)
        guard i < count else { return nil }
        var out: [DiscSubstat] = []
        if ptr[i] == 0x5D { i &+= 1; return out }
        out.reserveCapacity(4)
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x7B else { return nil }
            i &+= 1
            var seen: UInt8 = 0
            var amount: StatAmount?
            var rolls: SubstatRolls = .unknown
            while true {
                PlainJSON.skipWS(ptr, count, &i)
                let kStart = i
                guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
                let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
                PlainJSON.skipWS(ptr, count, &i)
                guard i < count, ptr[i] == 0x3A else { return nil }
                i &+= 1
                PlainJSON.skipWS(ptr, count, &i)
                if keyLen == 6 && PlainJSON.equalsLiteral(ptr, keyStart, 6, "amount") {
                    guard (seen & 1) == 0, let a = parseStatAmount(ptr, count, &i) else { return nil }
                    amount = a; seen |= 1
                } else if keyLen == 5 && PlainJSON.equalsLiteral(ptr, keyStart, 5, "rolls") {
                    guard (seen & 2) == 0 else { return nil }
                    if PlainJSON.consumeNull(ptr, count, &i) {
                        rolls = .unknown
                    } else {
                        guard let v = PlainJSON.parseSignedInt(ptr, count, &i) else { return nil }
                        rolls = .exact(v)
                    }
                    seen |= 2
                } else {
                    return nil
                }
                PlainJSON.skipWS(ptr, count, &i)
                guard i < count else { return nil }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { i &+= 1; break }
                return nil
            }
            guard seen == 3, let amount else { return nil }
            out.append(DiscSubstat(amount, rolls: rolls))
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x5D { i &+= 1; return out }
            return nil
        }
    }

    private static func parseStatAmount(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> StatAmount? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var seen: UInt8 = 0
        var stat: StatKind?
        var value = 0.0
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            if keyLen == 4 && PlainJSON.equalsLiteral(ptr, keyStart, 4, "stat") {
                guard (seen & 1) == 0, let parsed = parseStatKindString(ptr, count, &i) else { return nil }
                stat = parsed; seen |= 1
            } else if keyLen == 5 && PlainJSON.equalsLiteral(ptr, keyStart, 5, "value") {
                guard (seen & 2) == 0, let v = parseDouble(ptr, count, &i) else { return nil }
                value = v; seen |= 2
            } else {
                return nil
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }
        guard seen == 3, let stat else { return nil }
        return StatAmount(stat, value)
    }

    private static func parseEquippedEngine(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> EquippedEngine? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var seen: UInt8 = 0
        var id = 0, level = 0, modification = 0, refinement = 0
        var rarity: Rarity?
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
            let keyStart = kStart &+ 1, keyLen = (i &- 1) &- keyStart
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            switch keyLen {
            case 2 where PlainJSON.equalsLiteral(ptr, keyStart, 2, "id"):
                guard (seen & 1) == 0, let v = PlainJSON.parseSignedInt(ptr, count, &i) else { return nil }
                id = v; seen |= 1
            case 5 where PlainJSON.equalsLiteral(ptr, keyStart, 5, "level"):
                guard (seen & 2) == 0, let v = PlainJSON.parseSignedInt(ptr, count, &i) else { return nil }
                level = v; seen |= 2
            case 6 where PlainJSON.equalsLiteral(ptr, keyStart, 6, "rarity"):
                guard (seen & 8) == 0 else { return nil }
                if !PlainJSON.consumeNull(ptr, count, &i) {
                    guard let r = parseRarity(ptr, count, &i) else { return nil }
                    rarity = r
                }
                seen |= 8
            case 10 where PlainJSON.equalsLiteral(ptr, keyStart, 10, "refinement"):
                guard (seen & 16) == 0, let v = PlainJSON.parseSignedInt(ptr, count, &i) else { return nil }
                refinement = v; seen |= 16
            case 12 where PlainJSON.equalsLiteral(ptr, keyStart, 12, "modification"):
                guard (seen & 4) == 0, let v = PlainJSON.parseSignedInt(ptr, count, &i) else { return nil }
                modification = v; seen |= 4
            default:
                return nil
            }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; break }
            return nil
        }
        guard (seen & 23) == 23 else { return nil }
        return EquippedEngine(id: id, rarity: rarity, level: level, modification: modification, refinement: refinement)
    }

    private static func parseSkillsMap(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> [SkillKind: Int]? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, count, &i)
        guard i < count else { return nil }
        var map: [SkillKind: Int] = [:]
        if ptr[i] == 0x7D { i &+= 1; return map }
        map.reserveCapacity(6)
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            let kStart = i
            guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
            let ks = kStart &+ 1, kl = (i &- 1) &- ks
            let kind: SkillKind? = switch kl {
            case 4 where PlainJSON.equalsLiteral(ptr, ks, 4, "core"): .core
            case 5:
                if PlainJSON.equalsLiteral(ptr, ks, 5, "basic") { .basic }
                else if PlainJSON.equalsLiteral(ptr, ks, 5, "dodge") { .dodge }
                else if PlainJSON.equalsLiteral(ptr, ks, 5, "chain") { .chain }
                else { nil }
            case 6 where PlainJSON.equalsLiteral(ptr, ks, 6, "assist"): .assist
            case 7 where PlainJSON.equalsLiteral(ptr, ks, 7, "special"): .special
            default: nil
            }
            guard let kind, map[kind] == nil else { return nil }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            guard let v = PlainJSON.parseSignedInt(ptr, count, &i) else { return nil }
            map[kind] = v
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; return map }
            return nil
        }
    }

    private static func parseStatSheet(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> StatSheet? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        PlainJSON.skipWS(ptr, count, &i)
        guard i < count else { return nil }
        var map: StatSheet = [:]
        if ptr[i] == 0x7D { i &+= 1; return map }
        map.reserveCapacity(8)
        while true {
            PlainJSON.skipWS(ptr, count, &i)
            guard let stat = parseStatKindString(ptr, count, &i), map[stat] == nil else { return nil }
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x3A else { return nil }
            i &+= 1
            PlainJSON.skipWS(ptr, count, &i)
            guard let v = parseDouble(ptr, count, &i) else { return nil }
            map[stat] = v
            PlainJSON.skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x7D { i &+= 1; return map }
            return nil
        }
    }

    @inline(__always)
    private static func asciiString(_ ptr: UnsafePointer<UInt8>, _ start: Int, _ end: Int) -> String {
        let len = end &- start
        if len == 0 { return "" }
        return String(decoding: UnsafeBufferPointer(start: ptr + start, count: len), as: UTF8.self)
    }

    @inline(__always)
    private static func parseQuotedInt(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Int? {
        guard i < count, ptr[i] == 0x22 else { return nil }
        i &+= 1
        guard let v = PlainJSON.parseSignedInt(ptr, count, &i), i < count, ptr[i] == 0x22 else { return nil }
        i &+= 1
        return v
    }

    @inline(__always)
    private static func parseRarity(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Rarity? {
        let sStart = i
        guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
        let start = sStart &+ 1, len = (i &- 1) &- start
        guard len == 1 else { return nil }
        switch ptr[start] {
        case 0x53: return .s
        case 0x41: return .a
        case 0x42: return .b
        case 0x3F: return .unknown
        default: return nil
        }
    }

    @inline(__always)
    private static func parseStatKindString(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> StatKind? {
        let sStart = i
        guard PlainJSON.skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
        let s = sStart &+ 1, len = (i &- 1) &- s
        switch len {
        case 2 where PlainJSON.equalsLiteral(ptr, s, 2, "hp"): return .hp
        case 3:
            if PlainJSON.equalsLiteral(ptr, s, 3, "atk") { return .atk }
            if PlainJSON.equalsLiteral(ptr, s, 3, "def") { return .def }
            if PlainJSON.equalsLiteral(ptr, s, 3, "pen") { return .pen }
        case 6:
            if PlainJSON.equalsLiteral(ptr, s, 6, "flatHP") { return .flatHP }
            if PlainJSON.equalsLiteral(ptr, s, 6, "iceDMG") { return .iceDMG }
            if PlainJSON.equalsLiteral(ptr, s, 6, "impact") { return .impact }
        case 7:
            if PlainJSON.equalsLiteral(ptr, s, 7, "critDMG") { return .critDMG }
            if PlainJSON.equalsLiteral(ptr, s, 7, "flatATK") { return .flatATK }
            if PlainJSON.equalsLiteral(ptr, s, 7, "flatDEF") { return .flatDEF }
            if PlainJSON.equalsLiteral(ptr, s, 7, "fireDMG") { return .fireDMG }
            if PlainJSON.equalsLiteral(ptr, s, 7, "windDMG") { return .windDMG }
        case 8:
            if PlainJSON.equalsLiteral(ptr, s, 8, "critRate") { return .critRate }
            if PlainJSON.equalsLiteral(ptr, s, 8, "penRatio") { return .penRatio }
            if PlainJSON.equalsLiteral(ptr, s, 8, "etherDMG") { return .etherDMG }
        case 9 where PlainJSON.equalsLiteral(ptr, s, 9, "hpPercent"): return .hpPercent
        case 10:
            if PlainJSON.equalsLiteral(ptr, s, 10, "atkPercent") { return .atkPercent }
            if PlainJSON.equalsLiteral(ptr, s, 10, "defPercent") { return .defPercent }
            if PlainJSON.equalsLiteral(ptr, s, 10, "sheerForce") { return .sheerForce }
        case 11:
            if PlainJSON.equalsLiteral(ptr, s, 11, "energyRegen") { return .energyRegen }
            if PlainJSON.equalsLiteral(ptr, s, 11, "electricDMG") { return .electricDMG }
            if PlainJSON.equalsLiteral(ptr, s, 11, "physicalDMG") { return .physicalDMG }
        case 13 where PlainJSON.equalsLiteral(ptr, s, 13, "impactPercent"): return .impactPercent
        case 14 where PlainJSON.equalsLiteral(ptr, s, 14, "anomalyMastery"): return .anomalyMastery
        case 18:
            if PlainJSON.equalsLiteral(ptr, s, 18, "anomalyProficiency") { return .anomalyProficiency }
            if PlainJSON.equalsLiteral(ptr, s, 18, "energyRegenPercent") { return .energyRegenPercent }
        case 21 where PlainJSON.equalsLiteral(ptr, s, 21, "anomalyMasteryPercent"): return .anomalyMasteryPercent
        default: break
        }
        return nil
    }

    @inline(__always)
    private static func parseGameDate(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Date? {
        guard let v = parseDouble(ptr, count, &i), v.isFinite, v >= minDateRef, v < maxDateRef else { return nil }
        return Date(timeIntervalSinceReferenceDate: v)
    }

    private static let pow10: [Double] = [
        1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7,
        1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15,
    ]

    @inline(__always)
    private static func parseDouble(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Double? {
        guard i < count else { return nil }
        let start = i
        var negative = false
        if ptr[i] == 0x2D {
            negative = true
            i &+= 1
            guard i < count else { return nil }
        }
        let intStart = i
        var mantissa: UInt64 = 0
        var totalDigits = 0
        if ptr[i] == 0x30 {
            i &+= 1
            totalDigits = 1
            if i < count, (ptr[i] &- 0x30) <= 9 { return nil }
        } else {
            while i < count {
                let d = ptr[i] &- 0x30
                if d > 9 { break }
                if totalDigits <= 15 { mantissa = mantissa &* 10 &+ UInt64(d) }
                totalDigits &+= 1
                i &+= 1
            }
        }
        guard i > intStart else { return nil }
        var fracDigits = 0
        if i < count, ptr[i] == 0x2E {
            i &+= 1
            let fracStart = i
            while i < count {
                let d = ptr[i] &- 0x30
                if d > 9 { break }
                if totalDigits <= 15 { mantissa = mantissa &* 10 &+ UInt64(d) }
                totalDigits &+= 1
                fracDigits &+= 1
                i &+= 1
            }
            guard i > fracStart else { return nil }
        }
        var hasExp = false
        if i < count, (ptr[i] == 0x65 || ptr[i] == 0x45) {
            hasExp = true
            i &+= 1
            if i < count, (ptr[i] == 0x2B || ptr[i] == 0x2D) { i &+= 1 }
            let expStart = i
            while i < count, (ptr[i] &- 0x30) <= 9 { i &+= 1 }
            guard i > expStart else { return nil }
        }
        if !hasExp && totalDigits <= 15 && fracDigits <= 15 {
            let mag = fracDigits == 0 ? Double(mantissa) : (Double(mantissa) / pow10[fracDigits])
            return negative ? -mag : mag
        }
        let len = i &- start
        guard len < 64 else { return nil }
        return withUnsafeTemporaryAllocation(of: CChar.self, capacity: len &+ 1) { buf in
            guard let dst = buf.baseAddress else { return nil }
            memcpy(dst, ptr + start, len)
            dst[len] = 0
            var endPtr: UnsafeMutablePointer<CChar>?
            let val = Darwin.strtod(dst, &endPtr)
            guard let endPtr, endPtr - dst == len, val.isFinite else { return nil }
            return val
        }
    }
}

private extension FastStoreBuildsRosterCodec.ByteWriter {
    @inline(__always)
    mutating func quotedRawASCII(_ string: String) {
        var s = string
        s.withUTF8 { utf8 in
            if let p = utf8.baseAddress { bytes(p, count: utf8.count) }
        }
    }
}
