#if os(iOS)
import Foundation
import Testing
@testable import StationPublicUI

struct StationIconStoreTests {
    private let purchase = Date(timeIntervalSince1970: 100)
    private let refund = Date(timeIntervalSince1970: 200)

    #if DEBUG
    @Test func theStoreEnforcesPaymentAndIconAccessEvenForLateActions() async {
        let blocked = StationIconStore(ceremonyLab: CeremonyLabIconState.purchasesOff.script)
        await blocked.purchase()
        #expect(!blocked.owned)
        #expect(!blocked.busy)
        let locked = StationIconStore(ceremonyLab: CeremonyLabIconState.buy.script)
        await locked.install("Station04")
        #expect(locked.installedIcon == nil)
        let uncertain = StationIconStore(ceremonyLab: CeremonyLabIconState.unverified.script)
        await uncertain.purchase()
        #expect(uncertain.status == .unverified)
        #expect(!uncertain.owned)
    }
    #endif

    @Test func aLateApprovalCannotSupersedeANewerSignedRevocation() {
        var access = StationIconStore.Access()
        access.update(revoked: false, signed: purchase)
        let read = access.begin()
        access.update(revoked: true, signed: refund)
        access.refresh(.active(purchase), revision: read)
        access.update(revoked: false, signed: refund)
        #expect(!access.owned)
        #expect(access.verifiedRevocation)
        #expect(access.status == .revoked)
    }

    @Test func onlyAnActiveEntitlementUnlocksThePack() {
        var access = StationIconStore.Access()
        #expect(!access.owned)
        access.refresh(.active(purchase), revision: access.begin())
        #expect(access.owned)
        #expect(access.status == .idle)
        access.refresh(.unverified, revision: access.begin())
        #expect(!access.owned)
        #expect(access.status == .unverified)
        access.refresh(.revoked(refund), revision: access.begin())
        #expect(!access.owned)
        #expect(access.status == .revoked)
    }

    @Test func explicitRestoreDistinguishesOwnedFromMissing() {
        var access = StationIconStore.Access()
        access.refresh(.active(purchase), revision: access.begin(), restoring: true)
        #expect(access.owned)
        #expect(access.status == .restored)
        access.refresh(.none, revision: access.begin(), restoring: true)
        #expect(!access.owned)
        #expect(access.status == .nothingToRestore)
    }

    @Test func approvalSupersedesAnEarlierReadAndMissingAccessRelocks() {
        var access = StationIconStore.Access()
        access.status = .pending
        access.refresh(.none, revision: access.begin())
        #expect(access.status == .pending)
        let loading = access.begin()
        access.update(revoked: false, signed: purchase)
        access.refresh(.none, revision: loading)
        #expect(access.owned)
        #expect(access.status == .unlocked)
        access.refresh(.none, revision: access.begin())
        #expect(!access.owned)
        #expect(access.status == .revoked)
        #expect(!access.verifiedRevocation)
    }

    @Test func onlyVerifiedRefundCanResetTheInstalledIcon() {
        var access = StationIconStore.Access()
        access.refresh(.revoked(refund), revision: access.begin())
        #expect(access.verifiedRevocation)
        access.refresh(.active(refund), revision: access.begin())
        #expect(!access.owned)
        access.update(revoked: false, signed: refund.addingTimeInterval(1))
        #expect(!access.verifiedRevocation)
        #expect(access.owned)
    }

    @Test func aDelayedPurchaseAndStaleRestoreCannotUndoARefund() {
        var access = StationIconStore.Access()
        let restoring = access.begin()
        access.update(revoked: true, signed: refund)
        access.refresh(.active(purchase), revision: restoring, restoring: true)
        access.update(revoked: false, signed: purchase)
        access.refresh(.active(purchase), revision: access.begin())
        #expect(!access.owned)
        #expect(access.status == .revoked)
        access.update(revoked: false, signed: refund.addingTimeInterval(1))
        #expect(access.owned)
        #expect(access.status == .unlocked)
    }
}
#endif
