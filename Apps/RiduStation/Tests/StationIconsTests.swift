#if RIDU_PAID_PASS && os(iOS)
import Foundation
@testable import StationPublicUI
import StoreKit
import StationCore
import StoreKitTest
import Testing
import UIKit

@MainActor
@Suite(.serialized)
struct StationIconsTests {
    @Test func catalogMatchesCompiledIconsAndBothPreviewAppearances() throws {
        let icons = StationIcon.collection
        if NSDataAsset(name: "StationIcons") == nil {
            #expect(icons.isEmpty)
            let info = try #require(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
            let primary = try #require(info["CFBundlePrimaryIcon"] as? [String: Any])
            #expect(primary["CFBundleIconName"] as? String == "AppIcon")
            #expect(info["CFBundleAlternateIcons"] == nil)
            return
        }
        #expect(icons.count == 36)
        let packs = StationIconPack.allCases
        let packed = packs.flatMap(\.icons)
        #expect(packs.count == 8)
        #expect(packs.allSatisfy { $0.icons.count >= 3 })
        #expect(packed.count == icons.count - 1)
        #expect(Set(packed.map(\.id)) == Set(icons.dropFirst().map(\.id)))
        #expect(icons.first?.pack == nil)
        #expect(icons.first?.name == "Wake")
        #expect(icons.first?.alternateName == nil)
        #expect(icons.last?.id == "Station110")
        for expression in ["Huh", "Asleep", "Doubt", "Off"] {
            #expect(UIImage(named: "IconState" + expression) != nil)
        }
        for icon in icons {
            for (side, pixels) in [(60, 180), (118, 354), (296, 888)] {
                let name = icon.artwork(side: CGFloat(side))
                let light = try #require(UIImage(named: name, in: .main, compatibleWith: .init(userInterfaceStyle: .light)))
                let dark = try #require(UIImage(named: name, in: .main, compatibleWith: .init(userInterfaceStyle: .dark)))
                #expect(light.cgImage?.width == pixels)
                #expect(dark.cgImage?.width == pixels)
                #expect(light.cgImage !== dark.cgImage)
            }
        }
    }

    @Test func localIconPreviewDoesNotGrantOwnershipOrAffectStoreKitTests() {
        let app = StationIconStore.shared
        let isolated = StationIconStore()
        #if DEBUG && RIDU_LOCAL_ICONS
        #expect(app.devicePreview)
        #expect(!app.supporter)
        #expect(app.unlockedPacks.isEmpty)
        #else
        #expect(!app.devicePreview)
        #endif
        #expect(!isolated.devicePreview)
        for icon in StationIcon.collection {
            #expect(app.canInstall(icon) == (app.devicePreview || app.owns(icon)))
            #expect(isolated.canInstall(icon) == (icon.alternateName == nil))
        }
    }

    @Test func everyOfferIsAOneTimePurchaseAtItsPrice() async throws {
        try await withStoreKit { _ in
            let products = try await Product.products(for: StationCraft.products)
            #expect(products.count == 15)
            for product in products {
                #expect(product.type == .nonConsumable)
                let cents: Decimal = switch product.id {
                case StationCraft.supporter: 1999
                case StationCraft.pass: 1199
                case StationCraft.upgrade: 699
                case original, StationCollection.frames.productID: 499
                case StationCollection.skins.productID: 399
                default: 299
                }
                #expect(product.price * 100 == cents)
            }
            let store = StationIconStore()
            await store.load()
            #expect(store.bestOffer == .pass)
            #expect(store.savings == "$4.97")
            #expect(store.displayPrice(for: .supporter) == nil)
            #expect(store.displayPrice(for: .pack(.orbit)) == nil)
            #expect(StationIconOffer.offered.allSatisfy { store.displayPrice(for: $0) != nil })
        }
    }

    @Test func iconUpgradeSurvivesRelaunchAndRefundKeepsOriginalIcons() async throws {
        try await withStoreKit { session in
            let store = StationIconStore()
            await store.load()
            await store.purchase(.upgrade)
            #expect(session.allTransactions().isEmpty)
            await store.purchase(.collection(.icons))
            #expect(store.bestOffer == .upgrade)
            #expect(store.unlockedPacks == everyPack)
            await store.purchase(.pass)
            await store.purchase(.upgrade)
            #expect(store.craft.hasPass)
            #expect(store.shareSkinsUnlocked)
            let reopened = StationIconStore()
            try await reload(reopened) { reopened.craft.hasPass }
            await reopened.purchase(.collection(.frames))
            #expect(session.allTransactions().count == 2)
            try session.refundTransaction(identifier: transaction(for: .upgrade, in: session))
            try await reload(reopened) { !reopened.craft.hasPass }
            #expect(reopened.craft.collections == [.icons])
        }
    }

