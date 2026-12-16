import Foundation
import StationCore

nonisolated struct EventsCeremony: Equatable, Sendable {
    enum TicketOutcome: Equatable, Sendable {
        case pending
        case sending
        case accepted(at: Date)
        case alreadyUsed
        case expired
        case invalid
        case ineligible
        case rateLimited(until: Date)
        case captchaRequired
        case sessionExpired
        case failed(HoYoLABError)

        var isAccepted: Bool {
            if case .accepted = self { true } else { false }
        }

        var isSkipped: Bool {
            switch self {
            case .alreadyUsed, .expired, .invalid, .ineligible: true
            default: false
            }
        }

        var isStopped: Bool {
            switch self {
            case .rateLimited, .captchaRequired, .sessionExpired, .failed: true
            default: false
            }
        }

        var isTerminal: Bool {
            isAccepted || isSkipped || isStopped
        }
    }

    struct Ticket: Equatable, Identifiable, Sendable {
        var id: String { code }
        let index: Int
        let kicker: String
        let code: String
        let rewards: [PublicReward]
        let polychromes: Int
        var outcome: TicketOutcome

        var indexLabel: String {
            String(format: "%02d", index)
        }
    }

    enum BulbState: Equatable, Sendable {
        case lit
        case arming
        case skipped
        case unlit
    }

    struct BonusItem: Equatable, Identifiable, Sendable {
        var id: String { name }
        let name: String
        let count: Int?
    }

    struct ConveyorState: Equatable, Sendable {
        enum Subphase: Equatable, Sendable {
            case sending
            case stamped
            case cooldown(remaining: TimeInterval, total: TimeInterval)
            case payoff
        }

        var tickets: [Ticket]
        var currentIndex: Int
        var subphase: Subphase

        var currentTicket: Ticket? {
            tickets.indices.contains(currentIndex) ? tickets[currentIndex] : nil
        }

        var previousTicket: Ticket? {
            let index = currentIndex - 1
            return tickets.indices.contains(index) ? tickets[index] : nil
        }

        var nextTicket: Ticket? {
            let index = currentIndex + 1
            return tickets.indices.contains(index) ? tickets[index] : nil
        }

        var redeemedPolychromes: Int {
            tickets.filter { $0.outcome.isAccepted }.map(\.polychromes).reduce(0, +)
        }

        var eligibleTotalPolychromes: Int {
            tickets.filter { !$0.outcome.isSkipped }.map(\.polychromes).reduce(0, +)
        }

        var acceptedCount: Int {
            tickets.count { $0.outcome.isAccepted }
        }

        var processedCount: Int {
            tickets.count { $0.outcome.isTerminal }
        }

        var hasAnyAccepted: Bool {
            acceptedCount > 0
        }

        var bulbStates: [BulbState] {
            tickets.enumerated().map { offset, ticket in
                if ticket.outcome.isAccepted { return .lit }
                if ticket.outcome.isSkipped { return .skipped }
                if offset == currentIndex {
                    switch subphase {
                    case .sending, .cooldown: return .arming
                    case .stamped, .payoff: return .unlit
                    }
                }
                return .unlit
            }
        }

        var isWaitingCooldown: Bool {
            if case .cooldown = subphase { true } else { false }
        }

        var cooldownProgress: Double {
            guard case .cooldown(let remaining, let total) = subphase, total > 0 else { return 1 }
            return min(max(remaining / total, 0), 1)
        }

        var isAlreadyUsedOrExpired: Bool {
            guard case .stamped = subphase, let outcome = currentTicket?.outcome else { return false }
            return outcome.isSkipped
        }
    }

    struct AfterglowState: Equatable, Sendable {
        let runID: UUID
        let tickets: [Ticket]
        let totalPolychromes: Int
        let bonusItems: [BonusItem]
        var addedToPlanner: Bool
        var addedPolychromes: Int?
        let completedAt: Date

        var pullsEquivalent: Double {
            Double(totalPolychromes) / Double(PullWallet.polychromesPerPull)
        }

        var formattedPulls: String {
            let rounded = (pullsEquivalent * 10).rounded() / 10
            return rounded.formatted(.number.precision(.fractionLength(1)).locale(EventsFormat.locale))
        }
    }

    enum Stage: Equatable, Sendable {
        case sealed
        case breakingSeal
        case conveyor(ConveyorState)
        case afterglow(AfterglowState)
        case halted(ConveyorState)
    }

    let runID: UUID
    var stage: Stage
    var tickets: [Ticket]

    static let defaultCooldown: TimeInterval = HoYoLABPublicClient.redemptionCooldown + 0.5

    /// A retry replaces the receipt it came from. Rewards that receipt earned but never added to Plan move onto the new
    /// one, already accepted, so they are credited once and never sent again.
    static func begin(codes: [EventsBoard.Code], version: String?, continuing previous: EventsCeremony? = nil,
                      runID: UUID = UUID()) -> EventsCeremony {
        let unsaved = previous?.unsavedTickets ?? []
        let earned = Set(unsaved.map(\.code))
        let source = version.map { "v\($0) SPECIAL PROGRAM" } ?? "REDEMPTION CODE"
        let tickets = codes.filter { !earned.contains($0.code) }.enumerated().map { offset, entry in
            let number = (unsaved.last?.index ?? 0) + offset + 1
            let kicker = "\(String(format: "%02d", number)) · \(source)"
            let polychromes = entry.rewards.map(\.polychromes).reduce(0, +)
            return Ticket(index: number, kicker: kicker, code: entry.code, rewards: entry.rewards,
                          polychromes: polychromes, outcome: .pending)
        }
        return EventsCeremony(runID: runID, stage: .sealed, tickets: unsaved + tickets)
    }

    private var unsavedTickets: [Ticket] {
        guard case .afterglow(let afterglow) = stage, !afterglow.addedToPlanner else { return [] }
        return afterglow.tickets
    }

    static func estimatedSeconds(for count: Int) -> Int {
        guard count > 0 else { return 0 }
        if count == 1 { return 1 }
        return Int((Double(count - 1) * defaultCooldown).rounded())
    }

    static func bonusItemCount(in codes: [EventsBoard.Code]) -> Int {
        let nonPoly = codes.flatMap(\.rewards).filter { $0.polychromes == 0 }
        return Set(nonPoly.map(\.name)).count
    }

    static func aggregateBonusItems(from tickets: [Ticket]) -> [BonusItem] {
        var totals: [String: Int?] = [:]
        var order: [String] = []
        for ticket in tickets where ticket.outcome.isAccepted {
            for reward in ticket.rewards where reward.polychromes == 0 {
                if totals[reward.name] == nil {
                    order.append(reward.name)
                    totals[reward.name] = reward.count
                } else if let existing = totals[reward.name] ?? nil, let count = reward.count {
                    totals[reward.name] = existing + count
                } else {
                    totals[reward.name] = nil
                }
            }
        }
        return order.map { name in
            let count = totals[name] ?? nil
            let label = count == 1 ? name : Self.pluralizeItem(name)
            return BonusItem(name: label, count: count)
        }
    }

    static func outcome(from phase: CodeRedemption.Phase, at now: Date) -> TicketOutcome {
        switch phase {
        case .redeemed: .accepted(at: now)
        case .alreadyRedeemed: .alreadyUsed
        case .expired: .expired
        case .invalid: .invalid
        case .ineligible: .ineligible
        case .rateLimited(let until): .rateLimited(until: until)
        case .captchaRequired: .captchaRequired
        case .sessionExpired: .sessionExpired
        case .failed(let error): .failed(error)
        case .redeeming: .sending
        case .ready, .unlinkedCopyOnly: .pending
        }
    }

    static func applyWalletAddition(wallet: PullWallet?, amount: Int) -> PullWallet {
        let base = wallet ?? .empty
        guard amount > 0 else { return base }
        return base.adding(polychromes: amount, encryptedMasterTapes: 0) ?? base
    }

    mutating func breakSeal() {
        guard case .sealed = stage, !tickets.isEmpty else { return }
        stage = .breakingSeal
    }

    mutating func startSending(index: Int) {
        guard tickets.indices.contains(index) else { return }
        tickets[index].outcome = .sending
        stage = .conveyor(ConveyorState(tickets: tickets, currentIndex: index, subphase: .sending))
    }

    mutating func recordAnswer(index: Int, phase: CodeRedemption.Phase, at now: Date) {
        guard tickets.indices.contains(index) else { return }
        tickets[index].outcome = Self.outcome(from: phase, at: now)
        stage = .conveyor(ConveyorState(tickets: tickets, currentIndex: index, subphase: .stamped))
    }

    mutating func beginCooldown(nextIndex: Int, duration: TimeInterval = defaultCooldown) {
        guard tickets.indices.contains(nextIndex) else { return }
        stage = .conveyor(ConveyorState(tickets: tickets, currentIndex: nextIndex,
                                        subphase: .cooldown(remaining: duration, total: duration)))
    }

    mutating func updateCooldown(remaining: TimeInterval) {
        guard case .conveyor(var conveyor) = stage,
              case .cooldown(_, let total) = conveyor.subphase else { return }
        conveyor.subphase = .cooldown(remaining: max(0, remaining), total: total)
        stage = .conveyor(conveyor)
    }

    mutating func enterPayoff() {
        guard !tickets.isEmpty else { return }
        let lastIndex = tickets.count - 1
        stage = .conveyor(ConveyorState(tickets: tickets, currentIndex: lastIndex, subphase: .payoff))
    }

    @discardableResult
    mutating func finish(at now: Date) -> Bool {
        let accepted = tickets.filter { $0.outcome.isAccepted }
        guard !accepted.isEmpty else {
            let last = max(0, tickets.count - 1)
            stage = .halted(ConveyorState(tickets: tickets, currentIndex: last, subphase: .stamped))
            return false
        }
        let total = accepted.map(\.polychromes).reduce(0, +)
        let bonus = Self.aggregateBonusItems(from: accepted)
        stage = .afterglow(AfterglowState(runID: runID, tickets: accepted, totalPolychromes: total,
                                          bonusItems: bonus, addedToPlanner: false, addedPolychromes: nil,
                                          completedAt: now))
        return true
    }

    @discardableResult
    mutating func markAddedToPlanner() -> Int? {
        guard case .afterglow(var afterglow) = stage,
              !afterglow.addedToPlanner,
              afterglow.totalPolychromes > 0 else { return nil }
        afterglow.addedToPlanner = true
        afterglow.addedPolychromes = afterglow.totalPolychromes
        stage = .afterglow(afterglow)
        return afterglow.totalPolychromes
    }

    private static func pluralizeItem(_ name: String) -> String {
        if name.hasSuffix("y"), !name.hasSuffix("ey") {
            return name.dropLast() + "ies"
        }
        return name.hasSuffix("s") ? name : name + "s"
    }
}

