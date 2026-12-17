import Foundation

public enum HoYoLABError: Error, Hashable, Codable, Sendable {
    case sessionExpired(retcode: Int)
    case chroniclePrivate(retcode: Int)
    case captchaRequired(retcode: Int)
    case maintenance(endsAt: Date?)
    case offline
    case rateLimited
    case httpError(Int)
    case decodeError
    case cancelled

    public var isGlobalFailure: Bool {
        switch self {
        case .sessionExpired, .chroniclePrivate, .captchaRequired, .maintenance, .offline, .rateLimited: true
        case .cancelled, .httpError, .decodeError: false
        }
    }

    // HoYoLAB retcodes (genshin.py errors.py and constants.GEETEST_RETCODES).
    static let retcodes: [Int: HoYoLABError] = [
        -100: .sessionExpired(retcode: -100),
        -101: .sessionExpired(retcode: -101),
        10001: .sessionExpired(retcode: 10001),
        -1071: .sessionExpired(retcode: -1071),
        10102: .chroniclePrivate(retcode: 10102),
        10104: .chroniclePrivate(retcode: 10104),
        1034: .captchaRequired(retcode: 1034),
        10035: .captchaRequired(retcode: 10035),
        -110: .rateLimited,
        10101: .rateLimited,
        10041: .rateLimited,
    ]

    var circuitCooldown: (baseSeconds: TimeInterval, sessionScoped: Bool)? {
        switch self {
        case .captchaRequired, .sessionExpired, .chroniclePrivate:
            (120, true)
        case .rateLimited, .maintenance:
            (60, false)
        case .offline, .httpError, .decodeError, .cancelled:
            nil
        }
    }

    init(retcode: Int) {
        self = Self.retcodes[retcode] ?? .decodeError
    }

    init(httpStatus: Int, retryAfterEndsAt: Date? = nil) {
        switch httpStatus {
        case 429: self = .rateLimited
        case 503: self = .maintenance(endsAt: retryAfterEndsAt)
        default: self = .httpError(httpStatus)
        }
    }

    init(urlError: URLError) {
        if urlError.code == .cancelled {
            self = .cancelled
        } else {
            self = urlError.meansOffline ? .offline : .httpError(urlError.code.rawValue)
        }
    }
}

extension HoYoLABError: CustomStringConvertible, CustomDebugStringConvertible, LocalizedError {
    public var description: String {
        let summary: String = switch self {
        case .sessionExpired(let retcode): "HoYoLAB session expired (retcode \(retcode))"
        case .chroniclePrivate(let retcode): "HoYoLAB chronicle is private (retcode \(retcode))"
        case .captchaRequired(let retcode): "HoYoLAB verification required (retcode \(retcode))"
        case .maintenance: "HoYoLAB service unavailable for maintenance"
        case .offline: "HoYoLAB request failed (offline)"
        case .rateLimited: "HoYoLAB request rate limited"
        case .httpError(let status): "HoYoLAB HTTP error (\(status))"
        case .decodeError: "HoYoLAB response could not be decoded"
        case .cancelled: "HoYoLAB request cancelled"
        }
        return StationRedactor.redact(summary)
    }

    public var debugDescription: String { description }
    public var errorDescription: String? { description }
}
