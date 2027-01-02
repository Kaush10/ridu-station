import Foundation

enum FastEnkaTablesParser {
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
                if b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09 {
                    index &+= 1
                } else {
                    break
                }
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

        @inline(__always)
        func stringFromRange(_ range: Range<Int>) -> String? {
            String(validating: UnsafeBufferPointer(rebasing: bytes[range]), as: UTF8.self)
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
                    return unescape(start..<end)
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

        private func unescape(_ range: Range<Int>) -> String? {
            var out: [UInt8] = []
            out.reserveCapacity(range.count)
            var i = range.lowerBound
            let end = range.upperBound
            while i < end {
                let b = bytes[i]
                if b != 0x5C {
                    if b < 0x20 { return nil }
                    out.append(b)
                    i &+= 1
                    continue
                }
                i &+= 1
                guard i < end else { return nil }
                switch bytes[i] {
                case 0x22: out.append(0x22)
                case 0x5C: out.append(0x5C)
                case 0x2F: out.append(0x2F)
                case 0x62: out.append(0x08)
                case 0x66: out.append(0x0C)
                case 0x6E: out.append(0x0A)
                case 0x72: out.append(0x0D)
                case 0x74: out.append(0x09)
                case 0x75:
                    guard i &+ 4 < end, let cp = parseHex4(i &+ 1),
                          cp < 0xD800 || cp > 0xDFFF, let scalar = UnicodeScalar(cp) else { return nil }
                    for u in scalar.utf8 { out.append(u) }
                    i &+= 4
                default:
                    return nil
                }
                i &+= 1
            }
            return String(validating: out, as: UTF8.self)
        }

        @inline(__always)
        private func parseHex4(_ pos: Int) -> UInt32? {
            var val: UInt32 = 0
            for k in 0..<4 {
                let b = bytes[pos &+ k]
                let d: UInt32
                if b >= 0x30 && b <= 0x39 { d = UInt32(b &- 0x30) }
                else if b >= 0x41 && b <= 0x46 { d = UInt32(b &- 0x37) }
                else if b >= 0x61 && b <= 0x66 { d = UInt32(b &- 0x57) }
                else { return nil }
                val = (val << 4) | d
            }
            return val
        }

        mutating func readCanonicalIntKey() -> (rawRange: Range<Int>, intValue: Int?)? {
            skipWS()
            guard index < count, bytes[index] == 0x22 else { return nil }
            index &+= 1
            let start = index
            while index < count {
                let b = bytes[index]
                if b == 0x22 {
                    let end = index
                    index &+= 1
                    return (start..<end, Self.parseCanonicalInt(bytes, start, end))
                }
                if b == 0x5C || b < 0x20 { return nil }
                index &+= 1
            }
            return nil
        }

        @inline(__always)
        private static func parseCanonicalInt(_ bytes: UnsafeBufferPointer<UInt8>, _ start: Int, _ end: Int) -> Int? {
            guard start < end else { return nil }
            var i = start
            var negative = false
            var value: UInt64 = 0
            let first = bytes[i]
            if first == 0x2D {
                negative = true
                i &+= 1
                guard i < end else { return nil }
                let d0 = bytes[i] &- 0x30
                guard d0 >= 1 && d0 <= 9 else { return nil }
                value = UInt64(d0)
                i &+= 1
            } else if first == 0x30 {
                i &+= 1
                return i == end ? 0 : nil
            } else {
                let d0 = first &- 0x30
                guard d0 >= 1 && d0 <= 9 else { return nil }
                value = UInt64(d0)
                i &+= 1
            }
            while i < end {
                let d = bytes[i] &- 0x30
                guard d <= 9 else { return nil }
                let (mul, o1) = value.multipliedReportingOverflow(by: 10)
                let (add, o2) = mul.addingReportingOverflow(UInt64(d))
                guard !o1, !o2 else { return nil }
                value = add
                i &+= 1
            }
            if negative {
                if value == UInt64(Int.max) + 1 { return Int.min }
                guard value <= UInt64(Int.max) else { return nil }
                return -Int(value)
            }
            guard value <= UInt64(Int.max) else { return nil }
            return Int(value)
        }

        mutating func readStrictInt() -> Int? {
            skipWS()
            guard index < count else { return nil }
            var negative = false
            if bytes[index] == 0x2D {
                negative = true
                index &+= 1
                guard index < count else { return nil }
            }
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
            if negative {
                if value == UInt64(Int.max) + 1 { return Int.min }
                guard value <= UInt64(Int.max) else { return nil }
                return -Int(value)
            }
            guard value <= UInt64(Int.max) else { return nil }
            return Int(value)
        }

        mutating func skipValue() -> Bool {
            skipWS()
            guard index < count else { return false }
            let first = bytes[index]
            switch first {
            case 0x22:
                index &+= 1
                while index < count {
                    let b = bytes[index]
                    if b == 0x22 { index &+= 1; return true }
                    if b == 0x5C {
                        index &+= 2
                        if index > count { return false }
                        continue
                    }
                    if b < 0x20 { return false }
                    index &+= 1
                }
                return false
            case 0x7B, 0x5B:
                var depth = 0
                var inString = false
                var escaped = false
                while index < count {
                    let b = bytes[index]
                    if inString {
                        if escaped { escaped = false }
                        else if b == 0x5C { escaped = true }
                        else if b == 0x22 { inString = false }
                        else if b < 0x20 { return false }
                    } else if b == 0x22 {
                        inString = true
                    } else if b == 0x7B || b == 0x5B {
                        depth &+= 1
                    } else if b == 0x7D || b == 0x5D {
                        depth &-= 1
                        if depth == 0 { index &+= 1; return true }
                    }
                    index &+= 1
                }
                return false
            case 0x74:
                guard index &+ 4 <= count, bytes[index &+ 1] == 0x72,
                      bytes[index &+ 2] == 0x75, bytes[index &+ 3] == 0x65 else { return false }
                index &+= 4
                return true
            case 0x66:
                guard index &+ 5 <= count, bytes[index &+ 1] == 0x61, bytes[index &+ 2] == 0x6C,
                      bytes[index &+ 3] == 0x73, bytes[index &+ 4] == 0x65 else { return false }
                index &+= 5
                return true
            case 0x6E:
                return consumeNull()
            default:
                if first == 0x2D { index &+= 1; guard index < count else { return false } }
                let digitStart = index
                while index < count, (bytes[index] &- 0x30) <= 9 { index &+= 1 }
                guard index > digitStart else { return false }
                if index < count, bytes[index] == 0x2E {
                    index &+= 1
                    let fStart = index
                    while index < count, (bytes[index] &- 0x30) <= 9 { index &+= 1 }
                    guard index > fStart else { return false }
                }
                if index < count, bytes[index] == 0x65 || bytes[index] == 0x45 {
                    index &+= 1
                    if index < count, bytes[index] == 0x2B || bytes[index] == 0x2D { index &+= 1 }
                    let eStart = index
                    while index < count, (bytes[index] &- 0x30) <= 9 { index &+= 1 }
                    guard index > eStart else { return false }
                }
                return true
            }
        }

        mutating func readIntPropMap() -> [Int: Int]? {
            guard consume(0x7B) else { return nil }
            var map: [Int: Int] = [:]
            if consume(0x7D) { return map }
            while true {
                guard let key = readCanonicalIntKey(), consume(0x3A) else { return nil }
                if let id = key.intValue {
                    guard let val = readStrictInt() else { return nil }
                    map[id] = val
                } else {
                    guard skipValue() else { return nil }
                }
                if consume(0x2C) { continue }
                guard consume(0x7D) else { return nil }
                return map
            }
        }

        mutating func readStat() -> EnkaProperty? {
            guard consume(0x7B) else { return nil }
            var propID: Int?
            var propVal: Int?
            if consume(0x7D) { return nil }
            while true {
                guard let key = readKeyRange(), consume(0x3A) else { return nil }
                if eq(key, "PropertyId") {
                    guard let v = readStrictInt() else { return nil }
                    propID = v
                } else if eq(key, "PropertyValue") {
                    guard let v = readStrictInt() else { return nil }
                    propVal = v
                } else {
                    guard skipValue() else { return nil }
                }
                if consume(0x2C) { continue }
                guard consume(0x7D) else { return nil }
                break
            }
            guard let propID, let propVal else { return nil }
            return EnkaProperty(id: propID, value: propVal)
        }

        mutating func readDamageStats() -> [StatKind]? {
            guard consume(0x5B) else { return nil }
            var out: [StatKind] = []
            if consume(0x5D) { return out }
            while true {
                guard let r = readKeyRange() else { return nil }
                switch r.count {
                case 3 where eq(r, "Ice"): out.append(.iceDMG)
                case 4:
                    if eq(r, "Fire") { out.append(.fireDMG) }
                    else if eq(r, "Elec") { out.append(.electricDMG) }
                    else if eq(r, "Wind") { out.append(.windDMG) }
                case 5 where eq(r, "Ether"): out.append(.etherDMG)
                case 7 where eq(r, "Physics"): out.append(.physicalDMG)
                default: break
                }
                if consume(0x2C) { continue }
                guard consume(0x5D) else { return nil }
                return out
            }
        }

        @inline(__always)
        mutating func readSpecialty() -> Specialty? {
            guard let r = readKeyRange() else { return nil }
            switch r.count {
            case 4 where eq(r, "Stun"): return .stun
            case 6 where eq(r, "Attack"): return .attack
            case 7:
                if eq(r, "Anomaly") { return .anomaly }
                if eq(r, "Support") { return .support }
                if eq(r, "Defense") { return .defense }
                if eq(r, "Rupture") { return .rupture }
                if eq(r, "Armorer") { return .armorer }
            default: break
            }
            guard let s = stringFromRange(r) else { return nil }
            return Specialty(rawValue: s)
        }
    }

