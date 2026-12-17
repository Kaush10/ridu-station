#if RIDU_PAID_PASS && os(iOS)
import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct StationIconStoreTests {
    private let orbit = "com.kaush.ridustation.icons.orbit"
    private let fauna = "com.kaush.ridustation.icons.fauna"
    private let supporter = "com.kaush.ridustation.icons.supporter"
    private let original = "com.kaush.ridustation.icons"
    private let purchase = Date(timeIntervalSince1970: 100)
    private let refund = Date(timeIntervalSince1970: 200)
    private let everyPack = Set(StationIconPack.allCases)

    @Test func onlyCollectionsAndPassesAreSold() {
        #expect(Set(StationIconOffer.allCases.map(\.productID)) == Set(StationCraft.products))
        #expect(Set(StationIconOffer.offered) == [.collection(.icons), .collection(.frames), .collection(.skins),
                                                   .collection(.finishes), .pass, .upgrade])
    }

    // MARK: Ceremony Lab scripts

    #if DEBUG
    private let wake = StationIcon(id: "Station01", name: "Wake", light: 0, dark: 0)
    private let alleyCat = StationIcon(id: "Station04", name: "Alley Cat", light: 0, dark: 0)

    @Test func cardExportsKeepStandardFreeAndVerifyTheFinishAtTransferTime() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let board = try #require(StoreCard.build(station.inputs, agentID: nil))
        let locked = StationIconStore(ceremonyLab: CeremonyLabIconState.buy.script)
        let owner = StationIconStore(ceremonyLab: CeremonyLabIconState.unlocked.script)
        for skin in StoreCard.Skin.allCases {
            let card = StoreCard(board: board, skin: skin)
            let free = await card.export(using: locked).render()
            #expect((free != nil) == (skin == .standard))
            let image = try #require(await card.export(using: owner).render())
            #expect(image.width == 1092 && image.height == 630)
        }
    }

    @Test func theStoreEnforcesPaymentAndIconAccessEvenForLateActions() async {
        let blocked = StationIconStore(ceremonyLab: CeremonyLabIconState.purchasesOff.script)
        await blocked.purchase(.pack(.orbit))
        #expect(blocked.unlockedPacks.isEmpty)
        #expect(blocked.status == .unavailable)
        #expect(!blocked.busy)
        let locked = StationIconStore(ceremonyLab: CeremonyLabIconState.buy.script)
        await locked.install(alleyCat)
        #expect(locked.installedIcon == nil)
        let uncertain = StationIconStore(ceremonyLab: CeremonyLabIconState.unverified.script)
        await uncertain.purchase(.supporter)
        #expect(uncertain.status == .unverified)
        #expect(!uncertain.supporter)
        let waiting = StationIconStore(ceremonyLab: CeremonyLabIconState.pending.script)
        await waiting.purchase(.pack(.orbit))
        #expect(waiting.status == .pending)
        #expect(waiting.pendingOffer == .supporter)
        #expect(waiting.unlockedPacks.isEmpty)
    }

    @Test func anOwnedPackInstallsEveryAlternate() async throws {
        let pack = try #require(alleyCat.pack)
        let store = StationIconStore(ceremonyLab: CeremonyLabIconScript(), packs: [pack])
        #expect(store.owns(wake))
        #expect(store.owns(alleyCat))
        await store.install(alleyCat)
        #expect(store.installedIcon == "Station04")
        await store.install(wake)
        #expect(store.installedIcon == nil)

        let other = StationIconStore(ceremonyLab: CeremonyLabIconScript(), packs: everyPack.subtracting([pack]))
        #expect(other.owns(alleyCat))
        await other.install(alleyCat)
        #expect(other.installedIcon == "Station04")
    }

    @Test func aSecondTapCannotReplaceAnIconChangeInProgress() async {
        let store = StationIconStore(ceremonyLab: CeremonyLabIconState.change.script)
        let change = Task { await store.install(alleyCat) }
        while !store.installing { await Task.yield() }
        await store.install(wake)
        #expect(store.installing)
        #expect(store.installedIcon == nil)
        await change.value
        #expect(!store.installing)
        #expect(store.installedIcon == "Station04")
        await store.install(wake)
        #expect(store.installedIcon == nil)
    }

    @Test func aRefusedOrCancelledChangeLeavesTheNextOneFree() async {
        let store = StationIconStore(ceremonyLab: CeremonyLabIconScript(), packs: [.studio])
        await store.install(StationIcon(id: "Unknown", name: "Unknown", light: 0, dark: 0))
        #expect(!store.installing)
        let change = Task { await store.install(alleyCat) }
        change.cancel()
        await change.value
        #expect(!store.installing)
        #expect(store.installedIcon == nil)
        await store.install(alleyCat)
        #expect(store.installedIcon == "Station04")
    }

    @Test func scriptedLegacyPackRestoresEveryIcon() async {
        let store = StationIconStore(ceremonyLab: CeremonyLabIconScript(), packs: [.orbit])
        #expect(store.unlockedPacks == everyPack)
        #expect(store.displayPrice(for: .pack(.fauna)) == "$2.99")
        #expect(store.displayPrice(for: .supporter) == "$19.99")
        await store.restore()
        #expect(store.status == .restored)
        #expect(store.unlockedPacks == everyPack)
        await store.purchase(.collection(.frames))
        #expect(store.unlockedPacks == everyPack)
        #expect(!store.supporter)
        await store.purchase(.supporter)
        #expect(store.supporter)
        #expect(store.unlockedPacks == everyPack)
    }

    @Test func aScriptedRequestWaitsForItsOwnOffer() async {
        let store = StationIconStore(ceremonyLab: CeremonyLabIconScript(purchase: .pending), packs: [.orbit])
        await store.purchase(.collection(.frames))
        #expect(store.status == .pending)
        #expect(store.pendingOffer == .collection(.frames))
        #expect(store.unlockedPacks == everyPack)
    }

    @Test func checkingApprovalKeepsTheRequestAndOnlyRestoreSettlesADecline() async {
        let store = StationIconStore(ceremonyLab: CeremonyLabIconScript(check: .unlocked, purchase: .pending), packs: [.orbit])
        await store.purchase(.collection(.frames))
        #expect(StationIconOutcome(of: .purchase, in: store, owned: everyPack) == .recovery(.pending))
        for _ in 1...2 {
            await store.load()
            #expect(store.pendingOffer == .collection(.frames))
            #expect(store.unlockedPacks == everyPack)
            #expect(StationIconOutcome(of: .load, in: store, owned: everyPack) == .recovery(.pending))
        }
        await store.restore()
        #expect(store.pendingOffer == nil)
        #expect(store.unlockedPacks == everyPack)
        #expect(StationIconOutcome(of: .restore, in: store, owned: everyPack) == .recovery(.noNewPacks))
    }

    @Test func onlyPacksThatWereNotOwnedCountAsUnlocked() async {
        let restored = StationIconStore(ceremonyLab: CeremonyLabIconScript())
        await restored.restore()
        #expect(StationIconOutcome(of: .restore, in: restored, owned: []) == .unlocked(everyPack))
        #expect(StationIconOutcome(of: .restore, in: restored, owned: everyPack) == .recovery(.noNewPacks))

        let store = StationIconStore(ceremonyLab: CeremonyLabIconScript(), packs: [.orbit])
        await store.purchase(.supporter)
        #expect(StationIconOutcome(of: .purchase, in: store, owned: [.orbit]) == .unlocked(everyPack.subtracting([.orbit])))
    }

    @Test func cancellingARestoreDoesNotRepeatTheLastResult() async {
        let store = StationIconStore(ceremonyLab: CeremonyLabIconScript(), packs: [.orbit])
        await store.restore()
        #expect(store.status == .restored)
        let cancelled = Task { await store.restore() }
        cancelled.cancel()
        await cancelled.value
        #expect(store.status == .idle)
        #expect(StationIconOutcome(of: .restore, in: store, owned: everyPack) == .unchanged)
    }

    @Test func reopeningCelebratesOnlyTheApprovedRequest() async throws {
        let saved = StationIconRequest(offer: .pack(.fauna), owned: [.orbit]).rawValue
        let reopened = try #require(StationIconRequest(rawValue: saved))
        let waiting = StationIconStore(ceremonyLab: CeremonyLabIconScript())
        #expect(reopened.approvedPacks(in: waiting) == nil)
        let approved = StationIconStore(ceremonyLab: CeremonyLabIconScript(), packs: [.orbit, .fauna])
        #expect(reopened.approvedPacks(in: approved) == [.fauna])

        let all = try #require(StationIconRequest(rawValue: StationIconRequest(offer: .supporter, owned: [.orbit, .ink]).rawValue))
        #expect(all.approvedPacks(in: approved) == nil)
        await approved.purchase(.supporter)
        #expect(all.approvedPacks(in: approved) == everyPack.subtracting([.orbit, .ink]))
        #expect(StationIconRequest(rawValue: "") == nil)
    }

    @Test func scriptedOwnershipAndRefundMatchStoreKit() {
        let unlocked = StationIconStore(ceremonyLab: CeremonyLabIconState.unlocked.script)
        #expect(unlocked.supporter)
        let refunded = StationIconStore(ceremonyLab: CeremonyLabIconState.refunded.script, packs: [.orbit])
        #expect(refunded.status == .revoked)
        #expect(refunded.unlockedPacks == everyPack)
        #expect(refunded.refundedPacks.isEmpty)
        let unavailable = StationIconStore(ceremonyLab: CeremonyLabIconState.storeUnavailable.script)
        #expect(unavailable.displayPrice(for: .pack(.orbit)) == nil)
        #expect(unavailable.displayPrice(for: .supporter) == nil)
    }
    #endif

    // MARK: One product

    @Test func aLateApprovalCannotSupersedeANewerSignedRevocation() {
        var access = StationIconStore.Access()
        access.update(.active(purchase), for: orbit)
        let read = access.begin()
        access.update(.revoked(refund), for: orbit)
        access.refresh([orbit: .active(purchase)], revision: read)
        access.update(.active(refund), for: orbit)
        #expect(access.unlockedPacks.isEmpty)
        #expect(access.refundedPacks == everyPack)
        #expect(access.status == .revoked)
    }

    @Test func onlyAnActiveEntitlementUnlocksThePack() {
        var access = StationIconStore.Access()
        #expect(access.unlockedPacks.isEmpty)
        access.refresh([orbit: .active(purchase)], revision: access.begin())
        #expect(access.unlockedPacks == everyPack)
        #expect(access.status == .idle)
        access.refresh([orbit: .unverified], revision: access.begin())
        #expect(access.unlockedPacks.isEmpty)
        #expect(access.status == .unverified)
        access.refresh([orbit: .revoked(refund)], revision: access.begin())
        #expect(access.unlockedPacks.isEmpty)
        #expect(access.status == .revoked)
    }

    @Test func explicitRestoreDistinguishesOwnedFromMissing() {
        var access = StationIconStore.Access()
        access.refresh([orbit: .active(purchase)], revision: access.begin(), restoring: true)
        #expect(access.unlockedPacks == everyPack)
        #expect(access.status == .restored)
        access.refresh([orbit: .missing], revision: access.begin(), restoring: true)
        #expect(access.unlockedPacks.isEmpty)
        #expect(access.status == .nothingToRestore)
    }

    @Test func approvalSupersedesAnEarlierReadAndMissingAccessRelocks() {
        var access = StationIconStore.Access()
        access.pendingOffer = .pack(.orbit)
        access.refresh([orbit: .missing], revision: access.begin())
        #expect(access.status == .pending)
        #expect(access.pendingOffer == .pack(.orbit))
        let loading = access.begin()
        access.update(.active(purchase), for: orbit)
        access.refresh([orbit: .missing], revision: loading)
        #expect(access.unlockedPacks == everyPack)
        #expect(access.status == .unlocked)
        #expect(access.pendingOffer == nil)
        access.refresh([orbit: .missing], revision: access.begin())
        #expect(access.unlockedPacks.isEmpty)
        #expect(access.status == .revoked)
        #expect(access.refundedPacks.isEmpty)
    }

    @Test func onlyVerifiedRefundCanResetTheInstalledIcon() {
        var access = StationIconStore.Access()
        access.refresh([orbit: .revoked(refund)], revision: access.begin())
        #expect(access.refundedPacks == everyPack)
        access.refresh([orbit: .active(refund)], revision: access.begin())
        #expect(access.unlockedPacks.isEmpty)
        access.update(.active(refund.addingTimeInterval(1)), for: orbit)
        #expect(access.refundedPacks.isEmpty)
        #expect(access.unlockedPacks == everyPack)
    }

    @Test func aDelayedPurchaseAndStaleRestoreCannotUndoARefund() {
        var access = StationIconStore.Access()
        let restoring = access.begin()
        access.update(.revoked(refund), for: orbit)
        access.refresh([orbit: .active(purchase)], revision: restoring, restoring: true)
        access.update(.active(purchase), for: orbit)
        access.refresh([orbit: .active(purchase)], revision: access.begin())
        #expect(access.unlockedPacks.isEmpty)
        #expect(access.status == .revoked)
        access.update(.active(refund.addingTimeInterval(1)), for: orbit)
        #expect(access.unlockedPacks == everyPack)
        #expect(access.status == .unlocked)
    }

    // MARK: Several products

    @Test func refundingOnePackLeavesTheOthersUnlocked() {
        var access = StationIconStore.Access()
        access.update(.active(purchase), for: orbit)
        access.update(.active(purchase), for: fauna)
        access.update(.revoked(refund), for: orbit)
        #expect(access.unlockedPacks == everyPack)
        #expect(access.refundedPacks.isEmpty)
        #expect(access.status == .unlocked)
    }

    @Test func supporterOutranksARefundedPackAndItsOwnRefundKeepsBoughtPacks() {
        var access = StationIconStore.Access()
        access.refresh([orbit: .active(purchase), fauna: .active(purchase), supporter: .active(purchase)],
                       revision: access.begin())
        access.update(.revoked(refund), for: orbit)
        #expect(access.unlockedPacks == everyPack)
        #expect(access.refundedPacks.isEmpty)
        #expect(access.status == .idle)
        access.update(.revoked(refund), for: supporter)
        #expect(!access.supporter)
        #expect(access.unlockedPacks == everyPack)
        #expect(access.refundedPacks.isEmpty)
        #expect(access.status == .revoked)
    }

    @Test func theOriginalUnlockOffersAnUpgradeUntilSupporterIsRestored() {
        var access = StationIconStore.Access()
        access.refresh([original: .active(purchase)], revision: access.begin())
        #expect(access.craft.canUpgrade)
        #expect(access.unlockedPacks == everyPack)
        #expect(!access.covers(.supporter))
        access.update(.active(purchase), for: supporter)
        access.update(.revoked(refund), for: original)
        #expect(access.supporter)
        #expect(access.refundedPacks.isEmpty)
        access.update(.revoked(refund), for: supporter)
        #expect(!access.supporter)
        #expect(access.refundedPacks == everyPack)
    }

    @Test func restoringSomePurchasesSucceedsAndEndsTheWait() {
        var access = StationIconStore.Access()
        access.pendingOffer = .collection(.frames)
        access.refresh([orbit: .active(purchase), fauna: .missing, supporter: .missing, original: .missing],
                       revision: access.begin(), restoring: true)
        #expect(access.status == .restored)
        #expect(access.unlockedPacks == everyPack)
        #expect(!access.supporter)
        #expect(access.pendingOffer == nil)
    }

    @Test func aTransactionDuringARestoreDoesNotHideTheOtherPurchases() {
        var access = StationIconStore.Access()
        let restoring = access.begin()
        access.update(.active(refund), for: fauna)
        access.refresh([orbit: .active(purchase), fauna: .missing], revision: restoring, restoring: true)
        #expect(access.unlockedPacks == everyPack)
        #expect(access.status == .restored)
    }

    @Test func aRestoreWithNothingNewStillReportsAnUnverifiedPurchase() {
        var access = StationIconStore.Access()
        access.refresh([orbit: .active(purchase)], revision: access.begin())
        access.refresh([orbit: .active(purchase), fauna: .unverified], revision: access.begin(), restoring: true)
        #expect(access.unlockedPacks == everyPack)
        #expect(access.status == .unverified)
        access.refresh([orbit: .active(purchase), fauna: .missing], revision: access.begin(), restoring: true)
        #expect(access.status == .restored)
    }

    @Test func anOlderReadCannotReplaceANewerOne() {
        var access = StationIconStore.Access()
        let older = access.begin()
        access.refresh([orbit: .active(purchase)], revision: access.begin())
        access.refresh([orbit: .missing], revision: older)
        #expect(access.unlockedPacks == everyPack)
    }

    @Test func aPendingPackSettlesOnlyWhenSomethingCoversIt() {
        var access = StationIconStore.Access()
        access.pendingOffer = .collection(.frames)
        access.update(.active(purchase), for: orbit)
        #expect(access.pendingOffer == .collection(.frames))
        access.refresh([orbit: .active(purchase), fauna: .missing], revision: access.begin())
        #expect(access.status == .pending)
        access.update(.active(purchase), for: supporter)
        #expect(access.pendingOffer == nil)
    }

    @Test func anUnverifiedTransactionHoldsPurchasesWithoutRelockingOwnedPacks() {
        var access = StationIconStore.Access()
        access.update(.active(purchase), for: orbit)
        access.update(.unverified, for: orbit)
        #expect(access.unlockedPacks == everyPack)
        #expect(!access.unverified)
        access.update(.unverified, for: fauna)
        #expect(access.unlockedPacks == everyPack)
        #expect(access.unverified)
        #expect(access.status == .unverified)
        access.update(.active(purchase), for: supporter)
        #expect(!access.unverified)
    }
}
#endif
