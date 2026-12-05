import Foundation

public struct CodeRedemption: Hashable, Sendable {
    public struct Code: RawRepresentable, Hashable, Codable, Sendable {
        public let rawValue: String

        public init?(rawValue: String) {
            let code = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard (4...32).contains(code.count),
                  code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
            self.rawValue = code
        }
    }

    public enum Phase: Hashable, Sendable {
        case unlinkedCopyOnly
        case ready
        case redeeming
        case redeemed
        case alreadyRedeemed
        case expired
        case invalid
        case ineligible
        case rateLimited(until: Date)
        case captchaRequired
        case sessionExpired
        case failed(HoYoLABError)

        var isFinal: Bool {
            switch self {
            case .redeemed, .alreadyRedeemed, .expired, .invalid, .ineligible: true
            default: false
            }
        }
    }

    public enum Answer: Hashable, Sendable {
        case redeemed
        case alreadyRedeemed
        case expired
        case invalid
        case ineligible
        case rateLimited(until: Date)
        case captchaRequired
        case sessionExpired
        case failed(HoYoLABError)

        var phase: Phase {
            switch self {
            case .redeemed: .redeemed
            case .alreadyRedeemed: .alreadyRedeemed
            case .expired: .expired
            case .invalid: .invalid
            case .ineligible: .ineligible
            case .rateLimited(let until): .rateLimited(until: until)
            case .captchaRequired: .captchaRequired
            case .sessionExpired: .sessionExpired
            case .failed(let error): .failed(error)
            }
        }
    }

    public enum Event: Hashable, Sendable {
        case youTapRedeem
        case serverAnswered(Answer)
        case clockTicked(Date)
        case accountLinked
        case accountUnlinked
    }

    public let phase: Phase
    public let accountLinked: Bool

    public init(accountLinked: Bool) {
        self.init(phase: accountLinked ? .ready : .unlinkedCopyOnly, accountLinked: accountLinked)
    }

    private init(phase: Phase, accountLinked: Bool) {
        self.phase = phase
        self.accountLinked = accountLinked
    }

    public var canSend: Bool {
        guard accountLinked else { return false }
        switch phase {
        case .ready, .captchaRequired, .failed: return true
        default: return false
        }
    }

    public func on(_ event: Event) -> CodeRedemption {
        switch (event, phase) {
        case (.youTapRedeem, _) where canSend:
            return CodeRedemption(phase: .redeeming, accountLinked: true)
        case (.serverAnswered(let answer), .redeeming):
            let next = answer.phase
            return CodeRedemption(phase: !accountLinked && !next.isFinal ? .unlinkedCopyOnly : next,
                                  accountLinked: accountLinked)
        case (.clockTicked(let now), .rateLimited(let until)) where now >= until:
            return CodeRedemption(phase: .ready, accountLinked: accountLinked)
        case (.accountLinked, .unlinkedCopyOnly), (.accountLinked, .sessionExpired):
            return CodeRedemption(phase: .ready, accountLinked: true)
        case (.accountLinked, _):
            return CodeRedemption(phase: phase, accountLinked: true)
        case (.accountUnlinked, _) where phase.isFinal || phase == .redeeming:
            return CodeRedemption(phase: phase, accountLinked: false)
        case (.accountUnlinked, _):
            return CodeRedemption(phase: .unlinkedCopyOnly, accountLinked: false)
        default:
            return self
        }
    }
}