    static func parseLocs(_ data: Data) -> [String: String]? {
        data.withUnsafeBytes { raw in
            var s = Scanner(bytes: raw.bindMemory(to: UInt8.self))
            guard s.consume(0x7B) else { return nil }
            var result: [String: String]?
            if !s.consume(0x7D) {
                while true {
                    guard let key = s.readKeyRange(), s.consume(0x3A) else { return nil }
                    if s.eq(key, "en") {
                        guard s.consume(0x7B) else { return nil }
                        var map: [String: String] = [:]
                        map.reserveCapacity(256)
                        if !s.consume(0x7D) {
                            while true {
                                guard let k = s.readString(), s.consume(0x3A) else { return nil }
                                s.skipWS()
                                if s.index < s.count, s.bytes[s.index] == 0x22 {
                                    guard let v = s.readString() else { return nil }
                                    map[k] = v
                                } else {
                                    guard s.skipValue() else { return nil }
                                }
                                if s.consume(0x2C) { continue }
                                guard s.consume(0x7D) else { return nil }
                                break
                            }
                        }
                        result = map
                    } else {
                        guard s.skipValue() else { return nil }
                    }
                    if s.consume(0x2C) { continue }
                    guard s.consume(0x7D) else { return nil }
                    break
                }
            }
            s.skipWS()
            guard s.index == s.count else { return nil }
            return result
        }
    }

