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
    }

    let count: Int
    let polychromes: Int
    let status: Status

    /// Avoids scanning the code catalog when no new codes are active and no in-session redemptions are tracked.
    @MainActor static func resolve(board: TodayBoard, inputs: PublicInputs, running: Bool = false) -> Self? {
        guard board.activeNow.codes != nil || !inputs.redemptions.isEmpty else { return nil }
        return Self(EventsBoard.codes(inputs), running: running)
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
        case .done(let redeemed): redeemed == 1 ? "code redeemed" : "codes redeemed"
        default: count == 1 ? "new code" : "new codes"
        }
    }

    /// The codes the title counts. A finished run counts only the ones that paid, if any did.
    var titleCount: Int {
        if case .done(let redeemed) = status, redeemed > 0 { redeemed } else { count }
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
