import StationCore
import StationDesignKit
import SwiftUI

struct CodeReceipt {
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
        if !finished { return countsCodes ? "Redeemed so far" : "In-game Mail" }
        if accepted == 0 { return "Redeemed this time" }
        return countsCodes ? "Redeemed" : "Check in-game Mail"
    }

    var interrupted: Bool { model.tickets.contains { $0.outcome.isStopped } }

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
            default: return "Failed"
            }
        }
    }
}

struct CodeResultRow: View {
    let ticket: EventsCeremony.Ticket
    let receipt: CodeReceipt
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let layout = size.publicStacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                      : AnyLayout(HStackLayout(spacing: 8))
        layout {
            VStack(alignment: .leading, spacing: 3) {
                Text(ticket.code).publicText(EventsStyle.code)
                    .fixedSize(horizontal: false, vertical: true)
                if !ticket.rewards.isEmpty {
                    Text(EventsFormat.rewards(ticket.rewards)).publicText(PublicType.detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 5) {
                if ticket.code == receipt.nextCode, let fraction = receipt.fraction {
                    ZStack {
                        Circle().stroke(PublicColor.muted.opacity(0.25), lineWidth: 2)
                        Circle().trim(from: 0, to: fraction)
                            .stroke(PublicColor.text, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(reduceMotion ? nil : .linear(duration: 0.11), value: fraction)
                    }
                    .frame(width: 16, height: 16)
                } else if ticket.outcome == .sending {
                    ProgressView().controlSize(.small)
                } else if ticket.outcome.isAccepted {
                    Image(systemName: "checkmark").fixedPublicFont(.symbol(12, .bold))
                        .foregroundStyle(PublicColor.up)
                }
                Text(receipt.status(ticket))
                    .publicText(PublicTextStyle(13, .semibold, tabular: true), color: color)
                    .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                    .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: receipt.seconds)
            }
            .fixedSize()
        }
        .padding(.vertical, 9)
        .frame(minHeight: 64, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        if ticket.outcome.isAccepted { return PublicColor.up }
        if ticket.outcome.isStopped { return PublicColor.amber }
        return ticket.code == receipt.nextCode || ticket.outcome == .sending ? PublicColor.text : PublicColor.detail
    }
}