    static func parseAgents(_ data: Data, name: (String) -> String?) -> [AgentID: EnkaTables.Agent]? {
        data.withUnsafeBytes { raw in
            var s = Scanner(bytes: raw.bindMemory(to: UInt8.self))
            guard s.consume(0x7B) else { return nil }
            let expectedPromotions = StatCalculator.Progression.promotions.count
            let expectedCores = StatCalculator.Progression.coreEnhancements.count
            var agents: [AgentID: EnkaTables.Agent] = [:]
            agents.reserveCapacity(68)
            if !s.consume(0x7D) {
                while true {
                    guard let key = s.readCanonicalIntKey(), s.consume(0x3A) else { return nil }
                    guard let id = key.intValue else {
                        guard s.skipValue() else { return nil }
                        if s.consume(0x2C) { continue }
                        guard s.consume(0x7D) else { return nil }
                        break
                    }
                    guard s.consume(0x7B) else { return nil }
                    var nameKey: String?
                    var specialty: Specialty?
                    var baseProps: [Int: Int]?
                    var growthProps: [Int: Int]?
                    var promotionProps: [[Int: Int]]?
                    var coreProps: [[Int: Int]]?
                    var damageStats: [StatKind] = []
                    if !s.consume(0x7D) {
                        while true {
                            guard let field = s.readKeyRange(), s.consume(0x3A) else { return nil }
                            switch field.count {
                            case 4 where s.eq(field, "Name"):
                                guard let v = s.readString() else { return nil }
                                nameKey = v
                            case 9 where s.eq(field, "BaseProps"):
                                guard let v = s.readIntPropMap() else { return nil }
                                baseProps = v
                            case 11 where s.eq(field, "GrowthProps"):
                                guard let v = s.readIntPropMap() else { return nil }
                                growthProps = v
                            case 12 where s.eq(field, "ElementTypes"):
                                if !s.consumeNull() {
                                    guard let arr = s.readDamageStats() else { return nil }
                                    damageStats = arr
                                }
                            case 14:
                                if s.eq(field, "ProfessionType") {
                                    guard let v = s.readSpecialty() else { return nil }
                                    specialty = v
                                } else if s.eq(field, "PromotionProps") {
                                    guard s.consume(0x5B) else { return nil }
                                    var arr: [[Int: Int]] = []
                                    arr.reserveCapacity(expectedPromotions)
                                    if !s.consume(0x5D) {
                                        while true {
                                            guard let m = s.readIntPropMap() else { return nil }
                                            arr.append(m)
                                            if s.consume(0x2C) { continue }
                                            guard s.consume(0x5D) else { return nil }
                                            break
                                        }
                                    }
                                    promotionProps = arr
                                } else {
                                    guard s.skipValue() else { return nil }
                                }
                            case 20 where s.eq(field, "CoreEnhancementProps"):
                                guard s.consume(0x5B) else { return nil }
                                var arr: [[Int: Int]] = []
                                arr.reserveCapacity(expectedCores)
                                if !s.consume(0x5D) {
                                    while true {
                                        guard let m = s.readIntPropMap() else { return nil }
                                        arr.append(m)
                                        if s.consume(0x2C) { continue }
                                        guard s.consume(0x5D) else { return nil }
                                        break
                                    }
                                }
                                coreProps = arr
                            default:
                                guard s.skipValue() else { return nil }
                            }
                            if s.consume(0x2C) { continue }
                            guard s.consume(0x7D) else { return nil }
                            break
                        }
                    }
                    if let nameKey, let specialty,
                       let baseProps, let growthProps,
                       let promotionProps, promotionProps.count == expectedPromotions,
                       let coreProps, coreProps.count == expectedCores {
                        agents[AgentID(id)] = EnkaTables.Agent(
                            name: name(nameKey), specialty: specialty, damageStats: damageStats,
                            baseProps: baseProps, growthProps: growthProps,
                            promotionProps: promotionProps, coreProps: coreProps
                        )
                    }
                    if s.consume(0x2C) { continue }
                    guard s.consume(0x7D) else { return nil }
                    break
                }
            }
            s.skipWS()
            guard s.index == s.count else { return nil }
            return agents
        }
    }