    @Test func allRetiredPacksRestoreButOnlySupporterGrantsThePass() async throws {
        try await withStoreKit { session in
            for pack in StationIconPack.allCases {
                try await session.buyProduct(identifier: pack.productID)
            }
            let store = StationIconStore()
            await store.restore()
            #expect(store.unlockedPacks == everyPack)
            #expect(store.craft.canUpgrade)
            try await session.buyProduct(identifier: StationCraft.supporter)
            try await reload(store) { store.craft.hasPass }
            #expect(store.bestOffer == nil)
            try session.refundTransaction(identifier: transaction(for: .supporter, in: session))
            try await reload(store) { !store.craft.hasPass }
            #expect(store.craft.collections == [.icons])
        }
    }

    @Test func buyingTheRemainingCollectionsCostsLessThanThePass() async throws {
        try await withStoreKit { session in
            let store = StationIconStore()
            await store.load()
            await store.purchase(.collection(.frames))
            await store.purchase(.collection(.skins))
            #expect(store.bestOffer == nil)
            await store.purchase(.pass)
            #expect(session.allTransactions().count == 2)
            #expect(store.craft.remaining == [.icons, .finishes])
            try session.refundTransaction(identifier: transaction(for: .collection(.frames), in: session))
            try await reload(store) { store.craft.collections == [.skins] }
            #expect(store.shareSkinsUnlocked)
        }
    }

    @Test func failedPurchaseAndRestoreRecoverWithoutPhantomOwnership() async throws {
        try await withStoreKit { session in
            let store = StationIconStore()
            await store.load()
            try await session.setSimulatedError(.generic(.unknown), forAPI: .purchase)
            await store.purchase(.collection(.icons))
            #expect(store.status == .failed)
            #expect(store.unlockedPacks.isEmpty)
            #expect(!store.busy)
            try await session.setSimulatedError(nil, forAPI: .purchase)
            try await session.setSimulatedError(.generic(.unknown), forAPI: .appStoreSync)
            await store.restore()
            #expect(store.status == .failed)
            #expect(store.unlockedPacks.isEmpty)
            #expect(!store.busy)
            try await session.setSimulatedError(nil, forAPI: .appStoreSync)
            await store.restore()
            #expect(store.status == .nothingToRestore)
            #expect(store.unlockedPacks.isEmpty)
            await store.purchase(.collection(.icons))
            #expect(store.unlockedPacks == everyPack)
        }
    }

    @Test func cancellingThePurchaseOrTheSignInChangesNothing() async throws {
        try await withStoreKit { session in
            let store = StationIconStore()
            await store.load()
            try await session.setSimulatedError(.generic(.userCancelled), forAPI: .purchase)
            await store.purchase(.pass)
            #expect(store.status == .idle)
            #expect(store.pendingOffer == nil)
            try await session.setSimulatedError(nil, forAPI: .purchase)
            try await session.setSimulatedError(.generic(.userCancelled), forAPI: .appStoreSync)
            await store.restore()
            #expect(store.status == .idle)
            #expect(store.unlockedPacks.isEmpty)
            #expect(!store.busy)
            try await session.setSimulatedError(nil, forAPI: .appStoreSync)
        }
    }

    @Test func aMissingPriceListRefusesPurchasesUntilItLoads() async throws {
        try await withStoreKit { session in
            let store = StationIconStore()
            try await session.setSimulatedError(.generic(.unknown), forAPI: .loadProducts)
            await store.load()
            #expect(store.status == .unavailable)
            #expect(store.displayPrice(for: .collection(.icons)) == nil)
            await store.purchase(.collection(.icons))
            #expect(store.status == .unavailable)
            #expect(session.allTransactions().isEmpty)
            try await session.setSimulatedError(nil, forAPI: .loadProducts)
            await store.load()
            #expect(store.status == .idle)
            #expect(store.displayPrice(for: .collection(.icons)) == "$4.99")
        }
    }

