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

/// A batch has one result. Previously used and otherwise skipped codes stay silent.
struct RedemptionFeedback {
    private(set) var sound: StationSound?

    mutating func record(_ answer: CodeRedemption.Answer?) {
        switch answer {
        case .redeemed: sound = .receipt
        case .failed(.cancelled): break
        case .captchaRequired, .sessionExpired, .failed:
            if sound == nil { sound = .softError }
        default: break
        }
    }
}

@Observable
final class EventsRedeemQueue {
    private(set) var waiting: [CodeRedemption.Code] = []
    private(set) var isRunning = false
    private(set) var isSavingReward = false
    private(set) var plannerFailurePulse = 0
    @ObservationIgnored private var ceremonyAccount: UUID?
    private(set) var ceremony: EventsCeremony?
    private(set) var stampPulse = 0
    private(set) var skippedPulse = 0
    private(set) var cooldownWarnPulse = 0
    private(set) var payoffSuccessPulse = 0
    private(set) var payoffWarningPulse = 0
    @ObservationIgnored private let spacing: Duration
    @ObservationIgnored private let sealPause: Duration
    @ObservationIgnored private let stepPause: Duration
    @ObservationIgnored private let payoffPause: Duration
    @ObservationIgnored private let tickInterval: Duration

    init(spacing: Duration = .seconds(EventsCeremony.defaultCooldown),
         sealPause: Duration = .milliseconds(500),
         stepPause: Duration = .milliseconds(620),
         payoffPause: Duration = .milliseconds(900),
         tickInterval: Duration = .milliseconds(100)) {
        self.spacing = spacing
        self.sealPause = sealPause
        self.stepPause = stepPause
        self.payoffPause = payoffPause
        self.tickInterval = tickInterval
    }

    func redeem(_ codes: [CodeRedemption.Code], with station: PublicStation) async {
        guard !isRunning, !codes.isEmpty else { return }
        isRunning = true
        let revision = station.accountRevision
        defer {
            waiting = []
            isRunning = false
        }
        waiting = codes
        var feedback = RedemptionFeedback()
        while let code = waiting.first, !Task.isCancelled, station.accountRevision == revision {
            feedback.record(await station.performRedemption(code))
            waiting.removeFirst()
            switch station.inputs.redemption(of: code).phase {
            case .rateLimited, .sessionExpired: waiting = []
            default: break
            }
            if !waiting.isEmpty { try? await Task.sleep(for: spacing) }
        }
        if station.accountRevision == revision { StationSound.play(feedback.sound) }
    }

    func runCeremony(codes: [EventsBoard.Code], version: String?, with station: PublicStation,
                     reduceMotion: Bool = false) async {
        guard !isRunning, !codes.isEmpty, !Task.isCancelled else { return }
        let revision = station.accountRevision
        ceremonyAccount = revision
        var feedback = RedemptionFeedback()
        await runCeremony(codes: codes, version: version, reduceMotion: reduceMotion, now: station.now,
                          isCurrent: { station.accountRevision == revision }) { code in
            feedback.record(await station.performRedemption(code))
            return station.inputs.redemption(of: code).phase
        }
        if station.accountRevision == revision { StationSound.play(feedback.sound) }
    }

    func runCeremony(codes: [EventsBoard.Code], version: String?, reduceMotion: Bool = false,
                     now: () -> Date, isCurrent: () -> Bool = { true },
                     redeem: (CodeRedemption.Code) async -> CodeRedemption.Phase) async {
        guard !isRunning, !codes.isEmpty, !Task.isCancelled else { return }
        isRunning = true
        defer {
            if Task.isCancelled || !isCurrent() { ceremony = nil }
            waiting = []
            isRunning = false
        }
        waiting = codes.compactMap { CodeRedemption.Code(rawValue: $0.code) }
        var model = EventsCeremony.begin(codes: codes, version: version)
        model.breakSeal()
        ceremony = model
        let sealWait = reduceMotion ? min(sealPause, .milliseconds(160)) : sealPause
        if sealWait > .zero { try? await Task.sleep(for: sealWait) }

        let totalSpacing = Self.seconds(spacing)
        for index in model.tickets.indices {
            guard !Task.isCancelled, isCurrent() else { return }
            guard let rawCode = CodeRedemption.Code(rawValue: model.tickets[index].code) else { continue }
            model.startSending(index: index)
            ceremony = model
            let phase = await redeem(rawCode)
            guard !Task.isCancelled, isCurrent() else { return }
            if !waiting.isEmpty { waiting.removeFirst() }
            model.recordAnswer(index: index, phase: phase, at: now())
            ceremony = model

            let outcome = model.tickets[index].outcome
            if outcome.isAccepted {
                stampPulse += 1
            } else if outcome.isSkipped {
                skippedPulse += 1
            } else {
                payoffWarningPulse += 1
            }

            if outcome.isStopped {
                waiting = []
                break
            }

            if index + 1 < model.tickets.count {
                let pause = reduceMotion ? min(stepPause, .milliseconds(220)) : stepPause
                if pause > .zero { try? await Task.sleep(for: pause) }
                guard !Task.isCancelled, isCurrent() else { return }
                if totalSpacing > 0 {
                    model.beginCooldown(nextIndex: index + 1, duration: totalSpacing)
                    ceremony = model
                    await runCooldown(total: totalSpacing, model: &model)
                }
            }
        }

        guard !Task.isCancelled, isCurrent() else { return }
        if model.tickets.contains(where: { $0.outcome.isAccepted }) {
            model.enterPayoff()
            ceremony = model
            payoffSuccessPulse += 1
            let finishWait = reduceMotion ? min(payoffPause, .milliseconds(250)) : payoffPause
            if finishWait > .zero { try? await Task.sleep(for: finishWait) }
            guard !Task.isCancelled, isCurrent() else { return }
            _ = model.finish(at: now())
            ceremony = model
        } else {
            _ = model.finish(at: now())
            ceremony = model
            payoffWarningPulse += 1
        }
    }

    func addAfterglowToPlanner(with station: PublicStation) async {
        guard !isSavingReward, ceremonyAccount == nil || ceremonyAccount == station.accountRevision,
              var model = ceremony, let amount = model.markAddedToPlanner() else { return }
        isSavingReward = true
        defer { isSavingReward = false }
        if await station.addPolychromesToWallet(amount) {
            if ceremony?.runID == model.runID { ceremony = model }
        } else {
            plannerFailurePulse += 1
        }
    }

    func clearCeremony() {
        guard !isRunning else { return }
        ceremony = nil
    }

    #if DEBUG
    func setDebugCeremony(_ model: EventsCeremony) {
        ceremony = model
    }
    #endif

    func isQueued(_ code: String) -> Bool {
        waiting.contains { $0.rawValue == code }
    }

    private func runCooldown(total: TimeInterval, model: inout EventsCeremony) async {
        let start = ContinuousClock.now
        var warned = false
        while !Task.isCancelled {
            let elapsed = Self.seconds(ContinuousClock.now - start)
            let remaining = max(0, total - elapsed)
            model.updateCooldown(remaining: remaining)
            ceremony = model
            if !warned, remaining <= 1.0, remaining > 0 {
                warned = true
                cooldownWarnPulse += 1
            }
            if remaining <= 0 { break }
            let slice = min(tickInterval, .milliseconds(Int((remaining * 1000).rounded(.up))))
            try? await Task.sleep(for: slice)
        }
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) * 1e-18
    }
}

enum EventsPasteboard {
    static func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #endif
    }
}