    static func parseEngines(_ data: Data, name: (String) -> String?) -> [Int: EnkaTables.Engine]? {
        data.withUnsafeBytes { raw in
            var s = Scanner(bytes: raw.bindMemory(to: UInt8.self))
            guard s.consume(0x7B) else { return nil }
            var engines: [Int: EnkaTables.Engine] = [:]
            engines.reserveCapacity(112)
            if !s.consume(0x7D) {
                while true {
                    guard let key = s.readCanonicalIntKey(), s.consume(0x3A) else { return nil }
                    guard let id = key.intValue else {
                        guard s.skipValue() else { return nil }
                        if s.consume(0x2C) { continue }
                        guard s.consume(0x7D) else { return nil }
                        break
                    }
                    guard s.consume(0x7B) else { return nil }
                    var nameKey: String?
                    var rarityRaw: Int?
                    var main: EnkaProperty?
                    var secondary: EnkaProperty?
                    if !s.consume(0x7D) {
                        while true {
                            guard let field = s.readKeyRange(), s.consume(0x3A) else { return nil }
                            switch field.count {
                            case 6 where s.eq(field, "Rarity"):
                                guard let v = s.readStrictInt() else { return nil }
                                rarityRaw = v
                            case 8:
                                if s.eq(field, "ItemName") {
                                    guard let v = s.readString() else { return nil }
                                    nameKey = v
                                } else if s.eq(field, "MainStat") {
                                    guard let v = s.readStat() else { return nil }
                                    main = v
                                } else {
                                    guard s.skipValue() else { return nil }
                                }
                            case 13 where s.eq(field, "SecondaryStat"):
                                guard let v = s.readStat() else { return nil }
                                secondary = v
                            default:
                                guard s.skipValue() else { return nil }
                            }
                            if s.consume(0x2C) { continue }
                            guard s.consume(0x7D) else { return nil }
                            break
                        }
                    }
                    if let nameKey, let rarityRaw, let rarity = Rarity(enkaRarity: rarityRaw),
                       let main, let secondary {
                        engines[id] = EnkaTables.Engine(name: name(nameKey), rarity: rarity, main: main, secondary: secondary)
                    }
                    if s.consume(0x2C) { continue }
                    guard s.consume(0x7D) else { return nil }
                    break
                }
            }
            s.skipWS()
            guard s.index == s.count else { return nil }
            return engines
        }
    }

