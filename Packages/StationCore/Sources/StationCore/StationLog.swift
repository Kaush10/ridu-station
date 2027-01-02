import Foundation
import OSLog

public enum StationRedactor {
    public static let placeholder = "[REDACTED]"

    private static let accountFields = HoYoLABCookieJar.allowlist + [
        "uid", "role_id", "game_uid", "gameUid", "roleId", "accountId", "linkedAccount", "selectedUID",
        "nickname", "email", "authkey", "token", "access_token", "refresh_token", "id_token", "stoken",
        "accessToken", "refreshToken", "idToken",
    ]
    private static let accountPattern = accountFields.joined(separator: "|")
    private static let sensitiveQueryNames = Set(accountFields.map { $0.lowercased() }).union([
        "cookie", "set-cookie", "ds", "authorization", "proxy-authorization",
    ])

    private struct RuleMask: OptionSet {
        let rawValue: UInt16
        static let quote      = RuleMask(rawValue: 1 << 0)
        static let colon      = RuleMask(rawValue: 1 << 1)
        static let equals     = RuleMask(rawValue: 1 << 2)
        static let percent    = RuleMask(rawValue: 1 << 3)
        static let at         = RuleMask(rawValue: 1 << 4)
        static let slash      = RuleMask(rawValue: 1 << 5)
        static let comma      = RuleMask(rawValue: 1 << 6)
        static let whitespace = RuleMask(rawValue: 1 << 7)
        static let letterB    = RuleMask(rawValue: 1 << 8)
        static let digit      = RuleMask(rawValue: 1 << 9)
        static let digit8     = RuleMask(rawValue: 1 << 10)
        static let digit9     = RuleMask(rawValue: 1 << 11)
        static let len14      = RuleMask(rawValue: 1 << 12)
        static let len49      = RuleMask(rawValue: 1 << 13)
        static let nonASCII   = RuleMask(rawValue: 1 << 14)
    }

    private struct Rule {
        enum LiteralCheck {
            case none
            case cookieOrAuth
            case ds
            case uidPath
            case bearerOrBasic
        }

        let regex: NSRegularExpression
        let replacement: String
        /// All bits in `requiredAll` must be present, and if `requiredAny` is non-empty at least one of its bits must be present.
        let requiredAll: RuleMask
        let requiredAny: RuleMask
        let literalCheck: LiteralCheck
    }

