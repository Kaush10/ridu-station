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
    ]

    init(retcode: Int) {
        self = Self.retcodes[retcode] ?? .decodeError
    }

    init(httpStatus: Int) {
        switch httpStatus {
        case 429: self = .rateLimited
        case 503: self = .maintenance(endsAt: nil)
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
