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

    var sendableEntries: [EventsBoard.Code] {
        new.filter { code in
            guard case .new(let redemption) = code.status else { return false }
            return redemption.canSend && CodeRedemption.Code(rawValue: code.code) != nil
        }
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

/// The station's one redemption run, shared by Today and Events. It outlives both pages and the codes drawer, so a run
/// keeps going and its receipt waits wherever the drawer opens next. Ceremony Lab makes its own.
@Observable
final class EventsRedeemQueue {
    private(set) var waiting: [CodeRedemption.Code] = []
    private(set) var ceremony: EventsCeremony?
    private(set) var plannerFailurePulse = 0
    private(set) var payoffSuccessPulse = 0
    private(set) var payoffWarningPulse = 0
    private var activeRun: UUID?
    private var savingRun: UUID?
    @ObservationIgnored var spacing: Duration
    @ObservationIgnored private let tickInterval: Duration

    var isRunning: Bool { activeRun != nil }
    var isSavingReward: Bool { savingRun != nil }

    init(spacing: Duration = .seconds(EventsCeremony.defaultCooldown), tickInterval: Duration = .milliseconds(100)) {
        self.spacing = spacing
        self.tickInterval = tickInterval
    }

    /// Codes go out `spacing` apart, counted from the station's last real request, so a second run waits out the first.
    /// A rate limit HoYoLAB put on one code holds every code until it ends.
    func runCeremony(codes: [EventsBoard.Code], version: String?, with station: PublicStation,
                     reduceMotion: Bool = false) async {
        let revision = station.accountRevision
        var seen = Set<CodeRedemption.Code>()
        let current = codes.filter { item in
            guard let code = CodeRedemption.Code(rawValue: item.code) else { return false }
            return seen.insert(code).inserted && station.inputs.redemption(of: code).canSend
        }
        let now = station.now()
        let hold = station.inputs.redemptions.values.compactMap { redemption -> TimeInterval? in
            guard case .rateLimited(let until) = redemption.phase, until > now else { return nil }
            return until.timeIntervalSince(now)
        }.max().map { ContinuousClock.now + .seconds($0) }
        var feedback = RedemptionFeedback()
        let finished = await run(codes: current, version: version, after: { station.lastRedemptionRequest }, hold: hold,
                                 now: station.now, isCurrent: { station.accountRevision == revision }) { code in
            // No answer for a run still current means the station never sent the code.
            guard let answer = await station.performRedemption(code) else { return .ready }
            feedback.record(answer)
            return CodeRedemption(accountLinked: true).on(.youTapRedeem).on(.serverAnswered(answer)).phase
        }
        if finished { StationSound.play(feedback.sound) }
    }

    func runCeremony(codes: [EventsBoard.Code], version: String?, reduceMotion: Bool = false,
                     now: () -> Date, isCurrent: () -> Bool = { true },
                     redeem: (CodeRedemption.Code) async -> CodeRedemption.Phase) async {
        _ = await run(codes: codes, version: version, after: { nil }, hold: nil, now: now, isCurrent: isCurrent, redeem: redeem)
    }

    /// True once the run reached its receipt. A cancelled run or one `reset()` dropped touches nothing after that.
    /// `otherRequest` is read on every tick: a request the last account left in flight can land during the cooldown.
    /// A receipt still saving to Plan can't be retried: its reward would carry into the retry and be credited twice.
    private func run(codes: [EventsBoard.Code], version: String?, after otherRequest: () -> ContinuousClock.Instant?,
                     hold: ContinuousClock.Instant?, now: () -> Date, isCurrent: () -> Bool,
                     redeem: (CodeRedemption.Code) async -> CodeRedemption.Phase) async -> Bool {
        guard !isRunning, !isSavingReward, !codes.isEmpty, !Task.isCancelled else { return false }
        var model = EventsCeremony.begin(codes: codes, version: version, continuing: ceremony)
        let run = model.runID
        activeRun = run
        waiting = model.tickets.filter { $0.outcome == .pending }.compactMap { CodeRedemption.Code(rawValue: $0.code) }
        ceremony = model
        defer {
            if activeRun == run {
                if Task.isCancelled { ceremony = nil }
                waiting = []
                activeRun = nil
            }
        }

        var ownRequest: ContinuousClock.Instant?
        var earned = false
        for index in model.tickets.indices where model.tickets[index].outcome == .pending {
            guard let code = CodeRedemption.Code(rawValue: model.tickets[index].code) else { continue }
            var isCooling = false
            while isLive(run), isCurrent() {
                let lastRequest = [ownRequest, otherRequest()].compactMap { $0 }.max()
                guard let due = [hold, lastRequest.map { $0 + spacing }].compactMap({ $0 }).max() else { break }
                let remaining = ContinuousClock.now.duration(to: due)
                guard remaining > .zero else { break }
                if isCooling {
                    model.updateCooldown(remaining: Self.seconds(remaining))
                } else {
                    model.beginCooldown(nextIndex: index, duration: Self.seconds(remaining))
                    isCooling = true
                }
                ceremony = model
                try? await Task.sleep(for: min(tickInterval, remaining))
            }
            guard isLive(run) else { return false }
            // A session renewal can stop the next send. A Proxy change cancels the run entirely.
            guard isCurrent() else { break }
            model.startSending(index: index)
            ceremony = model
            let phase = await redeem(code)
            ownRequest = .now
            guard isLive(run) else { return false }
            if !waiting.isEmpty { waiting.removeFirst() }
            model.recordAnswer(index: index, phase: phase, at: now())
            ceremony = model
            let outcome = model.tickets[index].outcome
            if outcome.isAccepted { earned = true }
            if outcome.isStopped || outcome == .pending { break }
        }

        model.finish(at: now())
        ceremony = model
        if !isCurrent() {
            sessionRenewed()
            if ceremony == nil { return false }
        }
        if earned { payoffSuccessPulse += 1 } else { payoffWarningPulse += 1 }
        return true
    }

    func addAfterglowToPlanner(with station: PublicStation) async {
        guard !isSavingReward, var model = ceremony, let amount = model.markAddedToPlanner() else { return }
        let run = model.runID
        savingRun = run
        let saved = await station.addPolychromesToWallet(amount)
        guard savingRun == run else { return }
        savingRun = nil
        if !saved {
            plannerFailurePulse += 1
        } else if ceremony?.runID == run {
            ceremony = model
        }
    }

    func clearCeremony() {
        guard !isRunning else { return }
        ceremony = nil
    }

    /// A renewed session clears an expired sign-in prompt. The run owns any answer still on its way.
    func sessionRenewed() {
        guard let ceremony, case .halted = ceremony.stage,
              ceremony.tickets.contains(where: { $0.outcome == .sessionExpired }) else { return }
        self.ceremony = nil
    }

    /// Drops the run, the receipt and any planner save the last account left. The station calls it as the account
    /// changes; work still in flight finds its run gone. Pulses only count up, since rewinding one would fire its haptic.
    func reset() {
        activeRun = nil
        savingRun = nil
        waiting = []
        ceremony = nil
    }

    #if DEBUG
    func setDebugCeremony(_ model: EventsCeremony) {
        ceremony = model
    }
    #endif

    private func isLive(_ run: UUID) -> Bool {
        !Task.isCancelled && activeRun == run
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        duration / .seconds(1)
    }
}

enum EventsPasteboard {
    static func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #endif
    }
}