    static func parseEquipments(_ data: Data, name: (String) -> String?) -> ([Int: EnkaTables.Disc], [Int: EnkaTables.DiscSet])? {
        data.withUnsafeBytes { raw in
            var s = Scanner(bytes: raw.bindMemory(to: UInt8.self))
            guard s.consume(0x7B) else { return nil }
            var discs: [Int: EnkaTables.Disc]?
            var discSets: [Int: EnkaTables.DiscSet]?
            if !s.consume(0x7D) {
                while true {
                    guard let section = s.readKeyRange(), s.consume(0x3A) else { return nil }
                    if s.eq(section, "Items") {
                        guard s.consume(0x7B) else { return nil }
                        var map: [Int: EnkaTables.Disc] = [:]
                        map.reserveCapacity(128)
                        if !s.consume(0x7D) {
                            while true {
                                guard let key = s.readCanonicalIntKey(), s.consume(0x3A) else { return nil }
                                guard let id = key.intValue else {
                                    guard s.skipValue() else { return nil }
                                    if s.consume(0x2C) { continue }
                                    guard s.consume(0x7D) else { return nil }
                                    break
                                }
                                guard s.consume(0x7B) else { return nil }
                                var rarityRaw: Int?
                                var suitID: Int?
                                if !s.consume(0x7D) {
                                    while true {
                                        guard let field = s.readKeyRange(), s.consume(0x3A) else { return nil }
                                        if s.eq(field, "Rarity") {
                                            guard let v = s.readStrictInt() else { return nil }
                                            rarityRaw = v
                                        } else if s.eq(field, "SuitId") {
                                            guard let v = s.readStrictInt() else { return nil }
                                            suitID = v
                                        } else {
                                            guard s.skipValue() else { return nil }
                                        }
                                        if s.consume(0x2C) { continue }
                                        guard s.consume(0x7D) else { return nil }
                                        break
                                    }
                                }
                                if let rarityRaw, let rarity = Rarity(enkaRarity: rarityRaw), let suitID {
                                    map[id] = EnkaTables.Disc(rarity: rarity, setID: suitID)
                                }
                                if s.consume(0x2C) { continue }
                                guard s.consume(0x7D) else { return nil }
                                break
                            }
                        }
                        discs = map
                    } else if s.eq(section, "Suits") {
                        guard s.consume(0x7B) else { return nil }
                        var map: [Int: EnkaTables.DiscSet] = [:]
                        map.reserveCapacity(36)
                        if !s.consume(0x7D) {
                            while true {
                                guard let key = s.readCanonicalIntKey(), s.consume(0x3A) else { return nil }
                                guard let id = key.intValue else {
                                    guard s.skipValue() else { return nil }
                                    if s.consume(0x2C) { continue }
                                    guard s.consume(0x7D) else { return nil }
                                    break
                                }
                                guard s.consume(0x7B) else { return nil }
                                var nameKey: String?
                                var bonusProps: [Int: Int] = [:]
                                var iconPath: String?
                                if !s.consume(0x7D) {
                                    while true {
                                        guard let field = s.readKeyRange(), s.consume(0x3A) else { return nil }
                                        if s.eq(field, "Name") {
                                            guard let v = s.readString() else { return nil }
                                            nameKey = v
                                        } else if s.eq(field, "SetBonusProps") {
                                            if !s.consumeNull() {
                                                guard let parsed = s.readIntPropMap() else { return nil }
                                                bonusProps = parsed
                                            }
                                        } else if s.eq(field, "Icon") {
                                            if !s.consumeNull() {
                                                guard let v = s.readString() else { return nil }
                                                iconPath = v
                                            }
                                        } else {
                                            guard s.skipValue() else { return nil }
                                        }
                                        if s.consume(0x2C) { continue }
                                        guard s.consume(0x7D) else { return nil }
                                        break
                                    }
                                }
                                if let nameKey {
                                    let iconURL: URL?
                                    if let path = iconPath, path.hasPrefix("/ui/zzz/"), !path.contains("..") {
                                        iconURL = CompanionURL.https("https://enka.network" + path)
                                    } else {
                                        iconURL = nil
                                    }
                                    var bonus: [EnkaProperty] = []
                                    bonus.reserveCapacity(bonusProps.count)
                                    for (propID, propVal) in bonusProps {
                                        bonus.append(EnkaProperty(id: propID, value: propVal))
                                    }
                                    map[id] = EnkaTables.DiscSet(name: name(nameKey), bonus: bonus, iconURL: iconURL)
                                }
                                if s.consume(0x2C) { continue }
                                guard s.consume(0x7D) else { return nil }
                                break
                            }
                        }
                        discSets = map
                    } else {
                        guard s.skipValue() else { return nil }
                    }
                    if s.consume(0x2C) { continue }
                    guard s.consume(0x7D) else { return nil }
                    break
                }
            }
            s.skipWS()
            guard s.index == s.count, let discs, let discSets else { return nil }
            return (discs, discSets)
        }
    }

