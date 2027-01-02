import Foundation

enum FastWatchWireCodec {
    static func encode(_ snapshot: WatchStationSnapshot) -> Data? {
        guard snapshot.results == nil, snapshot.checkedInArt == nil else { return nil }
        var w = Writer()
        w.raw("{\"schemaVersion\":")
        w.int(snapshot.schemaVersion)
        if let rev = snapshot.revision {
            w.raw(",\"revision\":")
            w.uint64(rev)
        }
        w.raw(",\"syncedAt\":")
        guard w.date(snapshot.syncedAt) else { return nil }
        if let uid = snapshot.uid {
            w.raw(",\"uid\":")
            w.string(uid.rawValue)
        }
        if let proxyName = snapshot.proxyName {
            w.raw(",\"proxyName\":")
            w.string(proxyName)
        }
        w.raw(",\"region\":")
        w.string(snapshot.region.rawValue)
        w.raw(",\"themeAccent\":")
        w.string(snapshot.themeAccent.rawValue)
        if let battery = snapshot.battery {
            w.raw(",\"battery\":")
            guard w.battery(battery) else { return nil }
        }
        if let dailies = snapshot.dailies {
            w.raw(",\"dailies\":")
            guard w.dailies(dailies) else { return nil }
        }
        w.raw(",\"weeklies\":")
        guard w.weeklies(snapshot.weeklies) else { return nil }
        w.raw(",\"timers\":[")
        for (idx, timer) in snapshot.timers.enumerated() {
            if idx > 0 { w.byte(0x2C) }
            guard w.deadline(timer) else { return nil }
        }
        w.byte(0x5D)
        if let finishes = snapshot.finishesUnlocked {
            w.raw(",\"finishesUnlocked\":")
            w.bool(finishes)
        }
        if let isEstimate = snapshot.isEstimate {
            w.raw(",\"isEstimate\":")
            w.bool(isEstimate)
        }
        w.byte(0x7D)
        return Data(w.bytes)
    }

    static func decode(_ data: Data) -> WatchStationSnapshot? {
        data.withUnsafeBytes { raw in
            var s = Scanner(bytes: raw.bindMemory(to: UInt8.self))
            guard let snapshot = s.parseSnapshot() else { return nil }
            s.skipWS()
            guard s.index == s.count else { return nil }
            return snapshot
        }
    }

    private struct Writer {
        var bytes: [UInt8] = []

        init() { bytes.reserveCapacity(1536) }

        @inline(__always) mutating func byte(_ b: UInt8) { bytes.append(b) }

        @inline(__always)
        mutating func raw(_ literal: StaticString) {
            literal.withUTF8Buffer { bytes.append(contentsOf: $0) }
        }

        @inline(__always)
        mutating func bool(_ value: Bool) {
            if value {
                raw("true")
            } else {
                raw("false")
            }
        }

        @inline(__always)
        mutating func int(_ value: Int) {
            if value == 0 { bytes.append(0x30); return }
            if value < 0 { bytes.append(0x2D) }
            uint64(UInt64(value.magnitude))
        }

        @inline(__always)
        mutating func uint64(_ value: UInt64) {
            if value < 10 { bytes.append(UInt8(value) &+ 0x30); return }
            var buf: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                      UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)
                = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
            var v = value
            var n = 0
            withUnsafeMutableBytes(of: &buf) { ptr in
                while v > 0 {
                    ptr[n] = UInt8(v % 10) &+ 0x30
                    v /= 10
                    n &+= 1
                }
                var k = n &- 1
                while k >= 0 {
                    bytes.append(ptr[k])
                    k &-= 1
                }
            }
        }

        @inline(__always)
        mutating func date(_ value: Date) -> Bool {
            let t = value.timeIntervalSinceReferenceDate
            guard t.isFinite else { return false }
            let rounded = t.rounded(.towardZero)
            if rounded == t && abs(t) < 9e15 {
                int(Int(rounded))
            } else {
                bytes.append(contentsOf: String(t).utf8)
            }
            return true
        }

