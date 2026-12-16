import Foundation
import StationCore

/// What the codes drawer holds, at a glance: the codes still to claim, then what the last ones paid.
nonisolated struct TodayCodesCard: Hashable {
    enum Status: Hashable {
        case ready
        case copy
        case redeeming
        case paused
        case retry
        case signIn
        case done(redeemed: Int)
        case partial(redeemed: Int, left: Int)
    }

    let count: Int
    let polychromes: Int
    let status: Status
    /// The drawer opens on a finished run's receipt, where its reward can still be saved.
    private(set) var hasReceipt = false

    /// Avoids scanning the code catalog when no new codes are active and no in-session redemptions are tracked.
    @MainActor static func resolve(board: TodayBoard, inputs: PublicInputs, running: Bool = false) -> Self? {
        guard board.activeNow.codes != nil || !inputs.redemptions.isEmpty else { return nil }
        return Self(EventsBoard.codes(inputs).includingManualRetries(in: inputs), running: running)
    }

    /// The station's run, then its receipt until the player clears it. The drawer shows both ahead of the catalog, and
    /// they can cover a code the catalog never listed. A run updates its ceremony ten times a second, so this reads the
    /// ceremony only once the run ends.
    @MainActor init?(runOn station: PublicStation) {
        let queue = station.redeemQueue
        guard !queue.isRunning else {
            let sending = Set(queue.waiting.map(\.rawValue))
            guard !sending.isEmpty else { return nil }
            count = sending.count
            polychromes = EventsBoard.codes(station.inputs).new.filter { sending.contains($0.code) }
                .flatMap(\.rewards).map(\.polychromes).reduce(0, +)
            status = .redeeming
            return
        }
        guard let receipt = queue.ceremony.map({ CodeReceipt($0) }), receipt.finished else { return nil }
        let left = receipt.model.tickets.filter { !$0.outcome.isAccepted && !$0.outcome.isSkipped }
        hasReceipt = true
        if receipt.accepted > 0 || left.isEmpty {
            count = receipt.model.tickets.count
            polychromes = receipt.amount
            status = left.isEmpty ? .done(redeemed: receipt.accepted)
                                  : .partial(redeemed: receipt.accepted, left: left.count)
        } else {
            count = left.count
            polychromes = left.map(\.polychromes).reduce(0, +)
            status = switch left.first(where: { $0.outcome.isStopped })?.outcome {
            case .sessionExpired: .signIn
            case .rateLimited(let until): until > station.inputs.now ? .paused : .ready
            default: .retry
            }
        }
    }

    /// `running` covers the cooldown between two codes, when no single code says it is being sent.
    init?(_ codes: EventsBoard.Codes, running: Bool = false) {
        let entries = codes.new.compactMap { code -> (phase: CodeRedemption.Phase, polychromes: Int)? in
            guard case .new(let redemption) = code.status else { return nil }
            return (redemption.phase, code.rewards.map(\.polychromes).reduce(0, +))
        }
        guard !entries.isEmpty else { return nil }
        let waiting = entries.filter { !$0.phase.isSettled }
        guard !waiting.isEmpty else {
            let redeemed = entries.filter { $0.phase == .redeemed }
            count = entries.count
            polychromes = redeemed.map(\.polychromes).reduce(0, +)
            status = .done(redeemed: redeemed.count)
            return
        }
        count = waiting.count
        polychromes = waiting.map(\.polychromes).reduce(0, +)
        let phases = waiting.map(\.phase)
        status = if running || phases.contains(.redeeming) {
            .redeeming
        } else if phases.contains(.sessionExpired) {
            .signIn
        } else if !codes.canRedeem {
            .copy
        } else if phases.contains(where: \.isFailure) {
            .retry
        } else if phases.allSatisfy(\.isPaused) {
            .paused
        } else {
            .ready
        }
    }

    var title: String {
        switch status {
        case .done(redeemed: 0): count == 1 ? "code checked" : "codes checked"
        case .done(let redeemed), .partial(let redeemed, _): redeemed == 1 ? "code redeemed" : "codes redeemed"
        default: count == 1 ? "new code" : "new codes"
        }
    }

    /// The codes the title counts. A finished run counts only the ones that paid, if any did.
    var titleCount: Int {
        switch status {
        case .done(let redeemed) where redeemed > 0: redeemed
        case .partial(let redeemed, _): redeemed
        default: count
        }
    }

    var detail: String {
        switch status {
        case .ready: "Ready to redeem"
        case .copy: "Ready to copy"
        case .redeeming: "Redeeming"
        case .paused: "Paused by HoYoLAB"
        case .retry: "Didn't go through"
        case .signIn: "Sign in to redeem"
        case .done(redeemed: 0): "Nothing new to claim"
        case .done: "Check in-game Mail"
        case .partial(_, let left): left == 1 ? "1 code left" : "\(left) codes left"
        }
    }
}

nonisolated private extension CodeRedemption.Phase {
    var isSettled: Bool {
        switch self {
        case .redeemed, .alreadyRedeemed, .expired, .invalid, .ineligible: true
        default: false
        }
    }

    var isFailure: Bool {
        switch self {
        case .captchaRequired, .failed: true
        default: false
        }
    }

    var isPaused: Bool {
        if case .rateLimited = self { true } else { false }
    }
}
