import Foundation
import StationCore

/// Keeps incomplete number-pad input out of the planner until the user saves.
nonisolated struct PullsWalletDraft: Equatable, Sendable {
    private let original: PullWallet?
    private let originalCashback: Bool
    private let originalProfile: PullCashbackProfile
    var polychromes: String
    var encrypted: String
    var master: String
    var boopons: String
    var signal: String
    var manualTotal: String?
    var cashback: Bool
    var profile: PullCashbackProfile

    init(_ planner: PullPlanner) {
        original = planner.wallet
        let wallet = original ?? .empty
        polychromes = Self.text(wallet.polychromes)
        encrypted = Self.text(wallet.encryptedMasterTapes)
        master = Self.text(wallet.masterTapes)
        boopons = Self.text(wallet.boopons)
        signal = Self.text(wallet.residualSignal)
        originalCashback = planner.cashbackEnabled
        cashback = planner.cashbackEnabled
        originalProfile = planner.cashbackProfile
        profile = planner.cashbackProfile
    }

    private static func text(_ count: Int) -> String { count == 0 ? "" : String(count) }

    private static func count(_ text: String) -> Int? {
        guard !text.isEmpty else { return 0 }
        guard text.allSatisfy(\.isNumber) else { return nil }
        return Int(text)
    }

    // The solver's refund distribution allocates one bin per starting tape.
    static let signalLimit = 999_999
    var validSignal: Bool {
        guard let count = Self.count(signal) else { return false }
        return count <= Self.signalLimit || count == original?.residualSignal
    }

    var wallet: PullWallet? {
        guard let poly = Self.count(polychromes), let tapes = Self.count(encrypted),
              let standard = Self.count(master), let bangboo = Self.count(boopons),
              let residual = Self.count(signal), validSignal else { return nil }

        let resources = PullWallet(polychromes: poly, encryptedMasterTapes: tapes, masterTapes: standard,
                                   boopons: bangboo, residualSignal: residual)
        guard let manualTotal else { return resources }
        guard let total = Self.count(manualTotal) else { return nil }
        if total == resources?.limitedPulls { return resources }

        // Match the planner's spending order and keep the Polychrome remainder.
        let rate = PullWallet.polychromesPerPull
        let fromPoly = min(poly / rate, total)
        return PullWallet(polychromes: fromPoly * rate + poly % rate, encryptedMasterTapes: total - fromPoly,
                          masterTapes: standard, boopons: bangboo, residualSignal: residual)
    }

    var manualText: String {
        get { manualTotal ?? "" }
        set { if manual { manualTotal = newValue } }
    }

    var manual: Bool {
        get { manualTotal != nil }
        set {
            guard newValue != manual, let wallet else { return }
            if newValue {
                manualTotal = Self.text(wallet.limitedPulls)
            } else {
                polychromes = Self.text(wallet.polychromes)
                encrypted = Self.text(wallet.encryptedMasterTapes)
                manualTotal = nil
            }
        }
    }

    var isDirty: Bool {
        wallet != (original ?? .empty) || cashback != originalCashback || profile != originalProfile
    }

    @MainActor func save(to station: PublicStation) async -> Bool {
        guard let wallet else { return false }
        // A settings-only edit must not move the forecast's cutoff for already claimed rewards.
        let setBalance = wallet != (original ?? .empty) || (original == nil && !isDirty)
        return await station.updatePlanner { planner, now in
            if setBalance {
                planner.setWallet(wallet, at: now)
            }
            planner.setCashback(enabled: cashback, profile: profile)
        }
    }
}