        @inline(__always)
        mutating func string(_ value: String) {
            bytes.append(0x22)
            let fastDone = value.utf8.withContiguousStorageIfAvailable { buf -> Bool in
                var i = 0
                let count = buf.count
                while i < count {
                    let b = buf[i]
                    if b < 0x20 || b == 0x22 || b == 0x5C {
                        return false
                    }
                    i &+= 1
                }
                bytes.append(contentsOf: buf)
                return true
            } ?? false
            if !fastDone {
                for b in value.utf8 {
                    switch b {
                    case 0x22: bytes.append(0x5C); bytes.append(0x22)
                    case 0x5C: bytes.append(0x5C); bytes.append(0x5C)
                    case 0x08: bytes.append(0x5C); bytes.append(0x62)
                    case 0x0C: bytes.append(0x5C); bytes.append(0x66)
                    case 0x0A: bytes.append(0x5C); bytes.append(0x6E)
                    case 0x0D: bytes.append(0x5C); bytes.append(0x72)
                    case 0x09: bytes.append(0x5C); bytes.append(0x74)
                    case 0x00..<0x20:
                        let hex: [UInt8] = [0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37,
                                            0x38, 0x39, 0x61, 0x62, 0x63, 0x64, 0x65, 0x66]
                        bytes.append(contentsOf: [0x5C, 0x75, 0x30, 0x30, hex[Int(b >> 4)], hex[Int(b & 0x0F)]])
                    default:
                        bytes.append(b)
                    }
                }
            }
            bytes.append(0x22)
        }

        mutating func battery(_ b: WatchStationSnapshot.Battery) -> Bool {
            raw("{\"current\":"); int(b.current)
            raw(",\"max\":"); int(b.max)
            if let fullAt = b.fullAt {
                raw(",\"fullAt\":"); guard date(fullAt) else { return false }
            }
            raw(",\"observedAt\":"); guard date(b.observedAt) else { return false }
            byte(0x7D)
            return true
        }

        mutating func dailies(_ d: WatchStationSnapshot.Dailies) -> Bool {
            raw("{\"engagementCurrent\":"); int(d.engagementCurrent)
            raw(",\"engagementMax\":"); int(d.engagementMax)
            raw(",\"scratchCard\":"); string(d.scratchCard.rawValue)
            if let vs = d.videoStore { raw(",\"videoStore\":"); string(vs.rawValue) }
            if let ci = d.checkInSignedToday { raw(",\"checkInSignedToday\":"); bool(ci) }
            raw(",\"canClaimCheckIn\":"); bool(d.canClaimCheckIn)
            if let days = d.interKnotDaysLeft { raw(",\"interKnotDaysLeft\":"); int(days) }
            if let claimed = d.interKnotClaimedToday { raw(",\"interKnotClaimedToday\":"); bool(claimed) }
            raw(",\"resetsAt\":"); guard date(d.resetsAt) else { return false }
            byte(0x7D)
            return true
        }

        mutating func weekly(_ wk: TodaySnapshot.Weekly) -> Bool {
            raw("{\"meter\":{\"current\":"); int(wk.meter.current)
            raw(",\"max\":"); int(wk.meter.max)
            raw("},\"resetsAt\":"); guard date(wk.resetsAt) else { return false }
            byte(0x7D)
            return true
        }

        mutating func weeklies(_ wk: WatchStationSnapshot.Weeklies) -> Bool {
            byte(0x7B)
            var first = true
            if let ridu = wk.riduWeekly {
                first = false
                raw("\"riduWeekly\":"); guard weekly(ridu) else { return false }
            }
            if let lv = wk.lostVoidBounty {
                if !first { byte(0x2C) }; first = false
                raw("\"lostVoidBounty\":"); guard weekly(lv) else { return false }
            }
            if let nh = wk.notoriousHuntClears {
                if !first { byte(0x2C) }; first = false
                raw("\"notoriousHuntClears\":"); int(nh)
            }
            if !first { byte(0x2C) }
            raw("\"notoriousHuntMax\":"); int(wk.notoriousHuntMax)
            if let reset = wk.weeklyResetsAt {
                raw(",\"weeklyResetsAt\":"); guard date(reset) else { return false }
            }
            byte(0x7D)
            return true
        }

