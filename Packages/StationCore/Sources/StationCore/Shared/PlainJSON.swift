import Foundation

/// Plain UTF-8 JSON shared by the showcase and import scanners. Escapes fall back to JSONDecoder.
enum PlainJSON {
    @inline(__always)
    static func skipWS(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) {
        while i < count {
            let b = ptr[i]
            if b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09 { i &+= 1 } else { return }
        }
    }

    @inline(__always)
    static func equalsLiteral(_ ptr: UnsafePointer<UInt8>, _ start: Int, _ len: Int,
                              _ literal: StaticString) -> Bool {
        len == literal.utf8CodeUnitCount && memcmp(ptr + start, literal.utf8Start, len) == 0
    }

    @inline(__always)
    static func isCanonicalSnakeKey(_ ptr: UnsafePointer<UInt8>, _ start: Int, _ len: Int) -> Bool {
        var k = 0
        while k < len {
            let b = ptr[start &+ k]
            if b >= 0x80 || (b >= 0x41 && b <= 0x5A) { return false }
            if b == 0x5F, k &+ 1 < len, ptr[start &+ k &+ 1] == 0x5F { return false }
            k &+= 1
        }
        return true
    }

    @inline(__always)
    static func parseSignedInt(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Int? {
        guard i < count else { return nil }
        var negative = false
        if ptr[i] == 0x2D {
            negative = true
            i &+= 1
        }
        let start = i
        var value: UInt64 = 0
        while i < count {
            let d = ptr[i] &- 0x30
            if d > 9 { break }
            let (mul, o1) = value.multipliedReportingOverflow(by: 10)
            let (add, o2) = mul.addingReportingOverflow(UInt64(d))
            guard !o1, !o2 else { return nil }
            value = add
            i &+= 1
        }
        guard i > start else { return nil }
        if i &- start > 1, ptr[start] == 0x30 { return nil }
        if i < count, (ptr[i] == 0x2E || ptr[i] == 0x65 || ptr[i] == 0x45) { return nil }
        if negative {
            if value == UInt64(Int.max) + 1 { return Int.min }
            guard value <= UInt64(Int.max) else { return nil }
            return -Int(value)
        }
        guard value <= UInt64(Int.max) else { return nil }
        return Int(value)
    }

    @inline(__always)
    static func parseBool(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Bool? {
        guard i < count else { return nil }
        if ptr[i] == 0x74 {
            guard i &+ 4 <= count, ptr[i &+ 1] == 0x72, ptr[i &+ 2] == 0x75, ptr[i &+ 3] == 0x65 else { return nil }
            i &+= 4
            return true
        }
        if ptr[i] == 0x66 {
            guard i &+ 5 <= count, ptr[i &+ 1] == 0x61, ptr[i &+ 2] == 0x6C,
                  ptr[i &+ 3] == 0x73, ptr[i &+ 4] == 0x65 else { return nil }
            i &+= 5
            return false
        }
        return nil
    }

    @inline(__always)
    static func consumeNull(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Bool {
        guard i &+ 4 <= count,
              ptr[i] == 0x6E, ptr[i &+ 1] == 0x75, ptr[i &+ 2] == 0x6C, ptr[i &+ 3] == 0x6C else { return false }
        i &+= 4
        return true
    }

    @inline(__always)
    static func skipPlainString(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int,
                                asciiOnly: Bool = false) -> Bool {
        guard i < count, ptr[i] == 0x22 else { return false }
        i &+= 1
        while i < count {
            let b = ptr[i]
            if b == 0x22 { i &+= 1; return true }
            if b == 0x5C || b < 0x20 || (asciiOnly && b >= 0x80) { return false }
            i &+= 1
        }
        return false
    }

    private static let maxSkipDepth = 64

    /// Strictly validates and skips RFC 8259 JSON values in ignored fields.
    /// Returns `false` on any escape sequence, raw control byte, mismatched delimiter,
    /// malformed literal/number, or deep nesting so `JSONDecoder` owns every edge case.
    static func skipJSONValue(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int,
                              depth: Int = 0) -> Bool {
        guard depth < maxSkipDepth else { return false }
        skipWS(ptr, count, &i)
        guard i < count else { return false }
        let b = ptr[i]
        switch b {
        case 0x22: // '"'
            return skipPlainString(ptr, count, &i)
        case 0x7B: // '{'
            i &+= 1
            skipWS(ptr, count, &i)
            guard i < count else { return false }
            if ptr[i] == 0x7D { i &+= 1; return true }
            while true {
                skipWS(ptr, count, &i)
                guard skipPlainString(ptr, count, &i) else { return false }
                skipWS(ptr, count, &i)
                guard i < count, ptr[i] == 0x3A else { return false }
                i &+= 1
                guard skipJSONValue(ptr, count, &i, depth: depth &+ 1) else { return false }
                skipWS(ptr, count, &i)
                guard i < count else { return false }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { i &+= 1; return true }
                return false
            }
        case 0x5B: // '['
            i &+= 1
            skipWS(ptr, count, &i)
            guard i < count else { return false }
            if ptr[i] == 0x5D { i &+= 1; return true }
            while true {
                guard skipJSONValue(ptr, count, &i, depth: depth &+ 1) else { return false }
                skipWS(ptr, count, &i)
                guard i < count else { return false }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x5D { i &+= 1; return true }
                return false
            }
        case 0x74: // 'true'
            guard i &+ 4 <= count,
                  ptr[i &+ 1] == 0x72, ptr[i &+ 2] == 0x75, ptr[i &+ 3] == 0x65 else { return false }
            i &+= 4
            return true
        case 0x66: // 'false'
            guard i &+ 5 <= count,
                  ptr[i &+ 1] == 0x61, ptr[i &+ 2] == 0x6C, ptr[i &+ 3] == 0x73, ptr[i &+ 4] == 0x65 else { return false }
            i &+= 5
            return true
        case 0x6E: // 'null'
            return consumeNull(ptr, count, &i)
        case 0x2D, 0x30...0x39: // JSON number
            return skipJSONNumber(ptr, count, &i)
        default:
            return false
        }
    }

    private static func skipJSONNumber(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Bool {
        if ptr[i] == 0x2D {
            i &+= 1
            guard i < count else { return false }
        }
        if ptr[i] == 0x30 {
            i &+= 1
            if i < count, ptr[i] &- 0x30 <= 9 { return false } // leading zero forbidden
        } else {
            let first = ptr[i] &- 0x31
            guard first <= 8 else { return false } // must start with '1'...'9'
            i &+= 1
            while i < count, ptr[i] &- 0x30 <= 9 { i &+= 1 }
        }
        if i < count, ptr[i] == 0x2E { // '.'
            i &+= 1
            let fracStart = i
            while i < count, ptr[i] &- 0x30 <= 9 { i &+= 1 }
            guard i > fracStart else { return false }
        }
        if i < count, (ptr[i] == 0x65 || ptr[i] == 0x45) { // 'e' / 'E'
            i &+= 1
            if i < count, (ptr[i] == 0x2B || ptr[i] == 0x2D) { i &+= 1 }
            let expStart = i
            while i < count, ptr[i] &- 0x30 <= 9 { i &+= 1 }
            guard i > expStart else { return false }
        }
        return true
    }
}
