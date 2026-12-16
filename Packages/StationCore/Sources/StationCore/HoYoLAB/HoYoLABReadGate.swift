import Foundation

public enum HoYoLABReadGate: Hashable, Codable, Sendable {
    case open
    case paused(HoYoLABError, since: Date)
    case retryLater(HoYoLABError, at: Date)

    public enum Event: Hashable, Sendable {
        case readSucceeded
        case readFailed(HoYoLABError, at: Date)
        case youRetried
    }

    static let rateLimitWait: TimeInterval = 15 * 60
    static let offlineWait: TimeInterval = 5 * 60
    static let outageWait: TimeInterval = 30 * 60

    public func allowsBackgroundRead(at now: Date) -> Bool {
        switch self {
        case .open: true
        case .paused: false
        // No failure sets a wait of a day, so a longer one was saved while the phone's clock ran ahead.
        case .retryLater(_, let at): now >= at || at.timeIntervalSince(now) > 86_400
        }
    }

    public func on(_ event: Event) -> HoYoLABReadGate {
        switch event {
        case .readSucceeded, .youRetried:
            return .open
        case .readFailed(let error, let at):
            switch error {
            case .cancelled:
                return self
            case .sessionExpired, .captchaRequired, .chroniclePrivate:
                return .paused(error, since: at)
            case .rateLimited:
                return .retryLater(error, at: at.addingTimeInterval(Self.rateLimitWait))
            case .offline:
                return .retryLater(error, at: at.addingTimeInterval(Self.offlineWait))
            case .maintenance(let endsAt):
                return .retryLater(error, at: endsAt ?? at.addingTimeInterval(Self.outageWait))
            case .httpError, .decodeError:
                return .retryLater(error, at: at.addingTimeInterval(Self.outageWait))
            }
        }
    }
}