    static func parseProperties(_ data: Data, name: (String) -> String?) -> [Int: String]? {
        data.withUnsafeBytes { raw in
            var s = Scanner(bytes: raw.bindMemory(to: UInt8.self))
            guard s.consume(0x7B) else { return nil }
            var statNames: [Int: String] = [:]
            statNames.reserveCapacity(64)
            if !s.consume(0x7D) {
                while true {
                    guard let key = s.readCanonicalIntKey(), s.consume(0x3A) else { return nil }
                    guard let id = key.intValue else {
                        guard s.skipValue() else { return nil }
                        if s.consume(0x2C) { continue }
                        guard s.consume(0x7D) else { return nil }
                        break
                    }
                    guard s.consume(0x7B) else { return nil }
                    var nameKey: String?
                    if !s.consume(0x7D) {
                        while true {
                            guard let field = s.readKeyRange(), s.consume(0x3A) else { return nil }
                            if s.eq(field, "Name") {
                                guard let v = s.readString() else { return nil }
                                nameKey = v
                            } else {
                                guard s.skipValue() else { return nil }
                            }
                            if s.consume(0x2C) { continue }
                            guard s.consume(0x7D) else { return nil }
                            break
                        }
                    }
                    if let nameKey, let resolved = name(nameKey) {
                        statNames[id] = resolved
                    }
                    if s.consume(0x2C) { continue }
                    guard s.consume(0x7D) else { return nil }
                    break
                }
            }
            s.skipWS()
            guard s.index == s.count else { return nil }
            return statNames
        }
    }

