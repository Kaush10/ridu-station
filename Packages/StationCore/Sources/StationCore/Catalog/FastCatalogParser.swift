import Foundation

enum FastCatalogParser {
    static func decode(_ data: Data) -> PublicCatalog? {
        data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            guard let base = bytes.baseAddress, !bytes.isEmpty else { return nil }
            var scanner = Scanner(base: base, count: bytes.count)
            guard let catalog = scanner.parseCatalog() else { return nil }
            scanner.skipWS()
            guard scanner.index == scanner.count else { return nil }
            return catalog
        }
    }

    private struct Scanner {
        private static let pow10: [Double] = [
            1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7,
            1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15,
        ]

        let base: UnsafePointer<UInt8>
        let count: Int
        var index: Int = 0

        init(base: UnsafePointer<UInt8>, count: Int) {
            self.base = base
            self.count = count
        }

        @inline(__always)
        mutating func skipWS() {
            let p = base
            let n = count
            var i = index
            while i < n {
                let b = p[i]
                if b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09 {
                    i &+= 1
                } else {
                    break
                }
            }
            index = i
        }

        @inline(__always)
        mutating func consume(_ byte: UInt8) -> Bool {
            skipWS()
            guard index < count, base[index] == byte else { return false }
            index &+= 1
            return true
        }

        @inline(__always)
        mutating func consumeNull() -> Bool {
            skipWS()
            guard index &+ 4 <= count,
                  base[index] == 0x6E, base[index &+ 1] == 0x75,
                  base[index &+ 2] == 0x6C, base[index &+ 3] == 0x6C else { return false }
            index &+= 4
            return true
        }

        @inline(__always)
        mutating func readKeyRange() -> Range<Int>? {
            skipWS()
            let p = base
            let n = count
            var i = index
            guard i < n, p[i] == 0x22 else { return nil }
            i &+= 1
            let start = i
            while i < n {
                let b = p[i]
                if b == 0x22 {
                    index = i &+ 1
                    return start..<i
                }
                if b == 0x5C || b < 0x20 { return nil }
                i &+= 1
            }
            return nil
        }

        @inline(__always)
        func eq(_ range: Range<Int>, _ literal: StaticString) -> Bool {
            let len = range.upperBound &- range.lowerBound
            guard len == literal.utf8CodeUnitCount else { return false }
            return memcmp(base + range.lowerBound, literal.utf8Start, len) == 0
        }

        @inline(__always)
        func stringFromRange(_ range: Range<Int>) -> String? {
            let len = range.upperBound &- range.lowerBound
            return String(validating: UnsafeBufferPointer(start: base + range.lowerBound, count: len), as: UTF8.self)
        }

        @inline(__always)
        func asciiString(_ start: Int, _ end: Int) -> String {
            let len = end &- start
            guard len > 0 else { return "" }
            return String(decoding: UnsafeBufferPointer(start: base + start, count: len), as: UTF8.self)
        }

        mutating func readString() -> String? {
            skipWS()
            let p = base
            let n = count
            var i = index
            guard i < n, p[i] == 0x22 else { return nil }
            i &+= 1
            let start = i
            var hasEscape = false
            var orBytes: UInt8 = 0
            while i < n {
                let b = p[i]
                if b > 0x22 && b != 0x5C {
                    orBytes |= b
                    i &+= 1
                    continue
                }
                if b == 0x22 {
                    index = i &+ 1
                    if !hasEscape {
                        if (orBytes & 0x80) == 0 {
                            return asciiString(start, i)
                        }
                        return String(validating: UnsafeBufferPointer(start: p + start, count: i &- start), as: UTF8.self)
                    }
                    return unescape(start..<i)
                }
                if b == 0x5C {
                    hasEscape = true
                    i &+= 2
                    continue
                }
                if b < 0x20 { return nil }
                orBytes |= b
                i &+= 1
            }
            return nil
        }

        private func unescape(_ range: Range<Int>) -> String? {
            var out: [UInt8] = []
            out.reserveCapacity(range.count)
            var i = range.lowerBound
            let end = range.upperBound
            while i < end {
                let b = base[i]
                if b != 0x5C {
                    if b < 0x20 { return nil }
                    out.append(b)
                    i &+= 1
                    continue
                }
                i &+= 1
                guard i < end else { return nil }
                switch base[i] {
                case 0x22: out.append(0x22)
                case 0x5C: out.append(0x5C)
                case 0x2F: out.append(0x2F)
                case 0x62: out.append(0x08)
                case 0x66: out.append(0x0C)
                case 0x6E: out.append(0x0A)
                case 0x72: out.append(0x0D)
                case 0x74: out.append(0x09)
                case 0x75:
                    guard i &+ 4 < end else { return nil }
                    guard let cp = parseHex4(i &+ 1), cp < 0xD800 || cp > 0xDFFF,
                          let scalar = UnicodeScalar(cp) else { return nil }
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
                let b = base[pos &+ k]
                let d: UInt32
                if b >= 0x30 && b <= 0x39 { d = UInt32(b &- 0x30) }
                else if b >= 0x41 && b <= 0x46 { d = UInt32(b &- 0x37) }
                else if b >= 0x61 && b <= 0x66 { d = UInt32(b &- 0x57) }
                else { return nil }
                val = (val << 4) | d
            }
            return val
        }

        @inline(__always)
        mutating func readRarity() -> Rarity? {
            guard let r = readKeyRange() else { return nil }
            if r.count == 1 {
                switch base[r.lowerBound] {
                case 0x53: return .s
                case 0x41: return .a
                case 0x42: return .b
                case 0x3F: return .unknown
                default: return nil
                }
            }
            return nil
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

        @inline(__always)
        mutating func readAttribute() -> Attribute? {
            guard let r = readKeyRange() else { return nil }
            switch r.count {
            case 3 where eq(r, "Ice"): return .ice
            case 4:
                if eq(r, "Fire") { return .fire }
                if eq(r, "Wind") { return .wind }
            case 5 where eq(r, "Ether"): return .ether
            case 8:
                if eq(r, "Physical") { return .physical }
                if eq(r, "Electric") { return .electric }
                if eq(r, "Lumiflux") { return .lumiflux }
            default: break
            }
            guard let s = stringFromRange(r) else { return nil }
            return Attribute(rawValue: s)
        }

        mutating func readInt() -> Int? {
            skipWS()
            let p = base
            let n = count
            guard index < n else { return nil }
            var negative = false
            if p[index] == 0x2D {
                negative = true
                index &+= 1
                guard index < n else { return nil }
            }
            let first = p[index]
            var value: UInt64 = 0
            if first == 0x30 {
                index &+= 1
                if index < n, (p[index] &- 0x30) <= 9 { return nil }
            } else {
                let d0 = first &- 0x30
                guard d0 <= 9 else { return nil }
                value = UInt64(d0)
                index &+= 1
                while index < n {
                    let d = p[index] &- 0x30
                    if d > 9 { break }
                    let (mul, o1) = value.multipliedReportingOverflow(by: 10)
                    let (add, o2) = mul.addingReportingOverflow(UInt64(d))
                    guard !o1, !o2 else { return nil }
                    value = add
                    index &+= 1
                }
            }
            if index < n {
                let next = p[index]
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

        mutating func readDouble() -> Double? {
            skipWS()
            let p = base
            let n = count
            let start = index
            guard start < n else { return nil }
            let negative = p[index] == 0x2D
            if negative { index &+= 1 }
            let intStart = index
            var mantissa: UInt64 = 0
            var totalDigits = 0
            while index < n {
                let d = p[index] &- 0x30
                if d > 9 { break }
                if totalDigits <= 15 {
                    mantissa = mantissa &* 10 &+ UInt64(d)
                }
                totalDigits &+= 1
                index &+= 1
            }
            guard index > intStart else { return nil }
            var fracDigits = 0
            if index < n, p[index] == 0x2E {
                index &+= 1
                let fracStart = index
                while index < n {
                    let d = p[index] &- 0x30
                    if d > 9 { break }
                    if totalDigits <= 15 {
                        mantissa = mantissa &* 10 &+ UInt64(d)
                    }
                    totalDigits &+= 1
                    fracDigits &+= 1
                    index &+= 1
                }
                guard index > fracStart else { return nil }
            }
            var hasExp = false
            if index < n, p[index] == 0x65 || p[index] == 0x45 {
                hasExp = true
                index &+= 1
                if index < n, p[index] == 0x2B || p[index] == 0x2D { index &+= 1 }
                let expStart = index
                while index < n, (p[index] &- 0x30) <= 9 { index &+= 1 }
                guard index > expStart else { return nil }
            }
            if !hasExp && totalDigits <= 15 && fracDigits <= 15 {
                let mag = fracDigits == 0 ? Double(mantissa) : (Double(mantissa) / Self.pow10[fracDigits])
                return negative ? -mag : mag
            }
            guard let text = String(validating: UnsafeBufferPointer(start: p + start, count: index &- start), as: UTF8.self),
                  let val = Double(text), val.isFinite else { return nil }
            return val
        }

        @inline(__always)
        mutating func readURL() -> URL? {
            guard let str = readString(), !str.isEmpty else { return nil }
            return URL(string: str, encodingInvalidCharacters: false) ?? URL(string: str)
        }

        mutating func readISO8601Date() -> Date? {
            skipWS()
            let p = base
            let n = count
            guard index < n, p[index] == 0x22 else { return nil }
            index &+= 1
            let start = index
            while index < n && p[index] != 0x22 {
                if p[index] == 0x5C { return nil }
                index &+= 1
            }
            guard index < n else { return nil }
            let end = index
            index &+= 1
            let len = end &- start
            guard len >= 20 else { return nil }
            @inline(__always) func d2(_ off: Int) -> Int? {
                let a = p[start &+ off] &- 0x30
                let b = p[start &+ off &+ 1] &- 0x30
                guard a <= 9, b <= 9 else { return nil }
                return Int(a) * 10 &+ Int(b)
            }
            guard p[start &+ 4] == 0x2D, p[start &+ 7] == 0x2D,
                  p[start &+ 10] == 0x54, p[start &+ 13] == 0x3A, p[start &+ 16] == 0x3A,
                  let yHi = d2(0), let yLo = d2(2),
                  let month = d2(5), let day = d2(8),
                  let hour = d2(11), let minute = d2(14), let second = d2(17)
            else { return nil }
            let year = yHi * 100 &+ yLo
            guard month >= 1 && month <= 12, day >= 1 && day <= 31,
                  hour >= 0 && hour <= 23, minute >= 0 && minute <= 59, second >= 0 && second <= 59,
                  let gameDay = GameDay(year: year, month: month, day: day) else { return nil }
            var tzOffset = 0
            if len == 20 {
                guard p[start &+ 19] == 0x5A else { return nil }
            } else if len == 25 {
                let sign = p[start &+ 19]
                guard (sign == 0x2B || sign == 0x2D), p[start &+ 22] == 0x3A,
                      let tzH = d2(20), let tzM = d2(23),
                      tzH >= 0 && tzH <= 23, tzM >= 0 && tzM <= 59 else { return nil }
                let mag = tzH * 3600 &+ tzM * 60
                tzOffset = sign == 0x2B ? mag : -mag
            } else {
                return nil
            }
            let unixSeconds = Double(gameDay.index) * 86_400.0 + Double(hour * 3600 + minute * 60 + second - tzOffset)
            return Date(timeIntervalSince1970: unixSeconds)
        }

        mutating func readStringArray() -> [String]? {
            guard consume(0x5B) else { return nil }
            var out: [String] = []
            if consume(0x5D) { return out }
            while true {
                guard let s = readString() else { return nil }
                out.append(s)
                if consume(0x2C) { continue }
                guard consume(0x5D) else { return nil }
                return out
            }
        }

        mutating func readAttributeArray() -> [Attribute]? {
            guard consume(0x5B) else { return nil }
            var out: [Attribute] = []
            if consume(0x5D) { return out }
            while true {
                guard let a = readAttribute() else { return nil }
                out.append(a)
                if consume(0x2C) { continue }
                guard consume(0x5D) else { return nil }
                return out
            }
        }

        mutating func readIntArray() -> [Int]? {
            guard consume(0x5B) else { return nil }
            var out: [Int] = []
            if consume(0x5D) { return out }
            while true {
                guard let n = readInt() else { return nil }
                out.append(n)
                if consume(0x2C) { continue }
                guard consume(0x5D) else { return nil }
                return out
            }
        }

        mutating func readArtFace() -> AgentArtFace? {
            guard consume(0x7B) else { return nil }
            var x: Double?, y: Double?, w: Double?, top: Double?
            if consume(0x7D) { return nil }
            while true {
                guard let key = readKeyRange(), consume(0x3A) else { return nil }
                if key.count == 1 {
                    switch base[key.lowerBound] {
                    case 0x78: guard let v = readDouble() else { return nil }; x = v
                    case 0x79: guard let v = readDouble() else { return nil }; y = v
                    case 0x77: guard let v = readDouble() else { return nil }; w = v
                    default: return nil
                    }
                } else if eq(key, "top") {
                    guard let v = readDouble() else { return nil }; top = v
                } else {
                    return nil
                }
                if consume(0x2C) { continue }
                guard consume(0x7D) else { return nil }
                break
            }
            guard let x, let y, let w, let top else { return nil }
            return AgentArtFace(x: x, y: y, w: w, top: top)
        }

        mutating func readAgents() -> [CatalogAgent]? {
            guard consume(0x5B) else { return nil }
            var out: [CatalogAgent] = []
            out.reserveCapacity(68)
            if consume(0x5D) { return out }
            while true {
                guard consume(0x7B) else { return nil }
                var id: Int?
                var name: String?
                var fullName: String?
                var pronoun: CatalogAgent.Pronoun?
                var rarity: Rarity?
                var specialty: Specialty?
                var attribute: Attribute?
                var subAttribute: CatalogAgent.SubAttribute?
                var faction: String?
                var portrait: URL?
                var circleIcon: URL?
                var artFace: AgentArtFace?
                if !consume(0x7D) {
                    while true {
                        guard let key = readKeyRange(), consume(0x3A) else { return nil }
                        switch key.count {
                        case 2 where eq(key, "id"):
                            guard let v = readInt() else { return nil }; id = v
                        case 4 where eq(key, "name"):
                            guard let v = readString() else { return nil }; name = v
                        case 6 where eq(key, "rarity"):
                            guard let r = readRarity() else { return nil }; rarity = r
                        case 7:
                            if eq(key, "pronoun") {
                                if !consumeNull() {
                                    guard let v = readString() else { return nil }
                                    pronoun = CatalogAgent.Pronoun(rawValue: v)
                                }
                            } else if eq(key, "faction") {
                                if !consumeNull() { guard let v = readString() else { return nil }; faction = v }
                            } else if eq(key, "artFace") {
                                if !consumeNull() { guard let v = readArtFace() else { return nil }; artFace = v }
                            } else {
                                return nil
                            }
                        case 8:
                            if eq(key, "fullName") {
                                guard let v = readString() else { return nil }; fullName = v
                            } else if eq(key, "portrait") {
                                guard let v = readURL() else { return nil }; portrait = v
                            } else {
                                return nil
                            }
                        case 9:
                            if eq(key, "specialty") {
                                guard let v = readSpecialty() else { return nil }; specialty = v
                            } else if eq(key, "attribute") {
                                guard let v = readAttribute() else { return nil }; attribute = v
                            } else {
                                return nil
                            }
                        case 10 where eq(key, "circleIcon"):
                            guard let v = readURL() else { return nil }; circleIcon = v
                        case 12 where eq(key, "subAttribute"):
                            if !consumeNull() {
                                guard let v = readString() else { return nil }
                                subAttribute = CatalogAgent.SubAttribute(rawValue: v)
                            }
                        default:
                            return nil
                        }
                        if consume(0x2C) { continue }
                        guard consume(0x7D) else { return nil }
                        break
                    }
                }
                guard let id, let name, let fullName, let rarity, let specialty,
                      let attribute, let portrait, let circleIcon else { return nil }
                out.append(CatalogAgent(id: AgentID(id), name: name, fullName: fullName, pronoun: pronoun,
                                        rarity: rarity, specialty: specialty, attribute: attribute,
                                        subAttribute: subAttribute, faction: faction, portrait: portrait,
                                        circleIcon: circleIcon, artFace: artFace))
                if consume(0x2C) { continue }
                guard consume(0x5D) else { return nil }
                return out
            }
        }

        mutating func readWEngines() -> [CatalogWEngine]? {
            guard consume(0x5B) else { return nil }
            var out: [CatalogWEngine] = []
            out.reserveCapacity(112)
            if consume(0x5D) { return out }
            while true {
                guard consume(0x7B) else { return nil }
                var id: Int?
                var name: String?
                var rarity: Rarity?
                var specialty: Specialty?
                var icon: URL?
                if !consume(0x7D) {
                    while true {
                        guard let key = readKeyRange(), consume(0x3A) else { return nil }
                        switch key.count {
                        case 2 where eq(key, "id"):
                            guard let v = readInt() else { return nil }; id = v
                        case 4:
                            if eq(key, "name") {
                                guard let v = readString() else { return nil }; name = v
                            } else if eq(key, "icon") {
                                guard let v = readURL() else { return nil }; icon = v
                            } else {
                                return nil
                            }
                        case 6 where eq(key, "rarity"):
                            guard let r = readRarity() else { return nil }; rarity = r
                        case 9 where eq(key, "specialty"):
                            guard let v = readSpecialty() else { return nil }; specialty = v
                        default:
                            return nil
                        }
                        if consume(0x2C) { continue }
                        guard consume(0x7D) else { return nil }
                        break
                    }
                }
                guard let id, let name, let rarity, let specialty, let icon else { return nil }
                out.append(CatalogWEngine(id: id, name: name, rarity: rarity, specialty: specialty, icon: icon))
                if consume(0x2C) { continue }
                guard consume(0x5D) else { return nil }
                return out
            }
        }

        mutating func readBangboos() -> [CatalogBangboo]? {
            guard consume(0x5B) else { return nil }
            var out: [CatalogBangboo] = []
            out.reserveCapacity(48)
            if consume(0x5D) { return out }
            while true {
                guard consume(0x7B) else { return nil }
                var id: Int?
                var name: String?
                var rarity: Rarity?
                var attribute: Attribute?
                var faction: String?
                var portrait: URL?
                if !consume(0x7D) {
                    while true {
                        guard let key = readKeyRange(), consume(0x3A) else { return nil }
                        switch key.count {
                        case 2 where eq(key, "id"):
                            if !consumeNull() { guard let v = readInt() else { return nil }; id = v }
                        case 4 where eq(key, "name"):
                            guard let v = readString() else { return nil }; name = v
                        case 6 where eq(key, "rarity"):
                            guard let r = readRarity() else { return nil }; rarity = r
                        case 7 where eq(key, "faction"):
                            if !consumeNull() { guard let v = readString() else { return nil }; faction = v }
                        case 8 where eq(key, "portrait"):
                            if !consumeNull() { guard let v = readURL() else { return nil }; portrait = v }
                        case 9 where eq(key, "attribute"):
                            if !consumeNull() { guard let v = readAttribute() else { return nil }; attribute = v }
                        default:
                            return nil
                        }
                        if consume(0x2C) { continue }
                        guard consume(0x7D) else { return nil }
                        break
                    }
                }
                guard let name, let rarity else { return nil }
                out.append(CatalogBangboo(id: id, name: name, rarity: rarity, attribute: attribute,
                                          faction: faction, portrait: portrait))
                if consume(0x2C) { continue }
                guard consume(0x5D) else { return nil }
                return out
            }
        }

        mutating func readDiscSets() -> [DiscSet]? {
            guard consume(0x5B) else { return nil }
            var out: [DiscSet] = []
            out.reserveCapacity(36)
            if consume(0x5D) { return out }
            while true {
                guard consume(0x7B) else { return nil }
                var id: Int?
                var name: String?
                var twoPiece: DiscSet.TwoPiece?
                var fourPiece: String?
                var routineCleanup: DiscSet.CleanupDomain?
                var iconURL: URL?
                if !consume(0x7D) {
                    while true {
                        guard let key = readKeyRange(), consume(0x3A) else { return nil }
                        switch key.count {
                        case 2 where eq(key, "id"):
                            guard let v = readInt() else { return nil }; id = v
                        case 4 where eq(key, "name"):
                            guard let v = readString() else { return nil }; name = v
                        case 7 where eq(key, "iconURL"):
                            if !consumeNull() { guard let v = readURL() else { return nil }; iconURL = v }
                        case 8 where eq(key, "twoPiece"):
                            guard let v = readTwoPiece() else { return nil }; twoPiece = v
                        case 9 where eq(key, "fourPiece"):
                            guard let v = readString() else { return nil }; fourPiece = v
                        case 14 where eq(key, "routineCleanup"):
                            guard let v = readString() else { return nil }
                            routineCleanup = DiscSet.CleanupDomain(rawValue: v)
                        default:
                            return nil
                        }
                        if consume(0x2C) { continue }
                        guard consume(0x7D) else { return nil }
                        break
                    }
                }
                guard let id, let name, let twoPiece, let fourPiece, let routineCleanup else { return nil }
                out.append(DiscSet(id: id, name: name, twoPiece: twoPiece, fourPiece: fourPiece,
                                   routineCleanup: routineCleanup, iconURL: iconURL))
                if consume(0x2C) { continue }
                guard consume(0x5D) else { return nil }
                return out
            }
        }

        mutating func readTwoPiece() -> DiscSet.TwoPiece? {
            guard consume(0x7B) else { return nil }
            var text: String?
            var stat: StatAmount?
            if !consume(0x7D) {
                while true {
                    guard let key = readKeyRange(), consume(0x3A) else { return nil }
                    if eq(key, "text") {
                        guard let v = readString() else { return nil }; text = v
                    } else if eq(key, "stat") {
                        if !consumeNull() {
                            guard consume(0x7B) else { return nil }
                            var statName: String?
                            var value: Double?
                            if !consume(0x7D) {
                                while true {
                                    guard let sk = readKeyRange(), consume(0x3A) else { return nil }
                                    if eq(sk, "stat") {
                                        guard let sv = readString() else { return nil }; statName = sv
                                    } else if eq(sk, "value") {
                                        guard let vv = readDouble() else { return nil }; value = vv
                                    } else {
                                        return nil
                                    }
                                    if consume(0x2C) { continue }
                                    guard consume(0x7D) else { return nil }
                                    break
                                }
                            }
                            guard let statName, let value else { return nil }
                            stat = StatKind(rawValue: statName).map { StatAmount($0, value) }
                        }
                    } else {
                        return nil
                    }
                    if consume(0x2C) { continue }
                    guard consume(0x7D) else { return nil }
                    break
                }
            }
            guard let text else { return nil }
            return DiscSet.TwoPiece(text: text, stat: stat)
        }

        mutating func readComing() -> [ComingAgent]? {
            guard consume(0x5B) else { return nil }
            var out: [ComingAgent] = []
            out.reserveCapacity(8)
            if consume(0x5D) { return out }
            while true {
                guard consume(0x7B) else { return nil }
                var name: String?
                var agentID: AgentID?
                var rarity: Rarity?
                var specialty: Specialty?
                var attribute: Attribute?
                var faction: String?
                var expectedRelease: GameDay?
                if !consume(0x7D) {
                    while true {
                        guard let key = readKeyRange(), consume(0x3A) else { return nil }
                        switch key.count {
                        case 4 where eq(key, "name"):
                            guard let v = readString() else { return nil }; name = v
                        case 6 where eq(key, "rarity"):
                            if !consumeNull() { guard let r = readRarity() else { return nil }; rarity = r }
                        case 7:
                            if eq(key, "agentID") {
                                if !consumeNull() { guard let v = readInt() else { return nil }; agentID = AgentID(v) }
                            } else if eq(key, "faction") {
                                if !consumeNull() { guard let v = readString() else { return nil }; faction = v }
                            } else {
                                return nil
                            }
                        case 9:
                            if eq(key, "specialty") {
                                if !consumeNull() { guard let v = readSpecialty() else { return nil }; specialty = v }
                            } else if eq(key, "attribute") {
                                if !consumeNull() { guard let v = readAttribute() else { return nil }; attribute = v }
                            } else {
                                return nil
                            }
                        case 15 where eq(key, "expectedRelease"):
                            if !consumeNull() {
                                guard let v = readString(), let d = GameDay(v) else { return nil }
                                expectedRelease = d
                            }
                        default:
                            return nil
                        }
                        if consume(0x2C) { continue }
                        guard consume(0x7D) else { return nil }
                        break
                    }
                }
                guard let name else { return nil }
                out.append(ComingAgent(name: name, agentID: agentID, rarity: rarity, specialty: specialty,
                                       attribute: attribute, faction: faction, expectedRelease: expectedRelease))
                if consume(0x2C) { continue }
                guard consume(0x5D) else { return nil }
                return out
            }
        }

        mutating func readCodes() -> [RedemptionCodeEntry]? {
            guard consume(0x5B) else { return nil }
            var out: [RedemptionCodeEntry] = []
            out.reserveCapacity(12)
            if consume(0x5D) { return out }
            while true {
                guard consume(0x7B) else { return nil }
                var code: String?
                var rewards: [String] = []
                var firstSeen: Date?
                var expires: Date?
                var regions: Set<ServerRegion>?
                var source: URL?
                if !consume(0x7D) {
                    while true {
                        guard let key = readKeyRange(), consume(0x3A) else { return nil }
                        switch key.count {
                        case 4 where eq(key, "code"):
                            let saved = index
                            if let r = readKeyRange(), r.count >= 4 && r.count <= 32 {
                                var allValid = true
                                var hasLower = false
                                var k = r.lowerBound
                                while k < r.upperBound {
                                    let b = base[k]
                                    if (b >= 0x41 && b <= 0x5A) || (b >= 0x30 && b <= 0x39) {
                                        k &+= 1
                                    } else if b >= 0x61 && b <= 0x7A {
                                        hasLower = true
                                        k &+= 1
                                    } else {
                                        allValid = false
                                        break
                                    }
                                }
                                if allValid {
                                    if !hasLower {
                                        code = asciiString(r.lowerBound, r.upperBound)
                                    } else {
                                        let len = r.count
                                        let start = r.lowerBound
                                        code = String(unsafeUninitializedCapacity: len) { dst in
                                            var i = 0
                                            while i < len {
                                                let b = base[start &+ i]
                                                dst[i] = (b >= 0x61 && b <= 0x7A) ? (b &- 32) : b
                                                i &+= 1
                                            }
                                            return len
                                        }
                                    }
                                } else {
                                    index = saved
                                    guard let raw = readString(), let parsed = CodeRedemption.Code(rawValue: raw) else { return nil }
                                    code = parsed.rawValue
                                }
                            } else {
                                index = saved
                                guard let raw = readString(), let parsed = CodeRedemption.Code(rawValue: raw) else { return nil }
                                code = parsed.rawValue
                            }
                        case 6 where eq(key, "source"):
                            guard let u = readURL() else { return nil }; source = u
                        case 7:
                            if eq(key, "rewards") {
                                if !consumeNull() { guard let arr = readStringArray() else { return nil }; rewards = arr }
                            } else if eq(key, "expires") {
                                if !consumeNull() { guard let d = readISO8601Date() else { return nil }; expires = d }
                            } else if eq(key, "regions") {
                                guard consume(0x5B) else { return nil }
                                var set: Set<ServerRegion> = []
                                if !consume(0x5D) {
                                    while true {
                                        guard let r = readKeyRange() else { return nil }
                                        if r.count == 10 {
                                            if eq(r, "prod_gf_us") { set.insert(.america) }
                                            else if eq(r, "prod_gf_eu") { set.insert(.europe) }
                                            else if eq(r, "prod_gf_jp") { set.insert(.asia) }
                                            else if eq(r, "prod_gf_sg") { set.insert(.twHKMO) }
                                        }
                                        if consume(0x2C) { continue }
                                        guard consume(0x5D) else { return nil }
                                        break
                                    }
                                }
                                regions = set
                            } else {
                                return nil
                            }
                        case 9 where eq(key, "firstSeen"):
                            guard let d = readISO8601Date() else { return nil }; firstSeen = d
                        default:
                            return nil
                        }
                        if consume(0x2C) { continue }
                        guard consume(0x7D) else { return nil }
                        break
                    }
                }
                guard let code, let firstSeen, let regions, let source else { return nil }
                out.append(RedemptionCodeEntry(code: code, rewards: rewards, firstSeen: firstSeen,
                                               expires: expires, regions: regions, source: source))
                if consume(0x2C) { continue }
                guard consume(0x5D) else { return nil }
                return out
            }
        }

        mutating func readEndgame() -> CatalogEndgame? {
            guard consume(0x7B) else { return nil }
            var bosses: [CatalogEndgame.Boss] = []
            var lineups: [CatalogEndgame.AssaultLineup] = []
            var windows: [CatalogEndgame.Window] = []
            if !consume(0x7D) {
                while true {
                    guard let key = readKeyRange(), consume(0x3A) else { return nil }
                    if eq(key, "bosses") {
                        if !consumeNull() { guard let arr = readBosses() else { return nil }; bosses = arr }
                    } else if eq(key, "assaultLineups") {
                        if !consumeNull() { guard let arr = readAssaultLineups() else { return nil }; lineups = arr }
                    } else if eq(key, "shiyuWindows") {
                        if !consumeNull() { guard let arr = readWindows() else { return nil }; windows = arr }
                    } else {
                        return nil
                    }
                    if consume(0x2C) { continue }
                    guard consume(0x7D) else { return nil }
                    break
                }
            }
            return CatalogEndgame(bosses: bosses, assaultLineups: lineups, shiyuWindows: windows)
        }

        mutating func readBosses() -> [CatalogEndgame.Boss]? {
            guard consume(0x5B) else { return nil }
            var out: [CatalogEndgame.Boss] = []
            out.reserveCapacity(32)
            if consume(0x5D) { return out }
            while true {
                guard consume(0x7B) else { return nil }
                var name: String?
                var shortName: String?
                var weaknesses: [Attribute] = []
                var aliases: [String]?
                var portraitURL: URL?
                if !consume(0x7D) {
                    while true {
                        guard let key = readKeyRange(), consume(0x3A) else { return nil }
                        switch key.count {
                        case 4 where eq(key, "name"):
                            guard let v = readString() else { return nil }; name = v
                        case 7 where eq(key, "aliases"):
                            if !consumeNull() { guard let arr = readStringArray() else { return nil }; aliases = arr }
                        case 9 where eq(key, "shortName"):
                            if !consumeNull() { guard let v = readString() else { return nil }; shortName = v }
                        case 10 where eq(key, "weaknesses"):
                            if !consumeNull() { guard let attrs = readAttributeArray() else { return nil }; weaknesses = attrs }
                        case 11 where eq(key, "portraitURL"):
                            if !consumeNull() { guard let u = readURL() else { return nil }; portraitURL = u }
                        default:
                            return nil
                        }
                        if consume(0x2C) { continue }
                        guard consume(0x7D) else { return nil }
                        break
                    }
                }
                guard let name else { return nil }
                out.append(CatalogEndgame.Boss(name: name, shortName: shortName, weaknesses: weaknesses,
                                               aliases: aliases, portraitURL: portraitURL))
                if consume(0x2C) { continue }
                guard consume(0x5D) else { return nil }
                return out
            }
        }

        mutating func readAssaultLineups() -> [CatalogEndgame.AssaultLineup]? {
            guard consume(0x5B) else { return nil }
            var out: [CatalogEndgame.AssaultLineup] = []
            if consume(0x5D) { return out }
            while true {
                guard consume(0x7B) else { return nil }
                var opens: Date?
                var closes: Date?
                var bosses: [String]?
                if !consume(0x7D) {
                    while true {
                        guard let key = readKeyRange(), consume(0x3A) else { return nil }
                        if eq(key, "opens") {
                            guard let d = readISO8601Date() else { return nil }; opens = d
                        } else if eq(key, "closes") {
                            guard let d = readISO8601Date() else { return nil }; closes = d
                        } else if eq(key, "bosses") {
                            guard let arr = readStringArray() else { return nil }; bosses = arr
                        } else {
                            return nil
                        }
                        if consume(0x2C) { continue }
                        guard consume(0x7D) else { return nil }
                        break
                    }
                }
                guard let opens, let closes, let bosses else { return nil }
                out.append(CatalogEndgame.AssaultLineup(opens: opens, closes: closes, bosses: bosses))
                if consume(0x2C) { continue }
                guard consume(0x5D) else { return nil }
                return out
            }
        }

        mutating func readWindows() -> [CatalogEndgame.Window]? {
            guard consume(0x5B) else { return nil }
            var out: [CatalogEndgame.Window] = []
            if consume(0x5D) { return out }
            while true {
                guard consume(0x7B) else { return nil }
                var opens: Date?
                var closes: Date?
                if !consume(0x7D) {
                    while true {
                        guard let key = readKeyRange(), consume(0x3A) else { return nil }
                        if eq(key, "opens") {
                            guard let d = readISO8601Date() else { return nil }; opens = d
                        } else if eq(key, "closes") {
                            guard let d = readISO8601Date() else { return nil }; closes = d
                        } else {
                            return nil
                        }
                        if consume(0x2C) { continue }
                        guard consume(0x7D) else { return nil }
                        break
                    }
                }
                guard let opens, let closes else { return nil }
                out.append(CatalogEndgame.Window(opens: opens, closes: closes))
                if consume(0x2C) { continue }
                guard consume(0x5D) else { return nil }
                return out
            }
        }

        mutating func readStandardPool() -> StandardPool? {
            guard consume(0x7B) else { return nil }
            var agents: [AgentID] = []
            var wEngines: [Int] = []
            if !consume(0x7D) {
                while true {
                    guard let key = readKeyRange(), consume(0x3A) else { return nil }
                    if eq(key, "agents") {
                        if !consumeNull() {
                            guard let raw = readIntArray() else { return nil }
                            agents = raw.map(AgentID.init(_:))
                        }
                    } else if eq(key, "wEngines") {
                        if !consumeNull() {
                            guard let raw = readIntArray() else { return nil }
                            wEngines = raw
                        }
                    } else {
                        return nil
                    }
                    if consume(0x2C) { continue }
                    guard consume(0x7D) else { return nil }
                    break
                }
            }
            return StandardPool(agents: agents, wEngines: wEngines)
        }

        mutating func parseCatalog() -> PublicCatalog? {
            guard consume(0x7B) else { return nil }
            var schemaVersion: Int?
            var generatedAt: Date?
            var agents: [CatalogAgent]?
            var wEngines: [CatalogWEngine]?
            var bangboos: [CatalogBangboo]?
            var discSets: [DiscSet]?
            var coming: [ComingAgent]?
            var codes: [RedemptionCodeEntry]?
            var endgame: CatalogEndgame = .none
            var standardPool: StandardPool = .none
            var patchVersion: String?
            if !consume(0x7D) {
                while true {
                    guard let key = readKeyRange(), consume(0x3A) else { return nil }
                    switch key.count {
                    case 5 where eq(key, "codes"):
                        guard let arr = readCodes() else { return nil }; codes = arr
                    case 6:
                        if eq(key, "agents") {
                            guard let arr = readAgents() else { return nil }; agents = arr
                        } else if eq(key, "coming") {
                            guard let arr = readComing() else { return nil }; coming = arr
                        } else {
                            return nil
                        }
                    case 7 where eq(key, "endgame"):
                        if !consumeNull() { guard let e = readEndgame() else { return nil }; endgame = e }
                    case 8:
                        if eq(key, "wEngines") {
                            guard let arr = readWEngines() else { return nil }; wEngines = arr
                        } else if eq(key, "bangboos") {
                            guard let arr = readBangboos() else { return nil }; bangboos = arr
                        } else if eq(key, "discSets") {
                            guard let arr = readDiscSets() else { return nil }; discSets = arr
                        } else {
                            return nil
                        }
                    case 11 where eq(key, "generatedAt"):
                        guard let d = readISO8601Date() else { return nil }; generatedAt = d
                    case 12:
                        if eq(key, "standardPool") {
                            if !consumeNull() { guard let p = readStandardPool() else { return nil }; standardPool = p }
                        } else if eq(key, "patchVersion") {
                            if !consumeNull() { guard let v = readString() else { return nil }; patchVersion = v }
                        } else {
                            return nil
                        }
                    case 13 where eq(key, "schemaVersion"):
                        guard let v = readInt(), v == PublicCatalog.schemaVersion else { return nil }
                        schemaVersion = v
                    default:
                        return nil
                    }
                    if consume(0x2C) { continue }
                    guard consume(0x7D) else { return nil }
                    break
                }
            }
            guard schemaVersion == PublicCatalog.schemaVersion,
                  let generatedAt, let agents, let wEngines, let bangboos,
                  let discSets, let coming, let codes else { return nil }
            return try? PublicCatalog(generatedAt: generatedAt, agents: agents, wEngines: wEngines,
                                      bangboos: bangboos, discSets: discSets, coming: coming, codes: codes,
                                      endgame: endgame, standardPool: standardPool, patchVersion: patchVersion)
        }
    }
}