    @Test func declinedApprovalAllowsANewRequestAfterCheckingPurchases() async throws {
        try await withStoreKit { session in
            session.askToBuyEnabled = true
            let store = StationIconStore()
            await store.load()
            await store.purchase(.collection(.icons))
            try #require(store.status == .pending)
            let pending = try #require(session.allTransactions().first)
            try session.declineAskToBuyTransaction(identifier: pending.identifier)
            // Xcode 27.2 also lists the failed Ask to Buy record in currentEntitlements.
            // Verify the decline first, then model the empty account Apple returns in production.
            if let declined = session.allTransactions().first(where: { $0.identifier == pending.identifier }) {
                try #require(declined.state == .failed)
                try session.deleteTransaction(identifier: declined.identifier)
            }
            await store.restore()
            #expect(store.status == .nothingToRestore)
            #expect(store.pendingOffer == nil)
            #expect(store.unlockedPacks.isEmpty)
            session.askToBuyEnabled = false
            await store.purchase(.collection(.icons))
            #expect(store.unlockedPacks == everyPack)
        }
    }

    @Test func deferredApprovalDoesNotChargeAgainAndUnlocksAfterARelaunch() async throws {
        try await withStoreKit { session in
            session.askToBuyEnabled = true
            let store = StationIconStore()
            await store.load()
            await store.purchase(.collection(.icons))
            try #require(store.status == .pending)
            #expect(store.pendingOffer == .collection(.icons))
            #expect(store.unlockedPacks.isEmpty)
            await store.purchase(.collection(.icons))
            await store.purchase(.pass)
            #expect(store.status == .pending)
            #expect(store.pendingOffer == .collection(.icons))
            let transactions = session.allTransactions()
            try #require(transactions.count == 1)
            try session.approveAskToBuyTransaction(identifier: transactions[0].identifier)

            // The approval reaches the app that asked, and one launched after it.
            try await reload(store) { store.owns(.orbit) }
            #expect(store.unlockedPacks == everyPack)
            #expect(store.pendingOffer == nil)
            let relaunched = StationIconStore()
            try await reload(relaunched) { relaunched.owns(.orbit) }
            #expect(relaunched.unlockedPacks == everyPack)
            #expect(relaunched.pendingOffer == nil)
            #expect(session.allTransactions().count == 1)
        }
    }

    @Test func checkingApprovalKeepsARequestMadeWhileOwningIcons() async throws {
        try await withStoreKit { session in
            let store = StationIconStore()
            await store.load()
            await store.purchase(.collection(.icons))
            try #require(store.unlockedPacks == everyPack)
            session.askToBuyEnabled = true
            await store.purchase(.upgrade)
            try #require(store.pendingOffer == .upgrade)
            let request = StationIconRequest(offer: .upgrade, owned: everyPack)

            await store.load()
            #expect(store.pendingOffer == .upgrade)
            #expect(StationIconOutcome(of: .load, in: store, owned: everyPack) == .recovery(.pending))
            #expect(request.approvedPacks(in: store) == nil)

            let pending = try #require(session.allTransactions().first {
                $0.productIdentifier == StationIconOffer.upgrade.productID
            })
            try session.approveAskToBuyTransaction(identifier: pending.identifier)
            let reopened = StationIconStore()
            try await reload(reopened) { reopened.craft.hasPass }
            #expect(reopened.unlockedPacks == everyPack)
            #expect(request.approvedPacks(in: reopened) == [])
        }
    }

    // MARK: Local StoreKit

    private let original = "com.kaush.ridustation.icons"
    private let everyPack = Set(StationIconPack.allCases)

    /// Runs `test` on an empty local account. Buying or losing an icon never changes the Home Screen by itself.
    private func withStoreKit(_ test: (SKTestSession) async throws -> Void) async throws {
        let session = try SKTestSession(configurationFileNamed: "Icons")
        session.disableDialogs = true
        session.clearTransactions()
        defer {
            session.clearTransactions()
            session.resetToDefaultState()
        }
        let icon = UIApplication.shared.alternateIconName
        try await test(session)
        #expect(UIApplication.shared.alternateIconName == icon)
    }

    /// StoreKit’s local test daemon delivers refunds and approvals late.
    private func reload(_ store: StationIconStore, until done: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        repeat {
            await store.load()
            if done() { return }
            try await Task.sleep(for: .milliseconds(100))
        } while ContinuousClock.now < deadline
    }

    private func transaction(for offer: StationIconOffer, in session: SKTestSession) throws -> UInt {
        try #require(session.allTransactions().first { $0.productIdentifier == offer.productID }).identifier
    }
}
#endif
