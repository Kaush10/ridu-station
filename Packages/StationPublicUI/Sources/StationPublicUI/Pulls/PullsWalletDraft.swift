import Foundation
import StationCore

/// Keeps incomplete number-pad input out of the planner until the user saves.
nonisolated struct PullsWalletDraft: Equatable, Sendable {
    private let original: PullWallet?
    private let originalCashback: Bool
    private let originalProfile: PullCashbackProfile
    private let originalIncome: PatchIncomeCalculator.Plan
    private let originalHorizon: GameDay?
    private let planID: UUID?
    var income: PatchIncomeCalculator.Plan
    var horizon: GameDay?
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
        originalIncome = planner.income
        income = planner.income
        originalHorizon = planner.effectiveHorizon
        horizon = planner.effectiveHorizon
        planID = planner.activePlanID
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
            || horizon != originalHorizon || income != originalIncome
    }

    // Preview and commit must agree on which of today's claims the wallet already includes.
    private func apply(_ wallet: PullWallet, to planner: inout PullPlanner, at now: Date) {
        if wallet != (original ?? .empty) || (original == nil && !isDirty) {
            planner.setWallet(wallet, at: now)
        }
        if cashback != originalCashback || profile != originalProfile {
            planner.setCashback(enabled: cashback, profile: profile)
        }
        if income != originalIncome { planner.income = income }
        if horizon != originalHorizon {
            if let planID {
                planner.setHorizonOverride(horizon, for: planID, at: now)
            } else {
                planner.horizon = horizon
            }
        }
    }

    @MainActor func preview(in inputs: PublicInputs) -> PullsBudgetPreview {
        var copy = inputs
        if isDirty, let wallet {
            copy.archive.plans.update(for: inputs.uid) { apply(wallet, to: &$0, at: inputs.now) }
        }
        return PullsBudgetPreview(copy)
    }

    private func started(from planner: PullPlanner) -> Bool {
        planner.wallet == original && planner.cashbackEnabled == originalCashback
            && planner.cashbackProfile == originalProfile && planner.income == originalIncome
            && planner.activePlanID == planID && planner.effectiveHorizon == originalHorizon
    }

    /// Saves only over the values this draft opened with. An archive that opens late or another save can replace them.
    @MainActor func save(to station: PublicStation, for uid: GameUID?) async -> Bool {
        guard let wallet else { return false }
        let now = station.now()
        return await station.write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            guard archive.profiles.selectedUID == uid else { throw .pullAccountChanged }
            try archive.plans.update(for: uid) { (planner: inout PullPlanner) throws(PublicArchiveError) in
                guard started(from: planner) else { throw .pullPityReviewChanged }
                apply(wallet, to: &planner, at: now)
            }
        }
    }
}

struct PullsBudgetPreview {
    let context: PullsContext
    let budget: PullsForecast.Budget

    init(_ inputs: PublicInputs) {
        context = PullsContext(inputs, engine: GachaProbabilityEngine())
        budget = PullsForecast.Budget(context)
    }

    var simulation: PullsBoard.Simulation {
        PullsBoard.Simulation(planner: context.planner, currentBudget: context.walletNow,
                              projectedBudget: budget.byHorizon)
    }

    var horizonLabel: String {
        budget.horizon == budget.today ? "Today" : context.format.day(budget.horizon)
    }
}
