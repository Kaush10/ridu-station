import StationCore
import StationDesignKit
import SwiftUI

struct CodeReceipt {
    /// What a row can claim about its code. Only `accepted` has earned its rewards.
    enum RowState: Hashable {
        case waiting, next, sending, accepted, rejected, stopped, unsent
    }

    let model: EventsCeremony
    let finished: Bool
    let credit: EventsCeremony.AfterglowState?
    let nextCode: String?
    let seconds: Int?
    let fraction: Double?

    init(_ model: EventsCeremony) {
        self.model = model
        var result: EventsCeremony.AfterglowState?
        var upcoming: String?
        var countdown: Int?
        var progress: Double?
        switch model.stage {
        case .afterglow(let value):
            result = value
            finished = true
        case .halted:
            finished = true
        case .conveyor(let run):
            finished = false
            if case .cooldown(let remaining, _) = run.subphase {
                upcoming = run.currentTicket?.code
                countdown = max(1, Int(remaining.rounded(.up)))
                progress = 1 - run.cooldownProgress
            }
        default:
            finished = false
        }
        credit = result
        nextCode = upcoming
        seconds = countdown
        fraction = progress
    }

    var accepted: Int { model.tickets.count { $0.outcome.isAccepted } }
    var amount: Int { model.tickets.filter { $0.outcome.isAccepted }.map(\.polychromes).reduce(0, +) }
    var countsCodes: Bool { !model.tickets.contains { $0.polychromes > 0 && (!finished || $0.outcome.isAccepted) } }
    var caption: String {
        if !finished { return "Redeemed so far" }
        if accepted == 0 { return "Redeemed this time" }
        if countsCodes { return "Redeemed" }
        return "\(accepted) of \(model.tickets.count) redeemed"
    }

    var progressLabel: String {
        let total = model.tickets.count
        let position = min(model.tickets.count { $0.outcome.isTerminal } + 1, total)
        if seconds != nil { return "Waiting to send \(position) of \(total)" }
        return "Redeeming \(position) of \(total)"
    }

    var interrupted: Bool {
        finished && model.tickets.contains { $0.outcome.isStopped || $0.outcome == .pending }
    }

    /// A retry must never pick up unrelated codes that arrived in the feed or were outside the original request.
    func remaining(in codes: EventsBoard.Codes) -> EventsBoard.Codes {
        let retry = Set(model.tickets.filter { $0.outcome.isStopped || $0.outcome == .pending }.map(\.code))
        let rows = codes.waiting.filter { retry.contains($0.code) }
        return EventsBoard.Codes(new: rows, redeemed: [], expired: [],
                                 newPolychromes: rows.flatMap(\.rewards).map(\.polychromes).reduce(0, +),
                                 uid: codes.uid, region: codes.region, canRedeem: codes.canRedeem)
    }

    func status(_ ticket: EventsCeremony.Ticket) -> String {
        switch ticket.outcome {
        case .pending:
            if finished { return "Not sent" }
            if ticket.code == nextCode, let seconds { return "\(seconds)s" }
            return "Queued"
        case .sending: return "Sending"
        case .accepted: return "Redeemed"
        case .alreadyUsed: return "Already used"
        case .expired: return "Expired"
        case .invalid: return "Invalid code"
        case .ineligible: return "Ineligible"
        case .rateLimited: return "On hold"
        case .captchaRequired: return "Check required"
        case .sessionExpired: return "Sign in again"
        case .failed(let error):
            switch error {
            case .offline: return "Offline"
            case .maintenance: return "Maintenance"
            default: return "Unconfirmed"
            }
        }
    }

    func state(_ ticket: EventsCeremony.Ticket) -> RowState {
        switch ticket.outcome {
        case .pending:
            if finished { return .unsent }
            return ticket.code == nextCode ? .next : .waiting
        case .sending: return .sending
        case .accepted: return .accepted
        case .alreadyUsed, .expired, .invalid, .ineligible: return .rejected
        case .rateLimited, .captchaRequired, .sessionExpired, .failed: return .stopped
        }
    }

