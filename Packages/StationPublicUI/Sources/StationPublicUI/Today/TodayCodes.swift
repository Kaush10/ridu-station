import Foundation
import StationCore

nonisolated struct TodayCodesCard: Hashable {
    enum Key: Hashable {
        case redeem
        case copy
        case redeeming
        case wait(until: Date)
        case retry
        case signIn
        case done(redeemed: Int)
    }

    enum Outcome: Hashable {
        case none, success, warning, error
    }

    let count: Int
    let polychromes: Int
    let key: Key
    let outcome: Outcome
    let sendable: [CodeRedemption.Code]
    let codes: [String]

    /// Avoids scanning the code catalog when no new codes are active and no in-session redemptions are tracked.
    @MainActor static func resolve(board: TodayBoard, inputs: PublicInputs) -> Self? {
        guard board.activeNow.codes != nil || !inputs.redemptions.isEmpty else { return nil }
        return Self(EventsBoard.codes(inputs))
    }

    init?(_ codes: EventsBoard.Codes) {
        let redemptions = codes.new.compactMap { code -> (CodeRedemption.Code, CodeRedemption)? in
            guard case .new(let redemption) = code.status, let raw = CodeRedemption.Code(rawValue: code.code) else {
                return nil
            }
            return (raw, redemption)
        }
        guard !redemptions.isEmpty else { return nil }
        count = redemptions.count
        polychromes = codes.newPolychromes
        let phases = redemptions.map(\.1.phase)
        sendable = redemptions.filter(\.1.canSend).map(\.0)
        self.codes = redemptions.map(\.0.rawValue)

        let waits = phases.compactMap { phase -> Date? in
            if case .rateLimited(let until) = phase { until } else { nil }
        }
        let settled = phases.allSatisfy(\.isSettled)
        let redeemed = phases.count { $0 == .redeemed || $0 == .alreadyRedeemed }
        let failed = phases.contains { $0 == .captchaRequired || $0 == .sessionExpired || $0.isFailure }

        if phases.contains(.redeeming) {
            key = .redeeming
        } else if phases.contains(.sessionExpired) {
            key = .signIn
        } else if !codes.canRedeem {
            key = .copy
        } else if !sendable.isEmpty {
            key = failed ? .retry : .redeem
        } else if let until = waits.max() {
            key = .wait(until: until)
        } else if settled {
            key = .done(redeemed: redeemed)
        } else {
            key = .redeem
        }

        outcome = if phases.contains(.redeeming) || phases.allSatisfy({ $0 == .ready || $0 == .unlinkedCopyOnly }) {
            .none
        } else if failed {
            .error
        } else if !waits.isEmpty || (settled && !phases.contains(.redeemed)) {
            .warning
        } else if settled {
            .success
        } else {
            .none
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
        if case .failed = self { true } else { false }
    }
}
