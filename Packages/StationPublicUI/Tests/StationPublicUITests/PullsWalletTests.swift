import StationCore
import SwiftUI
import Testing
@testable import StationPublicUI

@MainActor
struct PullsWalletTests {
    @Test func manualChangesKeepTheRemainderAndConsumeTapesFirst() throws {
        let wallet = try #require(PullWallet(polychromes: 339, encryptedMasterTapes: 3, masterTapes: 7,
                                             boopons: 12, residualSignal: 43))
        var draft = PullsWalletDraft(PullPlanner(wallet: wallet))
        draft.manual = true
        #expect(draft.manualTotal == "5")
        #expect(!draft.isDirty)
        draft.manualTotal = "4"
        #expect(draft.wallet?.polychromes == 339)
        #expect(draft.wallet?.encryptedMasterTapes == 2)
        draft.manualTotal = "1"
        #expect(draft.wallet?.polychromes == 179)
        #expect(draft.wallet?.encryptedMasterTapes == 0)
        draft.manualTotal = "10"
        draft.manual = false
        #expect(draft.wallet == PullWallet(polychromes: 339, encryptedMasterTapes: 8, masterTapes: 7,
                                           boopons: 12, residualSignal: 43))
        #expect(draft.encrypted == "8")
    }

    @Test func outgoingManualFieldCannotReopenManualMode() {
        var draft = PullsWalletDraft(PullPlanner())
        draft.manual = true
        draft.manualText = "84"
        draft.manual = false
        #expect(draft.manualText.isEmpty)
        draft.manualText = ""
        #expect(!draft.manual)
        #expect(draft.wallet?.limitedPulls == 84)
    }

    @Test func switchingModesPreservesASaturatedWallet() throws {
        let wallet = try #require(PullWallet(polychromes: .max, encryptedMasterTapes: .max))
        var draft = PullsWalletDraft(PullPlanner(wallet: wallet))
        draft.manual = true
        #expect(draft.wallet == wallet)
        draft.manual = false
        #expect(draft.wallet == wallet)
    }

    @Test func invalidBalancesNeverReplaceASavedWallet() async throws {
        let station = try await openScene(.pulls)
        let planner = station.pullsBoard().simulation.planner
        var draft = PullsWalletDraft(planner)
        draft.polychromes = "-1"
        #expect(draft.wallet == nil)
        draft.polychromes = String(Int.max) + "0"
        #expect(draft.wallet == nil)
        draft.polychromes = ""
        #expect(draft.wallet?.polychromes == 0)
        draft.signal = String(PullsWalletDraft.signalLimit + 1)
        #expect(await draft.save(to: station) == false)
        #expect(station.pullsBoard().simulation.planner == planner)
    }

    @Test func walletSaveAndCashbackSettingsReachThePlannerTogether() async throws {
        let station = try await openScene(.pulls)
        var draft = PullsWalletDraft(station.pullsBoard().simulation.planner)
        draft.polychromes = "159"
        draft.encrypted = "6"
        draft.master = "44"
        draft.boopons = "12"
        draft.signal = "42"
        draft.cashback = true
        draft.profile = .custom(m6ARankShare: 0.75)
        #expect(await draft.save(to: station))
        let board = station.pullsBoard()
        let planner = board.simulation.planner
        #expect(board.wallet.now == 6)
        #expect(planner.wallet == PullWallet(polychromes: 159, encryptedMasterTapes: 6, masterTapes: 44,
                                             boopons: 12, residualSignal: 42))
        #expect(planner.cashbackProfile.m6ARankShare == 0.75)
        #expect(planner.cashbackEnabled)
        var reopened = PullsWalletDraft(planner)
        reopened.polychromes = "160"
        reopened.cashback = false
        #expect(await reopened.save(to: station))
        let updated = station.pullsBoard().simulation.planner
        #expect(updated.wallet?.limitedPulls == 7)
        #expect(updated.wallet?.residualSignal == 42)
        #expect(!updated.cashbackEnabled)
    }

    @Test func changingCashbackAloneDoesNotAdvanceTheForecastCutoff() async throws {
        let station = try await openScene(.pulls)
        let before = station.pullsBoard().simulation.planner
        var draft = PullsWalletDraft(before)
        draft.cashback.toggle()
        #expect(await draft.save(to: station))
        let after = station.pullsBoard().simulation.planner
        #expect(after.cashbackEnabled != before.cashbackEnabled)
        #expect(after.walletSetAt == before.walletSetAt)
        #expect(after.wallet == before.wallet)
    }

    @Test func draftForecastUsesNewBalancesAndClaimsWithoutWritingToTheArchive() async throws {
        let station = try await openScene(.pulls)
        let saved = station.pullsBoard().simulation
        var draft = PullsWalletDraft(saved.planner)
        draft.manual = true
        draft.manualText = "85"
        draft.income = .passAndCityFund
        draft.cashback.toggle()
        draft.horizon = day("2026-12-25")

        let preview = draft.preview(in: station.inputs)
        #expect(preview.context.input.claimed.contains(.dailies))
        #expect(preview.simulation.currentBudget == 85)
        #expect(preview.simulation.projectedBudget > 85)
        #expect(preview.simulation.planner.cashbackEnabled == draft.cashback)
        #expect(preview.budget.projection?.plan == .passAndCityFund)
        #expect(preview.budget.horizon == draft.horizon)
        #expect(station.pullsBoard().simulation == saved)

        #expect(await draft.save(to: station))
        let committed = station.pullsBoard().simulation
        #expect(committed.currentBudget == preview.simulation.currentBudget)
        #expect(committed.projectedBudget == preview.simulation.projectedBudget)
        #expect(committed.planner.wallet == draft.wallet)
        #expect(committed.planner.effectiveHorizon == draft.horizon)
        #expect(committed.planner.income == draft.income)
    }

    @Test func changingOnlyForecastKeepsCutoffAndTargetsTheActivePlan() async throws {
        let station = try await openScene(.pulls)
        let board = station.pullsBoard()
        let original = board.simulation.planner
        var draft = PullsWalletDraft(original)
        draft.horizon = board.farming.today
        draft.income = .interKnotPass
        #expect(draft.isDirty)
        let preview = draft.preview(in: station.inputs)
        #expect(preview.simulation.currentBudget == preview.simulation.projectedBudget)
        #expect(preview.budget.projection == nil)
        #expect(preview.horizonLabel == "Today")
        #expect(await draft.save(to: station))
        let saved = station.pullsBoard().simulation.planner
        #expect(saved.activePlan?.horizonOverride == board.farming.today)
        #expect(saved.horizon == original.horizon)
        #expect(saved.walletSetAt == original.walletSetAt)
        #expect(saved.wallet == original.wallet)
        #expect(saved.income == .interKnotPass)
    }

    @Test func forecastWithoutAPlanKeepsTheWalletUnset() async throws {
        let station = try await openScene(.pullsColdStart)
        let board = station.pullsBoard()
        var draft = PullsWalletDraft(board.simulation.planner)
        draft.horizon = board.farming.today.adding(days: 7)
        #expect(await draft.save(to: station))
        let planner = station.pullsBoard().simulation.planner
        #expect(planner.horizon == draft.horizon)
        #expect(planner.activePlan == nil)
        #expect(planner.wallet == nil)
        #expect(planner.walletSetAt == nil)
    }

    @Test func walletFieldsFitCompactWidth() async throws {
        let station = try await openScene(.pulls)
        let draft = PullsWalletDraft(station.pullsBoard().simulation.planner)
        let fields = PullsWalletFields(draft: .constant(draft), horizon: "Dec 31")
        let renderer = ImageRenderer(content: fields.environment(station).dynamicTypeSize(.large))
        renderer.proposedSize = ProposedViewSize(width: 288, height: nil)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        #expect(image.width == 576)
    }
}