        mutating func deadline(_ dl: WatchStationSnapshot.Deadline) -> Bool {
            raw("{\"kind\":{")
            switch dl.kind {
            case .doubleDrop:
                raw("\"doubleDrop\":{}")
            case .event:
                raw("\"event\":{}")
            case .deadlyAssault(let stars, let maxStars):
                raw("\"deadlyAssault\":{")
                if let stars {
                    raw("\"stars\":"); int(stars); raw(",\"maxStars\":")
                } else {
                    raw("\"maxStars\":")
                }
                int(maxStars)
                byte(0x7D)
            case .shiyuDefense(let outcome):
                raw("\"shiyuDefense\":{")
                if let outcome {
                    raw("\"_0\":{")
                    switch outcome {
                    case .notAttempted:
                        raw("\"notAttempted\":{}")
                    case .reached(let frontier):
                        raw("\"reached\":{\"frontier\":"); int(frontier); byte(0x7D)
                    case .cleared(let rating, let frontier, let score):
                        raw("\"cleared\":{\"rating\":"); string(rating.rawValue)
                        raw(",\"frontier\":"); int(frontier)
                        if let score { raw(",\"score\":"); int(score) }
                        byte(0x7D)
                    }
                    byte(0x7D)
                }
                byte(0x7D)
            }
            raw("},\"title\":"); string(dl.title)
            raw(",\"closesAt\":"); guard date(dl.closesAt) else { return false }
            byte(0x7D)
            return true
        }
    }

    private struct Scanner {
        let bytes: UnsafeBufferPointer<UInt8>
        let count: Int
        var index: Int = 0

        init(bytes: UnsafeBufferPointer<UInt8>) {
            self.bytes = bytes
            self.count = bytes.count
        }

        @inline(__always)
        mutating func skipWS() {
            while index < count {
                let b = bytes[index]
                if b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09 { index &+= 1 } else { break }
            }
        }

        @inline(__always)
        mutating func consume(_ byte: UInt8) -> Bool {
            skipWS()
            guard index < count, bytes[index] == byte else { return false }
            index &+= 1
            return true
        }

        @inline(__always)
        mutating func consumeNull() -> Bool {
            skipWS()
            guard index &+ 4 <= count,
                  bytes[index] == 0x6E, bytes[index &+ 1] == 0x75,
                  bytes[index &+ 2] == 0x6C, bytes[index &+ 3] == 0x6C else { return false }
            index &+= 4
            return true
        }

        @inline(__always)
        mutating func readKeyRange() -> Range<Int>? {
            skipWS()
            guard index < count, bytes[index] == 0x22 else { return nil }
            index &+= 1
            let start = index
            while index < count {
                let b = bytes[index]
                if b == 0x22 {
                    let end = index
                    index &+= 1
                    return start..<end
                }
                if b == 0x5C || b < 0x20 { return nil }
                index &+= 1
            }
            return nil
        }

        @inline(__always)
        func eq(_ range: Range<Int>, _ literal: StaticString) -> Bool {
            let len = range.upperBound &- range.lowerBound
            guard len == literal.utf8CodeUnitCount, let base = bytes.baseAddress else { return false }
            return literal.withUTF8Buffer { lit in
                guard let litBase = lit.baseAddress else { return len == 0 }
                return memcmp(base + range.lowerBound, litBase, len) == 0
            }
        }

        mutating func readBool() -> Bool? {
            skipWS()
            guard index < count else { return nil }
            if bytes[index] == 0x74 {
                guard index &+ 4 <= count, bytes[index &+ 1] == 0x72,
                      bytes[index &+ 2] == 0x75, bytes[index &+ 3] == 0x65 else { return nil }
                index &+= 4
                return true
            }
            if bytes[index] == 0x66 {
                guard index &+ 5 <= count, bytes[index &+ 1] == 0x61, bytes[index &+ 2] == 0x6C,
                      bytes[index &+ 3] == 0x73, bytes[index &+ 4] == 0x65 else { return nil }
                index &+= 5
                return false
            }
            return nil
        }

        mutating func readString() -> String? {
            skipWS()
            guard index < count, bytes[index] == 0x22 else { return nil }
            index &+= 1
            let start = index
            var hasEscape = false
            while index < count {
                let b = bytes[index]
                if b == 0x22 {
                    let end = index
                    index &+= 1
                    if !hasEscape {
                        return String(validating: UnsafeBufferPointer(rebasing: bytes[start..<end]), as: UTF8.self)
                    }
                    var out: [UInt8] = []
                    out.reserveCapacity(end &- start)
                    var k = start
                    while k < end {
                        let c = bytes[k]
                        if c != 0x5C {
                            if c < 0x20 { return nil }
                            out.append(c)
                            k &+= 1
                            continue
                        }
                        k &+= 1
                        guard k < end else { return nil }
                        switch bytes[k] {
                        case 0x22: out.append(0x22)
                        case 0x5C: out.append(0x5C)
                        case 0x2F: out.append(0x2F)
                        case 0x62: out.append(0x08)
                        case 0x66: out.append(0x0C)
                        case 0x6E: out.append(0x0A)
                        case 0x72: out.append(0x0D)
                        case 0x74: out.append(0x09)
                        default: return nil
                        }
                        k &+= 1
                    }
                    return String(validating: out, as: UTF8.self)
                }
                if b == 0x5C {
                    hasEscape = true
                    index &+= 2
                    continue
                }
                if b < 0x20 { return nil }
                index &+= 1
            }
            return nil
        }

        mutating func readUInt64() -> UInt64? {
            skipWS()
            guard index < count else { return nil }
            let first = bytes[index]
            var value: UInt64 = 0
            if first == 0x30 {
                index &+= 1
                if index < count, (bytes[index] &- 0x30) <= 9 { return nil }
            } else {
                let d0 = first &- 0x30
                guard d0 <= 9 else { return nil }
                value = UInt64(d0)
                index &+= 1
                while index < count {
                    let d = bytes[index] &- 0x30
                    if d > 9 { break }
                    let (mul, o1) = value.multipliedReportingOverflow(by: 10)
                    let (add, o2) = mul.addingReportingOverflow(UInt64(d))
                    guard !o1, !o2 else { return nil }
                    value = add
                    index &+= 1
                }
            }
            if index < count {
                let next = bytes[index]
                if next == 0x2E || next == 0x65 || next == 0x45 { return nil }
            }
            return value
        }

        mutating func readInt() -> Int? {
            skipWS()
            guard index < count else { return nil }
            var negative = false
            if bytes[index] == 0x2D {
                negative = true
                index &+= 1
                guard index < count else { return nil }
            }
            guard let mag = readUInt64() else { return nil }
            if negative {
                if mag == UInt64(Int.max) + 1 { return Int.min }
                guard mag <= UInt64(Int.max) else { return nil }
                return -Int(mag)
            }
            guard mag <= UInt64(Int.max) else { return nil }
            return Int(mag)
        }

        mutating func readDate() -> Date? {
            skipWS()
            let start = index
            guard start < count else { return nil }
            if bytes[index] == 0x2D { index &+= 1 }
            let digitStart = index
            while index < count, (bytes[index] &- 0x30) <= 9 { index &+= 1 }
            guard index > digitStart else { return nil }
            var hasFracOrExp = false
            if index < count, bytes[index] == 0x2E {
                hasFracOrExp = true
                index &+= 1
                let fStart = index
                while index < count, (bytes[index] &- 0x30) <= 9 { index &+= 1 }
                guard index > fStart else { return nil }
            }
            if index < count, bytes[index] == 0x65 || bytes[index] == 0x45 {
                hasFracOrExp = true
                index &+= 1
                if index < count, bytes[index] == 0x2B || bytes[index] == 0x2D { index &+= 1 }
                let eStart = index
                while index < count, (bytes[index] &- 0x30) <= 9 { index &+= 1 }
                guard index > eStart else { return nil }
            }
            if !hasFracOrExp && (index &- digitStart) <= 15 {
                let negative = bytes[start] == 0x2D
                var v: UInt64 = 0
                var k = digitStart
                while k < index {
                    v = v &* 10 &+ UInt64(bytes[k] &- 0x30)
                    k &+= 1
                }
                let seconds = negative ? -Double(v) : Double(v)
                return Date(timeIntervalSinceReferenceDate: seconds)
            }
            guard let text = String(validating: UnsafeBufferPointer(rebasing: bytes[start..<index]), as: UTF8.self),
                  let seconds = Double(text), seconds.isFinite else { return nil }
            return Date(timeIntervalSinceReferenceDate: seconds)
        }

        mutating func readRegion() -> ServerRegion? {
            guard let r = readKeyRange(), r.count == 10 else { return nil }
            if eq(r, "prod_gf_us") { return .america }
            if eq(r, "prod_gf_eu") { return .europe }
            if eq(r, "prod_gf_jp") { return .asia }
            if eq(r, "prod_gf_sg") { return .twHKMO }
            return nil
        }

        mutating func readScratchCard() -> TodaySnapshot.ScratchCard? {
            guard let r = readKeyRange() else { return nil }
            if eq(r, "available") { return .available }
            if eq(r, "scratched") { return .scratched }
            return nil
        }

        mutating func readVideoStore() -> TodaySnapshot.VideoStore? {
            guard let r = readKeyRange() else { return nil }
            if eq(r, "closed") { return .closed }
            if eq(r, "running") { return .running }
            if eq(r, "revenueReady") { return .revenueReady }
            return nil
        }

        mutating func readRating() -> ShiyuCycle.Rating? {
            guard let r = readKeyRange() else { return nil }
            let len = r.count
            if len == 1 {
                switch bytes[r.lowerBound] {
                case 0x42: return .b
                case 0x41: return .a
                case 0x53: return .s
                default: return nil
                }
            }
            if len == 2 && bytes[r.lowerBound] == 0x53 && bytes[r.lowerBound &+ 1] == 0x2B { return .sPlus }
            return nil
        }

        mutating func readBattery() -> WatchStationSnapshot.Battery? {
            guard consume(0x7B) else { return nil }
            var current: Int?, max: Int?, fullAt: Date?, observedAt: Date?
            if !consume(0x7D) {
                while true {
                    guard let key = readKeyRange(), consume(0x3A) else { return nil }
                    switch key.count {
                    case 3 where eq(key, "max"):
                        guard let v = readInt() else { return nil }; max = v
                    case 6 where eq(key, "fullAt"):
                        if !consumeNull() { guard let d = readDate() else { return nil }; fullAt = d }
                    case 7 where eq(key, "current"):
                        guard let v = readInt() else { return nil }; current = v
                    case 10 where eq(key, "observedAt"):
                        guard let d = readDate() else { return nil }; observedAt = d
                    default:
                        return nil
                    }
                    if consume(0x2C) { continue }
                    guard consume(0x7D) else { return nil }
                    break
                }
            }
            guard let current, let max, let observedAt else { return nil }
            return WatchStationSnapshot.Battery(current: current, max: max, fullAt: fullAt, observedAt: observedAt)
        }

        mutating func readDailies() -> WatchStationSnapshot.Dailies? {
            guard consume(0x7B) else { return nil }
            var engCur: Int?, engMax: Int?, scratch: TodaySnapshot.ScratchCard?, video: TodaySnapshot.VideoStore?
            var checkIn: Bool?, canClaim: Bool?, passDays: Int?, passClaimed: Bool?, resetsAt: Date?
            if !consume(0x7D) {
                while true {
                    guard let key = readKeyRange(), consume(0x3A) else { return nil }
                    switch key.count {
                    case 8 where eq(key, "resetsAt"):
                        guard let d = readDate() else { return nil }; resetsAt = d
                    case 10 where eq(key, "videoStore"):
                        if !consumeNull() { guard let s = readVideoStore() else { return nil }; video = s }
                    case 11 where eq(key, "scratchCard"):
                        guard let s = readScratchCard() else { return nil }; scratch = s
                    case 13 where eq(key, "engagementMax"):
                        guard let v = readInt() else { return nil }; engMax = v
                    case 15 where eq(key, "canClaimCheckIn"):
                        guard let v = readBool() else { return nil }; canClaim = v
                    case 17:
                        if eq(key, "engagementCurrent") {
                            guard let v = readInt() else { return nil }; engCur = v
                        } else if eq(key, "interKnotDaysLeft") {
                            if !consumeNull() { guard let v = readInt() else { return nil }; passDays = v }
                        } else {
                            return nil
                        }
                    case 18 where eq(key, "checkInSignedToday"):
                        if !consumeNull() { guard let v = readBool() else { return nil }; checkIn = v }
                    case 21 where eq(key, "interKnotClaimedToday"):
                        if !consumeNull() { guard let v = readBool() else { return nil }; passClaimed = v }
                    default:
                        return nil
                    }
                    if consume(0x2C) { continue }
                    guard consume(0x7D) else { return nil }
                    break
                }
            }
            guard let engCur, let engMax, let scratch, let canClaim, let resetsAt else { return nil }
            return WatchStationSnapshot.Dailies(
                engagementCurrent: engCur, engagementMax: engMax, scratchCard: scratch, videoStore: video,
                checkInSignedToday: checkIn, canClaimCheckIn: canClaim, interKnotDaysLeft: passDays,
                interKnotClaimedToday: passClaimed, resetsAt: resetsAt
            )
        }

        mutating func readWeekly() -> TodaySnapshot.Weekly? {
            guard consume(0x7B) else { return nil }
            var meter: TodaySnapshot.Meter?, resetsAt: Date?
            if !consume(0x7D) {
                while true {
                    guard let key = readKeyRange(), consume(0x3A) else { return nil }
                    if eq(key, "meter") {
                        guard consume(0x7B) else { return nil }
                        var cur: Int?, max: Int?
                        if !consume(0x7D) {
                            while true {
                                guard let mk = readKeyRange(), consume(0x3A) else { return nil }
                                if eq(mk, "current") {
                                    guard let v = readInt() else { return nil }; cur = v
                                } else if eq(mk, "max") {
                                    guard let v = readInt() else { return nil }; max = v
                                } else {
                                    return nil
                                }
                                if consume(0x2C) { continue }
                                guard consume(0x7D) else { return nil }
                                break
                            }
                        }
                        guard let cur, let max else { return nil }
                        meter = TodaySnapshot.Meter(current: cur, max: max)
                    } else if eq(key, "resetsAt") {
                        guard let d = readDate() else { return nil }; resetsAt = d
                    } else {
                        return nil
                    }
                    if consume(0x2C) { continue }
                    guard consume(0x7D) else { return nil }
                    break
                }
            }
            guard let meter, let resetsAt else { return nil }
            return TodaySnapshot.Weekly(meter: meter, resetsAt: resetsAt)
        }

        mutating func readWeeklies() -> WatchStationSnapshot.Weeklies? {
            guard consume(0x7B) else { return nil }
            var ridu: TodaySnapshot.Weekly?, lostVoid: TodaySnapshot.Weekly?
            var nhClears: Int?, nhMax: Int?, weeklyReset: Date?
            if !consume(0x7D) {
                while true {
                    guard let key = readKeyRange(), consume(0x3A) else { return nil }
                    switch key.count {
                    case 10 where eq(key, "riduWeekly"):
                        if !consumeNull() { guard let v = readWeekly() else { return nil }; ridu = v }
                    case 14:
                        if eq(key, "lostVoidBounty") {
                            if !consumeNull() { guard let v = readWeekly() else { return nil }; lostVoid = v }
                        } else if eq(key, "weeklyResetsAt") {
                            if !consumeNull() { guard let d = readDate() else { return nil }; weeklyReset = d }
                        } else {
                            return nil
                        }
                    case 16 where eq(key, "notoriousHuntMax"):
                        guard let v = readInt() else { return nil }; nhMax = v
                    case 19 where eq(key, "notoriousHuntClears"):
                        if !consumeNull() { guard let v = readInt() else { return nil }; nhClears = v }
                    default:
                        return nil
                    }
                    if consume(0x2C) { continue }
                    guard consume(0x7D) else { return nil }
                    break
                }
            }
            guard let nhMax else { return nil }
            return WatchStationSnapshot.Weeklies(
                riduWeekly: ridu, lostVoidBounty: lostVoid, notoriousHuntClears: nhClears,
                notoriousHuntMax: nhMax, weeklyResetsAt: weeklyReset
            )
        }

        mutating func readShiyuOutcome() -> ShiyuCycle.Outcome? {
            guard consume(0x7B), let variant = readKeyRange(), consume(0x3A) else { return nil }
            let outcome: ShiyuCycle.Outcome
            if eq(variant, "notAttempted") {
                guard consume(0x7B), consume(0x7D) else { return nil }
                outcome = .notAttempted
            } else if eq(variant, "reached") {
                guard consume(0x7B) else { return nil }
                var frontier: Int?
                if !consume(0x7D) {
                    while true {
                        guard let k = readKeyRange(), consume(0x3A), eq(k, "frontier"),
                              let v = readInt() else { return nil }
                        frontier = v
                        if consume(0x2C) { continue }
                        guard consume(0x7D) else { return nil }
                        break
                    }
                }
                guard let frontier else { return nil }
                outcome = .reached(frontier: frontier)
            } else if eq(variant, "cleared") {
                guard consume(0x7B) else { return nil }
                var rating: ShiyuCycle.Rating?, frontier: Int?, score: Int?
                if !consume(0x7D) {
                    while true {
                        guard let k = readKeyRange(), consume(0x3A) else { return nil }
                        if eq(k, "rating") {
                            guard let parsed = readRating() else { return nil }; rating = parsed
                        } else if eq(k, "frontier") {
                            guard let v = readInt() else { return nil }; frontier = v
                        } else if eq(k, "score") {
                            if !consumeNull() { guard let v = readInt() else { return nil }; score = v }
                        } else {
                            return nil
                        }
                        if consume(0x2C) { continue }
                        guard consume(0x7D) else { return nil }
                        break
                    }
                }
                guard let rating, let frontier else { return nil }
                outcome = .cleared(rating: rating, frontier: frontier, score: score)
            } else {
                return nil
            }
            guard consume(0x7D) else { return nil }
            return outcome
        }

        mutating func readDeadlineKind() -> WatchStationSnapshot.Deadline.Kind? {
            guard consume(0x7B), let variant = readKeyRange(), consume(0x3A) else { return nil }
            let kind: WatchStationSnapshot.Deadline.Kind
            switch variant.count {
            case 5 where eq(variant, "event"):
                guard consume(0x7B), consume(0x7D) else { return nil }
                kind = .event
            case 10 where eq(variant, "doubleDrop"):
                guard consume(0x7B), consume(0x7D) else { return nil }
                kind = .doubleDrop
            case 12 where eq(variant, "shiyuDefense"):
                guard consume(0x7B) else { return nil }
                var outcome: ShiyuCycle.Outcome?
                if !consume(0x7D) {
                    while true {
                        guard let k = readKeyRange(), consume(0x3A), eq(k, "_0") else { return nil }
                        if !consumeNull() {
                            guard let parsed = readShiyuOutcome() else { return nil }
                            outcome = parsed
                        }
                        if consume(0x2C) { continue }
                        guard consume(0x7D) else { return nil }
                        break
                    }
                }
                kind = .shiyuDefense(outcome)
            case 13 where eq(variant, "deadlyAssault"):
                guard consume(0x7B) else { return nil }
                var stars: Int?, maxStars: Int?
                if !consume(0x7D) {
                    while true {
                        guard let k = readKeyRange(), consume(0x3A) else { return nil }
                        if eq(k, "stars") {
                            if !consumeNull() { guard let v = readInt() else { return nil }; stars = v }
                        } else if eq(k, "maxStars") {
                            guard let v = readInt() else { return nil }; maxStars = v
                        } else {
                            return nil
                        }
                        if consume(0x2C) { continue }
                        guard consume(0x7D) else { return nil }
                        break
                    }
                }
                guard let maxStars else { return nil }
                kind = .deadlyAssault(stars: stars, maxStars: maxStars)
            default:
                return nil
            }
            guard consume(0x7D) else { return nil }
            return kind
        }

        mutating func readTimers() -> [WatchStationSnapshot.Deadline]? {
            guard consume(0x5B) else { return nil }
            var out: [WatchStationSnapshot.Deadline] = []
            out.reserveCapacity(WatchStationSnapshot.timerLimit)
            if consume(0x5D) { return out }
            while true {
                guard out.count < WatchStationSnapshot.timerLimit, consume(0x7B) else { return nil }
                var kind: WatchStationSnapshot.Deadline.Kind?, title: String?, closesAt: Date?
                if !consume(0x7D) {
                    while true {
                        guard let k = readKeyRange(), consume(0x3A) else { return nil }
                        switch k.count {
                        case 4 where eq(k, "kind"): guard let v = readDeadlineKind() else { return nil }; kind = v
                        case 5 where eq(k, "title"): guard let v = readString() else { return nil }; title = v
                        case 8 where eq(k, "closesAt"): guard let d = readDate() else { return nil }; closesAt = d
                        default: return nil
                        }
                        if consume(0x2C) { continue }
                        guard consume(0x7D) else { return nil }
                        break
                    }
                }
                guard let kind, let title, let closesAt,
                      title.count <= WatchStationSnapshot.textLimit,
                      title.utf8.count <= 4 * WatchStationSnapshot.textLimit else { return nil }
                let dl = WatchStationSnapshot.Deadline(kind: kind, title: title, closesAt: closesAt)
                if let prev = out.last, (prev.closesAt, prev.title) > (dl.closesAt, dl.title) { return nil }
                out.append(dl)
                if consume(0x2C) { continue }
                guard consume(0x5D) else { return nil }
                return out
            }
        }

        mutating func parseSnapshot() -> WatchStationSnapshot? {
            guard consume(0x7B) else { return nil }
            var schemaVersion: Int?
            var revision: UInt64?
            var syncedAt: Date?
            var uid: GameUID?
            var proxyName: String?
            var region: ServerRegion?
            var themeAccent: WatchThemeAccent?
            var battery: WatchStationSnapshot.Battery?
            var dailies: WatchStationSnapshot.Dailies?
            var weeklies: WatchStationSnapshot.Weeklies?
            var timers: [WatchStationSnapshot.Deadline]?
            var finishesUnlocked: Bool?
            var isEstimate: Bool?
            if !consume(0x7D) {
                while true {
                    guard let key = readKeyRange(), consume(0x3A) else { return nil }
                    switch key.count {
                    case 3 where eq(key, "uid"):
                        if !consumeNull() {
                            guard let raw = readString(), let parsed = GameUID(rawValue: raw) else { return nil }
                            uid = parsed
                        }
                    case 6:
                        if eq(key, "region") {
                            guard let r = readRegion() else { return nil }; region = r
                        } else if eq(key, "timers") {
                            guard let v = readTimers() else { return nil }; timers = v
                        } else {
                            return nil
                        }
                    case 7:
                        if eq(key, "battery") {
                            if !consumeNull() { guard let v = readBattery() else { return nil }; battery = v }
                        } else if eq(key, "dailies") {
                            if !consumeNull() { guard let v = readDailies() else { return nil }; dailies = v }
                        } else {
                            return nil
                        }
                    case 8:
                        if eq(key, "syncedAt") {
                            guard let d = readDate() else { return nil }; syncedAt = d
                        } else if eq(key, "revision") {
                            if !consumeNull() { guard let v = readUInt64() else { return nil }; revision = v }
                        } else if eq(key, "weeklies") {
                            guard let v = readWeeklies() else { return nil }; weeklies = v
                        } else {
                            return nil
                        }
                    case 9 where eq(key, "proxyName"):
                        if !consumeNull() {
                            guard let v = readString(),
                                  v.count <= WatchStationSnapshot.textLimit,
                                  v.utf8.count <= 4 * WatchStationSnapshot.textLimit else { return nil }
                            proxyName = v
                        }
                    case 10 where eq(key, "isEstimate"):
                        if !consumeNull() { guard let v = readBool() else { return nil }; isEstimate = v }
                    case 11 where eq(key, "themeAccent"):
                        guard readKeyRange() != nil else { return nil }
                        themeAccent = .phosphorGreen
                    case 13 where eq(key, "schemaVersion"):
                        guard let v = readInt(), v == WatchStationSnapshot.schemaVersion else { return nil }
                        schemaVersion = v
                    case 16 where eq(key, "finishesUnlocked"):
                        if !consumeNull() { guard let v = readBool() else { return nil }; finishesUnlocked = v }
                    default:
                        return nil
                    }
                    if consume(0x2C) { continue }
                    guard consume(0x7D) else { return nil }
                    break
                }
            }
            guard schemaVersion == WatchStationSnapshot.schemaVersion,
                  let syncedAt, let region, let themeAccent, let weeklies, let timers else { return nil }
            var snapshot = WatchStationSnapshot(
                syncedAt: syncedAt, proxyName: proxyName, region: region, themeAccent: themeAccent,
                battery: battery, dailies: dailies, weeklies: weeklies, timers: timers,
                uid: uid, revision: revision
            )
            snapshot.finishesUnlocked = finishesUnlocked
            snapshot.isEstimate = isEstimate
            return snapshot
        }
    }
}
