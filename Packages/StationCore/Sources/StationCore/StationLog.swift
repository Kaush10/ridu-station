import OSLog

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

    public static func record(_ event: Event) {
        switch event {
        case .network(.activityBackfillComplete):
            network.notice("activityBackfillComplete")
        case .network(let event):
            network.error("\(event.rawValue, privacy: .public)")
        case .store(.archiveSetAside):
            store.notice("archiveSetAside")
        case .store(let event):
            store.error("\(event.rawValue, privacy: .public)")
        case .auth(let event):
            auth.error("\(event.rawValue, privacy: .public)")
        case .refresh(let event):
            let level: OSLogType = switch event {
            case .registrationFailed, .schedulingFailed, .unexpectedTask, .watchSnapshotRejected, .watchSendFailed:
                .error
            default:
                .default
            }
            refresh.log(level: level, "\(event.rawValue, privacy: .public)")
        case .media(let event):
            media.error("\(event.rawValue, privacy: .public)")
        }
    }

    static func recordHoYoLABFailure(_ error: HoYoLABError, during operation: HoYoLABEndpoint.Operation) {
        guard let failure = HoYoLABFailure(error) else { return }
        let logger = failure.requiresAccountAction ? auth : network
        logger.error("\(failure.message(during: operation), privacy: .public)")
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
            "HoYoLAB \(operation.label) failed (\(rawValue))"
        }
    }
}