    /// The line under the code: the rewards once HoYoLAB accepts it, and what is happening or went wrong until then.
    func detail(_ ticket: EventsCeremony.Ticket) -> String {
        switch ticket.outcome {
        case .pending:
            if finished { return "The run stopped before this code" }
            return ticket.code == nextCode ? "Sends next" : "Waiting its turn"
        case .sending: return "Waiting for HoYoLAB’s answer"
        case .accepted:
            return ticket.rewards.isEmpty ? "See in-game Mail for rewards" : EventsFormat.rewards(ticket.rewards)
        case .alreadyUsed: return "HoYoLAB says this UID used it"
        case .expired: return "HoYoLAB says it has ended"
        case .invalid: return "HoYoLAB doesn’t know this code"
        case .ineligible: return "This UID can’t use it yet"
        case .rateLimited: return "HoYoLAB asked for a moment"
        case .captchaRequired: return "HoYoLAB wants a captcha first"
        case .sessionExpired: return "Your HoYoLAB sign-in ended"
        case .failed(let error):
            // The request may have landed, so this never says the code went unused.
            switch error {
            case .offline: return "HoYoLAB couldn’t be reached"
            case .maintenance: return "HoYoLAB is down for maintenance"
            default: return "No clear answer from HoYoLAB"
            }
        }
    }

    func spokenStatus(_ ticket: EventsCeremony.Ticket) -> String {
        guard state(ticket) == .next, let seconds else { return status(ticket) }
        return "Sends in \(seconds) \(seconds == 1 ? "second" : "seconds")"
    }
}

struct CodeResultRow: View {
    let ticket: EventsCeremony.Ticket
    let receipt: CodeReceipt
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if size.publicStacks {
                code
                HStack(spacing: 6) {
                    mark
                    status
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    code.frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 6) {
                        status
                        mark
                    }
                }
            }
            detail
        }
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .animation(PublicMotion.unlessReduced(PublicMotion.light, reduceMotion), value: state)
        .accessibilityElement(children: .combine)
    }

    private var state: CodeReceipt.RowState { receipt.state(ticket) }

    private var code: some View {
        Text(ticket.code).publicText(EventsStyle.code, color: codeColor)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var status: some View {
        Text(receipt.status(ticket))
            .publicText(PublicTextStyle(13, .semibold, tabular: true), color: statusColor)
            .contentTransition(state == .next ? .numericText(countsDown: true) : .opacity)
            .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: receipt.seconds)
            .fixedSize()
            .accessibilityLabel(receipt.spokenStatus(ticket))
    }

    private var detail: some View {
        ZStack(alignment: .topLeading) {
            if !receipt.finished, !ticket.rewards.isEmpty {
                // Holds the rewards' height through the run, so an accepted code doesn't push the rows below it.
                Text(EventsFormat.rewards(ticket.rewards)).publicText(PublicType.detail)
                    .fixedSize(horizontal: false, vertical: true)
                    .hidden()
                    .accessibilityHidden(true)
            }
            Text(receipt.detail(ticket))
                .publicText(PublicType.detail, color: state == .accepted ? PublicColor.figureDim : PublicColor.detail)
                .contentTransition(.opacity)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// One ring through the run: hollow while it waits, filling until it sends, turning while it's out, then settled.
    /// Drawn over a fixed slot, so no mark moves the words or their baseline.
    private var mark: some View {
        Color.clear.frame(width: 18, height: 18)
            .overlay {
                switch state {
                case .waiting, .next, .unsent: ring
                case .sending: EventsSpinner(color: PublicColor.text)
                case .accepted: EventsCheckDot(size: 16)
                case .rejected: symbol("nosign", PublicColor.detail)
                case .stopped: symbol("exclamationmark.circle.fill", PublicColor.amber)
                }
            }
            .accessibilityHidden(true)
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(PublicColor.muted.opacity(0.4), lineWidth: 2)
            if let fraction = countdown {
                Circle().trim(from: 0, to: fraction)
                    .stroke(PublicColor.text, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.11), value: fraction)
            }
        }
        .frame(width: 13, height: 13)
    }

    /// Reduce Motion leaves the ring hollow; the seconds beside it carry the wait.
    private var countdown: Double? {
        state == .next && !reduceMotion ? receipt.fraction : nil
    }

    private func symbol(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).fixedPublicFont(.symbol(14, .semibold)).foregroundStyle(color)
    }

    private var codeColor: Color {
        switch state {
        case .next, .sending, .accepted, .stopped: PublicColor.text
        case .waiting, .unsent: PublicColor.figureDim
        case .rejected: PublicColor.detail
        }
    }

    private var statusColor: Color {
        switch state {
        case .next, .sending: PublicColor.text
        case .accepted: PublicColor.up
        case .stopped: PublicColor.amber
        case .waiting, .rejected, .unsent: PublicColor.detail
        }
    }
}