    static func parseLevelRates(_ data: Data) -> [Rarity: [Int: Int]]? {
        data.withUnsafeBytes { raw in
            var s = Scanner(bytes: raw.bindMemory(to: UInt8.self))
            guard s.consume(0x7B) else { return nil }
            var rates: [Rarity: [Int: Int]]?
            if !s.consume(0x7D) {
                while true {
                    guard let section = s.readKeyRange(), s.consume(0x3A) else { return nil }
                    if s.eq(section, "Items") {
                        guard s.consume(0x5B) else { return nil }
                        var map: [Rarity: [Int: Int]] = [:]
                        if !s.consume(0x5D) {
                            while true {
                                guard s.consume(0x7B) else { return nil }
                                var rarityRaw: Int?
                                var level: Int?
                                var enhanceRate: Int?
                                if !s.consume(0x7D) {
                                    while true {
                                        guard let field = s.readKeyRange(), s.consume(0x3A) else { return nil }
                                        if s.eq(field, "Rarity") {
                                            guard let v = s.readStrictInt() else { return nil }
                                            rarityRaw = v
                                        } else if s.eq(field, "Level") {
                                            guard let v = s.readStrictInt() else { return nil }
                                            level = v
                                        } else if s.eq(field, "EnhanceRate") {
                                            guard let v = s.readStrictInt() else { return nil }
                                            enhanceRate = v
                                        } else {
                                            guard s.skipValue() else { return nil }
                                        }
                                        if s.consume(0x2C) { continue }
                                        guard s.consume(0x7D) else { return nil }
                                        break
                                    }
                                }
                                if let rarityRaw, let rarity = Rarity(enkaRarity: rarityRaw),
                                   let level, let enhanceRate {
                                    map[rarity, default: [:]][level] = enhanceRate
                                }
                                if s.consume(0x2C) { continue }
                                guard s.consume(0x5D) else { return nil }
                                break
                            }
                        }
                        rates = map
                    } else {
                        guard s.skipValue() else { return nil }
                    }
                    if s.consume(0x2C) { continue }
                    guard s.consume(0x7D) else { return nil }
                    break
                }
            }
            s.skipWS()
            guard s.index == s.count else { return nil }
            return rates
        }
    }

    static func parseEngineStars(_ data: Data) -> [Rarity: [Int: EnkaTables.EngineStar]]? {
        data.withUnsafeBytes { raw in
            var s = Scanner(bytes: raw.bindMemory(to: UInt8.self))
            guard s.consume(0x7B) else { return nil }
            var stars: [Rarity: [Int: EnkaTables.EngineStar]]?
            if !s.consume(0x7D) {
                while true {
                    guard let section = s.readKeyRange(), s.consume(0x3A) else { return nil }
                    if s.eq(section, "Items") {
                        guard s.consume(0x5B) else { return nil }
                        var map: [Rarity: [Int: EnkaTables.EngineStar]] = [:]
                        if !s.consume(0x5D) {
                            while true {
                                guard s.consume(0x7B) else { return nil }
                                var rarityRaw: Int?
                                var breakLevel: Int?
                                var starRate: Int?
                                var randRate: Int?
                                if !s.consume(0x7D) {
                                    while true {
                                        guard let field = s.readKeyRange(), s.consume(0x3A) else { return nil }
                                        switch field.count {
                                        case 6 where s.eq(field, "Rarity"):
                                            guard let v = s.readStrictInt() else { return nil }
                                            rarityRaw = v
                                        case 8:
                                            if s.eq(field, "StarRate") {
                                                guard let v = s.readStrictInt() else { return nil }
                                                starRate = v
                                            } else if s.eq(field, "RandRate") {
                                                guard let v = s.readStrictInt() else { return nil }
                                                randRate = v
                                            } else {
                                                guard s.skipValue() else { return nil }
                                            }
                                        case 10 where s.eq(field, "BreakLevel"):
                                            guard let v = s.readStrictInt() else { return nil }
                                            breakLevel = v
                                        default:
                                            guard s.skipValue() else { return nil }
                                        }
                                        if s.consume(0x2C) { continue }
                                        guard s.consume(0x7D) else { return nil }
                                        break
                                    }
                                }
                                if let rarityRaw, let rarity = Rarity(enkaRarity: rarityRaw),
                                   let breakLevel, let starRate, let randRate {
                                    map[rarity, default: [:]][breakLevel] = EnkaTables.EngineStar(
                                        mainRate: starRate, secondaryRate: randRate
                                    )
                                }
                                if s.consume(0x2C) { continue }
                                guard s.consume(0x5D) else { return nil }
                                break
                            }
                        }
                        stars = map
                    } else {
                        guard s.skipValue() else { return nil }
                    }
                    if s.consume(0x2C) { continue }
                    guard s.consume(0x7D) else { return nil }
                    break
                }
            }
            s.skipWS()
            guard s.index == s.count else { return nil }
            return stars
        }
    }
}
