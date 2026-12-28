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

    public static func redact(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        let triggers = scanTriggers(text)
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
