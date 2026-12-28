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

    private static let rules: [(NSRegularExpression, String)] = [
        // 1. JSON / quoted key-value pairs for all sensitive headers, cookies, and query tokens.
        (regex(#"(?i)"(?:\#(accountPattern)|set-cookie|cookie|ds|authorization|proxy-authorization)"\s*:\s*(?:"(?:\\.|[^"\\])*"|[^,\}\]\r\n]+)"#),
         #""[REDACTED]":"[REDACTED]""#),
        // 2. Full HTTP header lines (Cookie, Set-Cookie, Authorization, Proxy-Authorization).
        (regex(#"(?i)(?<![A-Za-z0-9_-])(?:set-cookie|cookie|authorization|proxy-authorization)[ \t]*:[^\r\n]+"#),
         placeholder),
        // 3. Query / assignment form of Cookie, Set-Cookie, or Authorization.
        (regex(#"(?i)(?<![A-Za-z0-9_-])(?:set-cookie|cookie|authorization|proxy-authorization)\s*(?:=|%3d)\s*(?:"(?:\\.|[^"\\])*"|[^&\r\n"'<>)\]}]+)"#),
         placeholder),
        // 4. HoYoLAB DS header or key-value pair (including comma-delimited t,r,hash values).
        (regex(#"(?i)(?<![A-Za-z0-9_-])ds\s*(?::|=|%3d|%3a)\s*(?:"(?:\\.|[^"\\])*"|\d+,[A-Za-z0-9]+,[0-9a-fA-F]{16,}|[^\s;&,\r\n"'<>)\]}]+)"#),
         placeholder),
        // 5. Cookie tokens and authkey parameters in query strings, cookie headers, or text.
        (regex(#"(?i)(?<![A-Za-z0-9_-])(?:\#(accountPattern))\s*(?:=|:|%3d|%3a)\s*(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[^;&\r\n\s"'<>)\]},]+)"#),
         placeholder),
        (regex(#"(?i)(https?://)[^/\s?#@]+@"#), "$1"),
        // Enka carries the account in the path, outside the query string.
        (regex(#"(?i)(/uid/)[0-9]+"#), "$1" + placeholder),
        // 6. Detached Bearer/Basic tokens and detached HoYoLAB DS signature tokens.
        (regex(#"(?i)\b(?:Bearer|Basic)\s+[A-Za-z0-9._~+/=-]{8,}"#), placeholder),
        (regex(#"\b\d{9,11},[A-Za-z0-9]{6},[0-9a-fA-F]{32}\b"#), placeholder),
        // GameUID descriptions can appear without a field name.
        (regex(#"(?<!\.)\b[0-9]{8,11}\b(?!\.[0-9])"#), placeholder),
    ]

    public static func redact(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var output = text
        for (pattern, replacement) in rules {
            let range = NSRange(output.startIndex..., in: output)
            output = pattern.stringByReplacingMatches(in: output, options: [], range: range, withTemplate: replacement)
        }
        return output
    }

    public static func redact(url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return redact(url.absoluteString)
        }
        if components.user != nil { components.user = nil }
        if components.password != nil { components.password = nil }
        if let items = components.queryItems {
            components.queryItems = items.filter { !sensitiveQueryNames.contains($0.name.lowercased()) }
            if components.queryItems?.isEmpty == true {
                components.queryItems = nil
            }
        }
        return redact(components.string ?? url.absoluteString)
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