    private static let rules: [Rule] = [
        // 1. JSON / quoted key-value pairs for all sensitive headers, cookies, and query tokens.
        Rule(
            regex: regex(#"(?i)"(?:\#(accountPattern)|set-cookie|cookie|ds|authorization|proxy-authorization)"\s*:\s*(?:"(?:\\.|[^"\\])*"|[^,\}\]\r\n]+)"#),
            replacement: #""[REDACTED]":"[REDACTED]""#,
            requiredAll: [.quote, .colon], requiredAny: [], literalCheck: .none
        ),
        // 2. Full HTTP header lines (Cookie, Set-Cookie, Authorization, Proxy-Authorization).
        Rule(
            regex: regex(#"(?i)(?<![A-Za-z0-9_-])(?:set-cookie|cookie|authorization|proxy-authorization)[ \t]*:[^\r\n]+"#),
            replacement: placeholder,
            requiredAll: [.colon], requiredAny: [], literalCheck: .cookieOrAuth
        ),
        // 3. Query / assignment form of Cookie, Set-Cookie, or Authorization.
        Rule(
            regex: regex(#"(?i)(?<![A-Za-z0-9_-])(?:set-cookie|cookie|authorization|proxy-authorization)\s*(?:=|%3d)\s*(?:"(?:\\.|[^"\\])*"|[^&\r\n"'<>)\]}]+)"#),
            replacement: placeholder,
            requiredAll: [], requiredAny: [.equals, .percent], literalCheck: .cookieOrAuth
        ),
        // 4. HoYoLAB DS header or key-value pair (including comma-delimited t,r,hash values).
        Rule(
            regex: regex(#"(?i)(?<![A-Za-z0-9_-])ds\s*(?::|=|%3d|%3a)\s*(?:"(?:\\.|[^"\\])*"|\d+,[A-Za-z0-9]+,[0-9a-fA-F]{16,}|[^\s;&,\r\n"'<>)\]}]+)"#),
            replacement: placeholder,
            requiredAll: [], requiredAny: [.colon, .equals, .percent], literalCheck: .ds
        ),
        // 5. Cookie tokens and authkey parameters in query strings, cookie headers, or text.
        Rule(
            regex: regex(#"(?i)(?<![A-Za-z0-9_-])(?:\#(accountPattern))\s*(?:=|:|%3d|%3a)\s*(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[^;&\r\n\s"'<>)\]},]+)"#),
            replacement: placeholder,
            requiredAll: [], requiredAny: [.colon, .equals, .percent], literalCheck: .none
        ),
        Rule(
            regex: regex(#"(?i)(https?://)[^/\s?#@]+@"#),
            replacement: "$1",
            requiredAll: [.at, .colon, .slash], requiredAny: [], literalCheck: .none
        ),
        // Enka carries the account in the path, outside the query string.
        Rule(
            regex: regex(#"(?i)(/uid/)[0-9]+"#),
            replacement: "$1" + placeholder,
            requiredAll: [.slash, .digit], requiredAny: [], literalCheck: .uidPath
        ),
        // 6. Detached Bearer/Basic tokens and detached HoYoLAB DS signature tokens.
        Rule(
            regex: regex(#"(?i)\b(?:Bearer|Basic)\s+[A-Za-z0-9._~+/=-]{8,}"#),
            replacement: placeholder,
            requiredAll: [.letterB, .whitespace, .len14], requiredAny: [], literalCheck: .bearerOrBasic
        ),
        Rule(
            regex: regex(#"\b\d{9,11},[A-Za-z0-9]{6},[0-9a-fA-F]{32}\b"#),
            replacement: placeholder,
            requiredAll: [.comma, .len49], requiredAny: [.digit9, .nonASCII], literalCheck: .none
        ),
        // GameUID descriptions can appear without a field name.
        Rule(
            regex: regex(#"(?<!\.)\b[0-9]{8,11}\b(?!\.[0-9])"#),
            replacement: placeholder,
            requiredAll: [.digit8], requiredAny: [], literalCheck: .none
        ),
    ]

    @inline(__always)
    private static func containsASCIICaseInsensitive(_ text: String, _ lowercaseNeedle: StaticString) -> Bool {
        let nLen = lowercaseNeedle.utf8CodeUnitCount
        let nPtr = lowercaseNeedle.utf8Start
        if let found = text.utf8.withContiguousStorageIfAvailable({ buf -> Bool in
            let len = buf.count
            guard nLen <= len, let base = buf.baseAddress else { return false }
            let n0 = nPtr[0]
            let lastStart = len &- nLen
            var i = 0
            while i <= lastStart {
                let b0 = base[i]
                let l0 = (b0 >= 0x41 && b0 <= 0x5A) ? (b0 &+ 32) : b0
                if l0 == n0 {
                    var k = 1
                    while k < nLen {
                        let bk = base[i &+ k]
                        let lk = (bk >= 0x41 && bk <= 0x5A) ? (bk &+ 32) : bk
                        if lk != nPtr[k] { break }
                        k &+= 1
                    }
                    if k == nLen { return true }
                }
                i &+= 1
            }
            return false
        }) {
            return found
        }
        return text.range(of: String(describing: lowercaseNeedle), options: .caseInsensitive) != nil
    }

    private static func matchesLiteral(_ check: Rule.LiteralCheck, in text: String, triggers: RuleMask) -> Bool {
        switch check {
        case .none: true
        case .cookieOrAuth:
            containsASCIICaseInsensitive(text, "cookie") || containsASCIICaseInsensitive(text, "authorization")
        case .ds:
            containsASCIICaseInsensitive(text, "ds")
        case .uidPath:
            containsASCIICaseInsensitive(text, "/uid/")
                || (triggers.contains(.at) && containsASCIICaseInsensitive(text, "uid/"))
        case .bearerOrBasic:
            containsASCIICaseInsensitive(text, "bearer") || containsASCIICaseInsensitive(text, "basic")
        }
    }

    private static func scanTriggers(_ text: String) -> RuleMask {
        var mask: RuleMask = []
        let utf8 = text.utf8
        let len = utf8.count
        if len >= 14 { mask.insert(.len14) }
        if len >= 49 { mask.insert(.len49) }
        var digitRun = 0
        var maxDigitRun = 0
        for byte in utf8 {
            if byte >= 0x30 && byte <= 0x39 {
                digitRun &+= 1
                if digitRun > maxDigitRun { maxDigitRun = digitRun }
                continue
            }
            digitRun = 0
            switch byte {
            case 0x22: mask.insert(.quote)
            case 0x3A: mask.insert(.colon)
            case 0x3D: mask.insert(.equals)
            case 0x25: mask.insert(.percent)
            case 0x40: mask.insert(.at)
            case 0x2F: mask.insert(.slash)
            case 0x2C: mask.insert(.comma)
            case 0x42, 0x62: mask.insert(.letterB)
            case 0x20, 0x09, 0x0A, 0x0D, 0x0B, 0x0C: mask.insert(.whitespace)
            default:
                if byte >= 0x80 {
                    // ICU recognizes Unicode whitespace, digits and case folds.
                    mask.formUnion([.whitespace, .nonASCII])
                }
            }
        }
        if maxDigitRun >= 1 { mask.insert(.digit) }
        if maxDigitRun >= 8 { mask.insert(.digit8) }
        if maxDigitRun >= 9 { mask.insert(.digit9) }
        return mask
    }

    private static let lowerAccountFields: [[UInt8]] = accountFields.map { Array($0.lowercased().utf8) }
    private static let lowerAllJSONFields: [[UInt8]] = (
        accountFields + ["set-cookie", "cookie", "ds", "authorization", "proxy-authorization"]
    ).map { Array($0.lowercased().utf8) }
    private static let placeholderBytes: [UInt8] = Array(placeholder.utf8)
    private static let jsonRedactedBytes: [UInt8] = Array(#""[REDACTED]":"[REDACTED]""#.utf8)

    @inline(__always)
    private static func asciiLower(_ b: UInt8) -> UInt8 {
        (b >= 0x41 && b <= 0x5A) ? (b &+ 32) : b
    }

    @inline(__always)
    private static func isIdentChar(_ b: UInt8) -> Bool {
        (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A)
            || (b >= 0x30 && b <= 0x39) || b == 0x5F || b == 0x2D
    }

    @inline(__always)
    private static func isWordChar(_ b: UInt8) -> Bool {
        (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A)
            || (b >= 0x30 && b <= 0x39) || b == 0x5F
    }

    @inline(__always)
    private static func isASCIISpace(_ b: UInt8) -> Bool {
        b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0B || b == 0x0C
    }

    @inline(__always)
    private static func matchesField(_ bytes: [UInt8], _ start: Int, _ end: Int, in table: [[UInt8]]) -> Bool {
        let len = end &- start
        for candidate in table where candidate.count == len {
            var k = 0
            while k < len {
                if asciiLower(bytes[start &+ k]) != candidate[k] { break }
                k &+= 1
            }
            if k == len { return true }
        }
        return false
    }

    @inline(__always)
    private static func eqLower(_ bytes: [UInt8], _ start: Int, _ end: Int, _ lit: StaticString) -> Bool {
        let len = end &- start
        guard len == lit.utf8CodeUnitCount else { return false }
        return lit.withUTF8Buffer { exp in
            var k = 0
            while k < len {
                if asciiLower(bytes[start &+ k]) != exp[k] { return false }
                k &+= 1
            }
            return true
        }
    }

    private static func applyJSONRuleASCII(_ bytes: inout [UInt8]) -> Bool {
        let n = bytes.count
        var out: [UInt8] = []
        var copyStart = 0
        var i = 0
        var changed = false
        while i < n {
            guard bytes[i] == 0x22 else { i &+= 1; continue }
            var keyEnd = i &+ 1
            while keyEnd < n && isIdentChar(bytes[keyEnd]) { keyEnd &+= 1 }
            guard keyEnd > i &+ 1, keyEnd < n, bytes[keyEnd] == 0x22,
                  matchesField(bytes, i &+ 1, keyEnd, in: lowerAllJSONFields) else {
                i &+= 1
                continue
            }
            var p = keyEnd &+ 1
            while p < n && isASCIISpace(bytes[p]) { p &+= 1 }
            guard p < n && bytes[p] == 0x3A else { i &+= 1; continue }
            p &+= 1
            while p < n && isASCIISpace(bytes[p]) { p &+= 1 }
            guard p < n else { i &+= 1; continue }
            var valEnd = -1
            if bytes[p] == 0x22 {
                var q = p &+ 1
                while q < n {
                    if bytes[q] == 0x5C {
                        if q &+ 1 < n && bytes[q &+ 1] != 0x0A {
                            q &+= 2
                            continue
                        }
                        break
                    }
                    if bytes[q] == 0x22 {
                        valEnd = q &+ 1
                        break
                    }
                    q &+= 1
                }
            }
            if valEnd < 0 {
                var q = p
                while q < n {
                    let b = bytes[q]
                    if b == 0x2C || b == 0x7D || b == 0x5D || b == 0x0D || b == 0x0A { break }
                    q &+= 1
                }
                guard q > p else { i &+= 1; continue }
                valEnd = q
            }
            if !changed { out.reserveCapacity(n); changed = true }
            if copyStart < i { out.append(contentsOf: bytes[copyStart..<i]) }
            out.append(contentsOf: jsonRedactedBytes)
            copyStart = valEnd
            i = valEnd
        }
        guard changed else { return false }
        if copyStart < n { out.append(contentsOf: bytes[copyStart..<n]) }
        bytes = out
        return true
    }

    private static func applyHeaderRuleASCII(_ bytes: inout [UInt8]) -> Bool {
        let n = bytes.count
        var out: [UInt8] = []
        var copyStart = 0
        var i = 0
        var changed = false
        while i < n {
            let b = asciiLower(bytes[i])
            guard (b == 0x73 || b == 0x63 || b == 0x61 || b == 0x70),
                  (i == 0 || !isIdentChar(bytes[i &- 1])) else { i &+= 1; continue }
            var end = i
            while end < n && isIdentChar(bytes[end]) { end &+= 1 }
            let matched = eqLower(bytes, i, end, "set-cookie")
                || eqLower(bytes, i, end, "cookie")
                || eqLower(bytes, i, end, "authorization")
                || eqLower(bytes, i, end, "proxy-authorization")
            guard matched else { i = end; continue }
            var p = end
            while p < n && (bytes[p] == 0x20 || bytes[p] == 0x09) { p &+= 1 }
            guard p < n && bytes[p] == 0x3A else { i = end; continue }
            p &+= 1
            var lineEnd = p
            while lineEnd < n && bytes[lineEnd] != 0x0D && bytes[lineEnd] != 0x0A { lineEnd &+= 1 }
            guard lineEnd > p else { i = end; continue }
            if !changed { out.reserveCapacity(n); changed = true }
            if copyStart < i { out.append(contentsOf: bytes[copyStart..<i]) }
            out.append(contentsOf: placeholderBytes)
            copyStart = lineEnd
            i = lineEnd
        }
        guard changed else { return false }
        if copyStart < n { out.append(contentsOf: bytes[copyStart..<n]) }
        bytes = out
        return true
    }

    private static func applyKVRuleASCII(_ bytes: inout [UInt8], table: [[UInt8]], allowColon: Bool, allowSingleQuote: Bool, stopOnSpaceOrComma: Bool) -> Bool {
        let n = bytes.count
        var out: [UInt8] = []
        var copyStart = 0
        var i = 0
        var changed = false
        while i < n {
            guard isIdentChar(bytes[i]), (i == 0 || !isIdentChar(bytes[i &- 1])) else { i &+= 1; continue }
            var end = i
            while end < n && isIdentChar(bytes[end]) { end &+= 1 }
            guard matchesField(bytes, i, end, in: table) else { i = end; continue }
            var p = end
            while p < n && isASCIISpace(bytes[p]) { p &+= 1 }
            guard p < n else { i = end; continue }
            if bytes[p] == 0x3D {
                p &+= 1
            } else if allowColon && bytes[p] == 0x3A {
                p &+= 1
            } else if bytes[p] == 0x25 && p &+ 2 < n && bytes[p &+ 1] == 0x33 {
                let h = asciiLower(bytes[p &+ 2])
                if h == 0x64 || (allowColon && h == 0x61) { p &+= 3 } else { i = end; continue }
            } else {
                i = end
                continue
            }
            while p < n && isASCIISpace(bytes[p]) { p &+= 1 }
            guard p < n else { i = end; continue }
            let valEnd: Int
            if bytes[p] == 0x22 {
                var q = p &+ 1
                while q < n {
                    if bytes[q] == 0x5C { q &+= 2; continue }
                    if bytes[q] == 0x22 { break }
                    q &+= 1
                }
                guard q < n else { i = end; continue }
                valEnd = q &+ 1
            } else if allowSingleQuote && bytes[p] == 0x27 {
                var q = p &+ 1
                while q < n {
                    if bytes[q] == 0x5C { q &+= 2; continue }
                    if bytes[q] == 0x27 { break }
                    q &+= 1
                }
                guard q < n else { i = end; continue }
                valEnd = q &+ 1
            } else {
                var q = p
                while q < n {
                    let b = bytes[q]
                    if b == 0x26 || b == 0x0D || b == 0x0A || b == 0x22 || b == 0x27
                        || b == 0x3C || b == 0x3E || b == 0x29 || b == 0x5D || b == 0x7D {
                        break
                    }
                    if stopOnSpaceOrComma && (b == 0x3B || b == 0x2C || isASCIISpace(b)) {
                        break
                    }
                    q &+= 1
                }
                guard q > p else { i = end; continue }
                valEnd = q
            }
            if !changed { out.reserveCapacity(n); changed = true }
            if copyStart < i { out.append(contentsOf: bytes[copyStart..<i]) }
            out.append(contentsOf: placeholderBytes)
            copyStart = valEnd
            i = valEnd
        }
        guard changed else { return false }
        if copyStart < n { out.append(contentsOf: bytes[copyStart..<n]) }
        bytes = out
        return true
    }

    private static let lowerCookieOrAuthFields: [[UInt8]] = [
        Array("set-cookie".utf8), Array("cookie".utf8),
        Array("authorization".utf8), Array("proxy-authorization".utf8),
    ]

    private static func applyDSRuleASCII(_ bytes: inout [UInt8]) -> Bool {
        let n = bytes.count
        var out: [UInt8] = []
        var copyStart = 0
        var i = 0
        var changed = false
        while i &+ 2 < n {
            guard asciiLower(bytes[i]) == 0x64, asciiLower(bytes[i &+ 1]) == 0x73,
                  (i == 0 || !isIdentChar(bytes[i &- 1])),
                  !isIdentChar(bytes[i &+ 2]) else { i &+= 1; continue }
            var p = i &+ 2
            while p < n && isASCIISpace(bytes[p]) { p &+= 1 }
            guard p < n else { break }
            if bytes[p] == 0x3A || bytes[p] == 0x3D {
                p &+= 1
            } else if bytes[p] == 0x25 && p &+ 2 < n && bytes[p &+ 1] == 0x33 {
                let h = asciiLower(bytes[p &+ 2])
                if h == 0x64 || h == 0x61 { p &+= 3 } else { i &+= 2; continue }
            } else {
                i &+= 2
                continue
            }
            while p < n && isASCIISpace(bytes[p]) { p &+= 1 }
            guard p < n else { break }
            let valEnd: Int
            if bytes[p] == 0x22 {
                var q = p &+ 1
                while q < n {
                    if bytes[q] == 0x5C { q &+= 2; continue }
                    if bytes[q] == 0x22 { break }
                    q &+= 1
                }
                guard q < n else { i &+= 2; continue }
                valEnd = q &+ 1
            } else {
                var q = p
                while q < n && (bytes[q] >= 0x30 && bytes[q] <= 0x39) { q &+= 1 }
                var dsEnd: Int?
                if q > p && q < n && bytes[q] == 0x2C {
                    var r = q &+ 1
                    while r < n && ((bytes[r] >= 0x41 && bytes[r] <= 0x5A) || (bytes[r] >= 0x61 && bytes[r] <= 0x7A) || (bytes[r] >= 0x30 && bytes[r] <= 0x39)) {
                        r &+= 1
                    }
                    if r > q &+ 1 && r < n && bytes[r] == 0x2C {
                        var h = r &+ 1
                        while h < n && ((bytes[h] >= 0x30 && bytes[h] <= 0x39) || (bytes[h] >= 0x41 && bytes[h] <= 0x46) || (bytes[h] >= 0x61 && bytes[h] <= 0x66)) {
                            h &+= 1
                        }
                        if h &- (r &+ 1) >= 16 { dsEnd = h }
                    }
                }
                if let dsEnd {
                    valEnd = dsEnd
                } else {
                    var u = p
                    while u < n {
                        let b = bytes[u]
                        if isASCIISpace(b) || b == 0x3B || b == 0x26 || b == 0x2C || b == 0x22 || b == 0x27
                            || b == 0x3C || b == 0x3E || b == 0x29 || b == 0x5D || b == 0x7D {
                            break
                        }
                        u &+= 1
                    }
                    guard u > p else { i &+= 2; continue }
                    valEnd = u
                }
            }
            if !changed { out.reserveCapacity(n); changed = true }
            if copyStart < i { out.append(contentsOf: bytes[copyStart..<i]) }
            out.append(contentsOf: placeholderBytes)
            copyStart = valEnd
            i = valEnd
        }
        guard changed else { return false }
        if copyStart < n { out.append(contentsOf: bytes[copyStart..<n]) }
        bytes = out
        return true
    }

    private static func applyUserInfoRuleASCII(_ bytes: inout [UInt8]) -> Bool {
        let n = bytes.count
        var out: [UInt8] = []
        var copyStart = 0
        var i = 0
        var changed = false
        while i &+ 7 < n {
            guard asciiLower(bytes[i]) == 0x68, asciiLower(bytes[i &+ 1]) == 0x74,
                  asciiLower(bytes[i &+ 2]) == 0x74, asciiLower(bytes[i &+ 3]) == 0x70 else {
                i &+= 1; continue
            }
            var p = i &+ 4
            if p < n && asciiLower(bytes[p]) == 0x73 { p &+= 1 }
            guard p &+ 3 <= n, bytes[p] == 0x3A, bytes[p &+ 1] == 0x2F, bytes[p &+ 2] == 0x2F else {
                i &+= 1; continue
            }
            let schemeEnd = p &+ 3
            var q = schemeEnd
            while q < n {
                let b = bytes[q]
                if b == 0x40 || b == 0x2F || b == 0x3F || b == 0x23 || isASCIISpace(b) { break }
                q &+= 1
            }
            if q > schemeEnd && q < n && bytes[q] == 0x40 {
                if !changed { out.reserveCapacity(n); changed = true }
                if copyStart < schemeEnd { out.append(contentsOf: bytes[copyStart..<schemeEnd]) }
                copyStart = q &+ 1
                i = q &+ 1
            } else {
                i = schemeEnd
            }
        }
        guard changed else { return false }
        if copyStart < n { out.append(contentsOf: bytes[copyStart..<n]) }
        bytes = out
        return true
    }

    private static func applyUIDPathRuleASCII(_ bytes: inout [UInt8]) -> Bool {
        let n = bytes.count
        var out: [UInt8] = []
        var copyStart = 0
        var i = 0
        var changed = false
        while i &+ 5 < n {
            if bytes[i] == 0x2F, asciiLower(bytes[i &+ 1]) == 0x75,
               asciiLower(bytes[i &+ 2]) == 0x69, asciiLower(bytes[i &+ 3]) == 0x64,
               bytes[i &+ 4] == 0x2F, bytes[i &+ 5] >= 0x30 && bytes[i &+ 5] <= 0x39 {
                let prefixEnd = i &+ 5
                var q = prefixEnd &+ 1
                while q < n && bytes[q] >= 0x30 && bytes[q] <= 0x39 { q &+= 1 }
                if !changed { out.reserveCapacity(n + 16); changed = true }
                if copyStart < prefixEnd { out.append(contentsOf: bytes[copyStart..<prefixEnd]) }
                out.append(contentsOf: placeholderBytes)
                copyStart = q
                i = q
            } else {
                i &+= 1
            }
        }
        guard changed else { return false }
        if copyStart < n { out.append(contentsOf: bytes[copyStart..<n]) }
        bytes = out
        return true
    }

    private static func applyBearerRuleASCII(_ bytes: inout [UInt8]) -> Bool {
        let n = bytes.count
        var out: [UInt8] = []
        var copyStart = 0
        var i = 0
        var changed = false
        while i &+ 13 < n {
            guard asciiLower(bytes[i]) == 0x62, (i == 0 || !isWordChar(bytes[i &- 1])) else { i &+= 1; continue }
            let wordLen: Int
            if i &+ 6 < n && eqLower(bytes, i, i &+ 6, "bearer") { wordLen = 6 }
            else if i &+ 5 < n && eqLower(bytes, i, i &+ 5, "basic") { wordLen = 5 }
            else { i &+= 1; continue }
            var p = i &+ wordLen
            guard p < n && isASCIISpace(bytes[p]) else { i &+= 1; continue }
            while p < n && isASCIISpace(bytes[p]) { p &+= 1 }
            let tokStart = p
            while p < n {
                let b = bytes[p]
                let ok = (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || (b >= 0x30 && b <= 0x39)
                    || b == 0x2E || b == 0x5F || b == 0x7E || b == 0x2B || b == 0x2F || b == 0x3D || b == 0x2D
                if !ok { break }
                p &+= 1
            }
            if p &- tokStart >= 8 {
                if !changed { out.reserveCapacity(n); changed = true }
                if copyStart < i { out.append(contentsOf: bytes[copyStart..<i]) }
                out.append(contentsOf: placeholderBytes)
                copyStart = p
                i = p
            } else {
                i &+= wordLen
            }
        }
        guard changed else { return false }
        if copyStart < n { out.append(contentsOf: bytes[copyStart..<n]) }
        bytes = out
        return true
    }

    private static func applyDetachedDSRuleASCII(_ bytes: inout [UInt8]) -> Bool {
        let n = bytes.count
        var out: [UInt8] = []
        var copyStart = 0
        var i = 0
        var changed = false
        while i &+ 48 < n {
            guard bytes[i] >= 0x30 && bytes[i] <= 0x39, (i == 0 || !isWordChar(bytes[i &- 1])) else { i &+= 1; continue }
            var p = i
            while p < n && bytes[p] >= 0x30 && bytes[p] <= 0x39 { p &+= 1 }
            let dLen = p &- i
            if dLen >= 9 && dLen <= 11 && p &+ 40 <= n && bytes[p] == 0x2C && bytes[p &+ 7] == 0x2C {
                var midOK = true
                for k in 1...6 {
                    let b = bytes[p &+ k]
                    if !((b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || (b >= 0x30 && b <= 0x39)) {
                        midOK = false; break
                    }
                }
                if midOK {
                    var hexOK = true
                    for k in 8..<40 {
                        let b = bytes[p &+ k]
                        if !((b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x46) || (b >= 0x61 && b <= 0x66)) {
                            hexOK = false; break
                        }
                    }
                    let end = p &+ 40
                    if hexOK && (end == n || !isWordChar(bytes[end])) {
                        if !changed { out.reserveCapacity(n); changed = true }
                        if copyStart < i { out.append(contentsOf: bytes[copyStart..<i]) }
                        out.append(contentsOf: placeholderBytes)
                        copyStart = end
                        i = end
                        continue
                    }
                }
            }
            i = p
        }
        guard changed else { return false }
        if copyStart < n { out.append(contentsOf: bytes[copyStart..<n]) }
        bytes = out
        return true
    }

    private static func applyBareUIDRuleASCII(_ bytes: inout [UInt8]) -> Bool {
        let n = bytes.count
        var out: [UInt8] = []
        var copyStart = 0
        var i = 0
        var changed = false
        while i &+ 7 < n {
            guard bytes[i] >= 0x30 && bytes[i] <= 0x39 else { i &+= 1; continue }
            var p = i &+ 1
            while p < n && bytes[p] >= 0x30 && bytes[p] <= 0x39 { p &+= 1 }
            let dLen = p &- i
            if dLen >= 8 && dLen <= 11 {
                let leftOK = (i == 0) || (!isWordChar(bytes[i &- 1]) && bytes[i &- 1] != 0x2E)
                let rightOK = (p == n) || (!isWordChar(bytes[p]) && !(bytes[p] == 0x2E && p &+ 1 < n && bytes[p &+ 1] >= 0x30 && bytes[p &+ 1] <= 0x39))
                if leftOK && rightOK {
                    if !changed { out.reserveCapacity(n + 16); changed = true }
                    if copyStart < i { out.append(contentsOf: bytes[copyStart..<i]) }
                    out.append(contentsOf: placeholderBytes)
                    copyStart = p
                }
            }
            i = p
        }
        guard changed else { return false }
        if copyStart < n { out.append(contentsOf: bytes[copyStart..<n]) }
        bytes = out
        return true
    }

    private static func redactASCII(_ text: String, triggers: RuleMask) -> String {
        let mayMatch1 = triggers.isSuperset(of: [.quote, .colon])
        let mayMatch2 = triggers.contains(.colon) && matchesLiteral(.cookieOrAuth, in: text, triggers: triggers)
        let mayMatch3 = !triggers.isDisjoint(with: [.equals, .percent]) && matchesLiteral(.cookieOrAuth, in: text, triggers: triggers)
        let mayMatch4 = !triggers.isDisjoint(with: [.colon, .equals, .percent]) && matchesLiteral(.ds, in: text, triggers: triggers)
        let mayMatch5 = !triggers.isDisjoint(with: [.colon, .equals, .percent])
        let mayMatch6 = triggers.isSuperset(of: [.at, .colon, .slash])
        let mayMatch7 = triggers.isSuperset(of: [.slash, .digit]) && matchesLiteral(.uidPath, in: text, triggers: triggers)
        let mayMatch8 = triggers.isSuperset(of: [.letterB, .whitespace, .len14]) && matchesLiteral(.bearerOrBasic, in: text, triggers: triggers)
        let mayMatch9 = triggers.isSuperset(of: [.comma, .len49, .digit9])
        let mayMatch10 = triggers.contains(.digit8)
        guard mayMatch1 || mayMatch2 || mayMatch3 || mayMatch4 || mayMatch5
                || mayMatch6 || mayMatch7 || mayMatch8 || mayMatch9 || mayMatch10 else {
            return text
        }
        var bytes = Array(text.utf8)
        var changed = false
        if mayMatch1 && applyJSONRuleASCII(&bytes) { changed = true }
        if mayMatch2 && applyHeaderRuleASCII(&bytes) { changed = true }
        if mayMatch3 && applyKVRuleASCII(&bytes, table: lowerCookieOrAuthFields, allowColon: false, allowSingleQuote: false, stopOnSpaceOrComma: false) { changed = true }
        if mayMatch4 && applyDSRuleASCII(&bytes) { changed = true }
        if mayMatch5 && applyKVRuleASCII(&bytes, table: lowerAccountFields, allowColon: true, allowSingleQuote: true, stopOnSpaceOrComma: true) { changed = true }
        if mayMatch6 && applyUserInfoRuleASCII(&bytes) { changed = true }
        if mayMatch7 && applyUIDPathRuleASCII(&bytes) { changed = true }
        if mayMatch8 && applyBearerRuleASCII(&bytes) { changed = true }
        if mayMatch9 && applyDetachedDSRuleASCII(&bytes) { changed = true }
        if mayMatch10 && applyBareUIDRuleASCII(&bytes) { changed = true }
        return changed ? String(decoding: bytes, as: UTF8.self) : text
    }

    public static func redact(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        let triggers = scanTriggers(text)
        if !triggers.contains(.nonASCII) {
            return redactASCII(text, triggers: triggers)
        }
        var mutable: NSMutableString?
        var replacedAny = false
        for rule in rules {
            guard triggers.isSuperset(of: rule.requiredAll),
                  rule.requiredAny.isEmpty || !triggers.isDisjoint(with: rule.requiredAny),
                  triggers.contains(.nonASCII) || matchesLiteral(rule.literalCheck, in: text, triggers: triggers) else {
                continue
            }
            let target: NSMutableString
            if let existing = mutable {
                target = existing
            } else {
                let created = NSMutableString(string: text)
                mutable = created
                target = created
            }
            let count = rule.regex.replaceMatches(
                in: target,
                options: [],
                range: NSRange(location: 0, length: target.length),
                withTemplate: rule.replacement
            )
            if count > 0 { replacedAny = true }
        }
        guard replacedAny, let mutable else { return text }
        return mutable as String
    }

    private static func isSensitiveQueryName(_ name: String) -> Bool {
        var hasUpperOrNonASCII = false
        for byte in name.utf8 {
            if byte >= 0x80 || (byte >= 0x41 && byte <= 0x5A) {
                hasUpperOrNonASCII = true
                break
            }
        }
        return sensitiveQueryNames.contains(hasUpperOrNonASCII ? name.lowercased() : name)
    }

    public static func redact(url: URL) -> String {
        let raw = url.absoluteString
        let hasEscapes = raw.utf8.contains(0x25)
        guard hasEscapes || raw.utf8.contains(0x3F) || raw.utf8.contains(0x40),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return redact(raw)
        }
        var changed = false
        if components.user != nil { components.user = nil; changed = true }
        if components.password != nil { components.password = nil; changed = true }
        if hasEscapes {
            // Inspect decoded components separately so encoded delimiters cannot expose part of a value.
            let path = components.path
            if components.percentEncodedPath.contains("%"), redact(path) != path {
                components.path = "/" + placeholder
                changed = true
            }
            if let fragment = components.fragment, redact(fragment) != fragment {
                components.fragment = nil
                changed = true
            }
        }
        if let items = components.queryItems {
            let filtered = items.filter { item in
                guard !isSensitiveQueryName(item.name) else { return false }
                if hasEscapes {
                    let field = item.name + "=" + (item.value ?? "")
                    return redact(field) == field
                }
                return true
            }
            if filtered.count != items.count {
                components.queryItems = filtered.isEmpty ? nil : filtered
                changed = true
            }
        }
        return redact(changed ? (components.string ?? raw) : raw)
    }

    public static func redact(error: any Error) -> String {
        // Associated values and underlying errors may contain unlabeled account data.
        String(describing: type(of: error))
    }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: [])
    }
}

public enum StationLog {
    public enum Event: Sendable {
        case network(Network)
        case store(Store)
        case auth(Auth)
        case refresh(Refresh)
        case media(Media)
    }

    public enum Network: String, Sendable {
        case activityBackfillComplete, activityBackfillPartial, catalogRequestFailed, enkaRequestFailed
        case hostCircuitOpened, hostCircuitShortCircuited
    }

    public enum Store: String, Sendable {
        case fileReadFailed, fileWriteFailed, incompatibleArchive, archiveDecodeFailed, archiveSetAside
        case archiveOpenFailed, archiveSaveFailed, widgetSnapshotWriteFailed, watchSnapshotWriteFailed
        case backupHistoryWriteFailed, backupCopyWriteFailed, diagnosticsDecodeFailed, diagnosticsWriteFailed
    }

    public enum Auth: String, Sendable {
        case vaultReadFailed, vaultEntryUnreadable
        case sessionSaveFailed, sessionRestoreFailed, verifiedSessionSaveFailed, sessionRemovalFailed
    }

    public enum Refresh: String, Sendable {
        case accountRefreshStarted, readsPaused, readsDeferred, readsRetried
        case registered, registrationFailed, scheduled, schedulingFailed, pendingCleared
        case started, completed, cancelled, expired, unexpectedTask
        case watchSnapshotRejected, watchSendFailed
    }

    public enum Media: String, Sendable {
        case ticketDownloadFailed, ticketCutoutInvalid, ticketCutoutFailed, ticketLookupFailed
    }

    private static let subsystem = "com.kaush.ridustation"
    private static let network = Logger(subsystem: subsystem, category: "network")
    private static let store = Logger(subsystem: subsystem, category: "store")
    private static let auth = Logger(subsystem: subsystem, category: "auth")
    private static let refresh = Logger(subsystem: subsystem, category: "refresh")
    private static let media = Logger(subsystem: subsystem, category: "media")

    public static func redact(_ text: String) -> String {
        StationRedactor.redact(text)
    }

    public static func record(_ event: Event) {
        switch event {
        case .network(.activityBackfillComplete):
            network.notice("activityBackfillComplete")
        case .network(let event):
            let message = StationRedactor.redact(event.rawValue)
            network.error("\(message, privacy: .public)")
        case .store(.archiveSetAside):
            store.notice("archiveSetAside")
        case .store(let event):
            let message = StationRedactor.redact(event.rawValue)
            store.error("\(message, privacy: .public)")
        case .auth(let event):
            let message = StationRedactor.redact(event.rawValue)
            auth.error("\(message, privacy: .public)")
        case .refresh(let event):
            let level: OSLogType = switch event {
            case .registrationFailed, .schedulingFailed, .unexpectedTask, .watchSnapshotRejected, .watchSendFailed:
                .error
            default:
                .default
            }
            let message = StationRedactor.redact(event.rawValue)
            refresh.log(level: level, "\(message, privacy: .public)")
        case .media(let event):
            let message = StationRedactor.redact(event.rawValue)
            media.error("\(message, privacy: .public)")
        }
    }

    static func recordHoYoLABFailure(_ error: HoYoLABError, during operation: HoYoLABEndpoint.Operation) {
        guard let failure = HoYoLABFailure(error) else { return }
        let logger = failure.requiresAccountAction ? auth : network
        let message = StationRedactor.redact(failure.message(during: operation))
        logger.error("\(message, privacy: .public)")
    }

    enum HoYoLABFailure: String {
        case sessionExpired, chroniclePrivate, captchaRequired, maintenance, offline, rateLimited, httpError, decodeError

        init?(_ error: HoYoLABError) {
            switch error {
            case .sessionExpired: self = .sessionExpired
            case .chroniclePrivate: self = .chroniclePrivate
            case .captchaRequired: self = .captchaRequired
            case .maintenance: self = .maintenance
            case .offline: self = .offline
            case .rateLimited: self = .rateLimited
            case .httpError: self = .httpError
            case .decodeError: self = .decodeError
            case .cancelled: return nil
            }
        }

        var requiresAccountAction: Bool {
            switch self {
            case .sessionExpired, .chroniclePrivate, .captchaRequired: true
            default: false
            }
        }

        func message(during operation: HoYoLABEndpoint.Operation) -> String {
            StationRedactor.redact("HoYoLAB \(operation.label) failed (\(rawValue))")
        }
    }
}