#if DEBUG
nonisolated enum EventsCeremonyDebugStage: String, CaseIterable, Sendable {
    case sealed
    case stage2First = "stage2-1"
    case stage2Cooldown = "stage2-cooldown"
    case stage2Final = "stage2-3"
    case stage2Used = "stage2-used"
    case interrupted
    case afterglow

    func ceremony(codes: [EventsBoard.Code], version: String?, now: Date) -> EventsCeremony {
        var model = EventsCeremony.begin(codes: codes, version: version)
        guard !model.tickets.isEmpty else { return model }
        switch self {
        case .sealed:
            return model
        case .stage2First:
            model.recordAnswer(index: 0, phase: .redeemed, at: now)
            return model
        case .stage2Cooldown:
            model.recordAnswer(index: 0, phase: .redeemed, at: now)
            if model.tickets.count > 1 {
                model.beginCooldown(nextIndex: 1, duration: EventsCeremony.defaultCooldown)
                model.updateCooldown(remaining: 3.2)
            }
            return model
        case .stage2Final:
            for index in model.tickets.indices {
                model.recordAnswer(index: index, phase: .redeemed, at: now)
            }
            model.enterPayoff()
            return model
        case .stage2Used:
            model.recordAnswer(index: 0, phase: .redeemed, at: now)
            if model.tickets.count > 1 {
                model.recordAnswer(index: 1, phase: .alreadyRedeemed, at: now)
            }
            return model
        case .interrupted:
            model.recordAnswer(index: 0, phase: .redeemed, at: now)
            if model.tickets.count > 1 {
                model.recordAnswer(index: 1, phase: .failed(.offline), at: now)
            }
            model.finish(at: now)
            return model
        case .afterglow:
            for index in model.tickets.indices {
                model.recordAnswer(index: index, phase: .redeemed, at: now)
            }
            model.finish(at: now)
            return model
        }
    }
}
#endif
