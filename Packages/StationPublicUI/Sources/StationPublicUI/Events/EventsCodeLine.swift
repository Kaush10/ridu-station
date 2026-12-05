import Foundation
import Observation
import StationCore
import StationDesignKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct EventsCodeLine: Hashable {
    enum Mark: Hashable {
        case new
        case working
        case redeemed(String)
        case used
        case ended(String)
        case note(String, Tone)
        case wait(until: Date)
    }

    enum Tone: Hashable {
        case muted, amber, red
    }

    enum CodeTone: Hashable {
        case bright, settled, struck
    }

    enum Feel: Hashable {
        case success, warning, error

        var feedback: SensoryFeedback {
            switch self {
            case .success: PublicHaptics.success
            case .warning: PublicHaptics.warning
            case .error: PublicHaptics.failure
            }
        }
    }

    let code: String
    let detail: String
    let mark: Mark
    let codeTone: CodeTone
    let feel: Feel?
    let isIdle: Bool
    let needsAccount: Bool

    init(_ code: EventsBoard.Code, now: Date, format: EventsFormat, queued: Bool = false) {
        self.code = code.code
        let rewards = code.rewards.isEmpty ? "Added by you" : EventsFormat.rewards(code.rewards)
        let open = code.expires.map { "\(rewards) · ends \(format.weekdayDay($0))" } ?? rewards
        var detail = open, mark = Mark.new, tone = CodeTone.bright
        var feel: Feel?, idle = false, needsAccount = false
        switch code.status {
        case .redeemed(let at):
            detail = rewards
            mark = .redeemed(now.timeIntervalSince(at) < 60 ? "Now" : format.day(at))
            tone = .settled
        case .expired:
            detail = ""
            mark = .ended(code.expires.map { "Ended \(format.day($0))" } ?? "Expired")
            tone = .struck
        case .new(let redemption):
            switch redemption.phase {
            case .ready, .unlinkedCopyOnly:
                mark = queued ? .working : .new
                idle = !queued
            case .redeeming:
                mark = .working
            case .redeemed:
                detail = rewards
                mark = .redeemed("Now")
                tone = .settled
                feel = .success
            case .alreadyRedeemed:
                detail = "HoYoLAB says this UID used it"
                mark = .used
                tone = .settled
                feel = .warning
            case .expired:
                detail = code.expires.map { "Ended \(format.weekdayDay($0))" } ?? "HoYoLAB says it has ended"
                mark = .ended("Expired")
                tone = .struck
                feel = .warning
            case .invalid:
                detail = "HoYoLAB doesn't know this code"
                mark = .note("Invalid", .muted)
                tone = .struck
                feel = .warning
            case .ineligible:
                detail = "This UID can't use it yet"
                mark = .note("Not eligible", .muted)
                tone = .settled
                feel = .warning
            case .rateLimited(let until):
                detail = "HoYoLAB asked for a moment"
                mark = .wait(until: until)
                feel = .warning
            case .captchaRequired:
                detail = "HoYoLAB wants a captcha · try again"
                mark = .note("Captcha", .amber)
                feel = .error
            case .sessionExpired:
                detail = "Sign in to HoYoLAB again"
                mark = .note("Sign in", .amber)
                feel = .error
                needsAccount = true
            case .failed(let error):
                detail = switch error {
                case .offline: "No connection · try again"
                case .maintenance: "HoYoLAB is down for maintenance"
                default: "Didn't go through · try again"
                }
                mark = .note("Retry", .red)
                feel = .error
            }
        }
        self.detail = detail
        self.mark = mark
        codeTone = tone
        self.feel = feel
        isIdle = idle
        self.needsAccount = needsAccount
    }

    static func phase(of code: EventsBoard.Code) -> CodeRedemption.Phase? {
        if case .new(let redemption) = code.status { redemption.phase } else { nil }
    }
}

extension EventsBoard.Codes {
    var waiting: [EventsBoard.Code] {
        new.filter { code in
            guard case .new(let redemption) = code.status else { return false }
            switch redemption.phase {
            case .redeemed, .alreadyRedeemed, .expired, .invalid, .ineligible: return false
            default: return true
            }
        }
    }

    var sendable: [CodeRedemption.Code] {
        new.compactMap { code in
            guard case .new(let redemption) = code.status, redemption.canSend else { return nil }
            return CodeRedemption.Code(rawValue: code.code)
        }
    }

    var historyLine: String {
        [redeemed.isEmpty ? nil : "\(redeemed.count) redeemed", expired.isEmpty ? nil : "\(expired.count) expired"]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

@Observable
final class EventsRedeemQueue {
    private(set) var waiting: [CodeRedemption.Code] = []
    private(set) var isRunning = false
    @ObservationIgnored private let spacing: Duration

    init(spacing: Duration = .seconds(HoYoLABPublicClient.redemptionCooldown) + .milliseconds(500)) {
        self.spacing = spacing
    }

    func redeem(_ codes: [CodeRedemption.Code], with station: PublicStation) async {
        guard !isRunning, !codes.isEmpty else { return }
        isRunning = true
        waiting = codes
        while let code = waiting.first {
            await station.redeem(code)
            waiting.removeFirst()
            switch station.inputs.redemption(of: code).phase {
            case .rateLimited, .sessionExpired: waiting = []
            default: break
            }
            if !waiting.isEmpty { try? await Task.sleep(for: spacing) }
        }
        isRunning = false
    }

    func isQueued(_ code: String) -> Bool {
        waiting.contains { $0.rawValue == code }
    }
}

enum EventsPasteboard {
    static func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #endif
    }
}
