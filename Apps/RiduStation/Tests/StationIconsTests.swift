#if os(iOS)
import Foundation
@testable import StationPublicUI
import StoreKit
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
            let ids = ["studio", "signal", "optics", "arcade", "clubs", "orbit", "print", "fauna", "supporter"]
                .map { "com.kaush.ridustation.icons." + $0 } + [original]
            let products = try await Product.products(for: ids)
            #expect(products.count == 10)
            #expect(products.allSatisfy { $0.type == .nonConsumable })
            for product in products {
                let price = switch product.id {
                case "com.kaush.ridustation.icons.supporter": "19.99"
                case original: "4.99"
                default: "2.99"
                }
                #expect(product.price == Decimal(string: price), "\(product.id)")
            }
            let store = StationIconStore()
            #expect(store.displayPrice(for: .supporter) == nil)
            await store.load()
            #expect(store.displayPrice(for: .pack(.orbit)) == "$2.99")
            #expect(store.displayPrice(for: .supporter) == "$19.99")
            #expect(StationIconOffer.allCases.allSatisfy { store.displayPrice(for: $0) != nil })
            #expect(store.status == .idle)
            #expect(store.unlockedPacks.isEmpty)
        }
    }

    @Test func buyingEveryPackSeparatelyKeepsEachReceiptWithoutGrantingSupporter() async throws {
        try await withStoreKit { session in
            let store = StationIconStore()
            await store.load()
            var bought = Set<StationIconPack>()
            for pack in StationIconPack.allCases {
                let offer = StationIconOffer.pack(pack)
                try #require(store.displayPrice(for: offer) == "$2.99")
                await store.purchase(offer)
                bought.insert(pack)
                try #require(store.unlockedPacks == bought)
                #expect(session.allTransactions().count == bought.count)
                #expect(pack.icons.allSatisfy { store.owns($0) })
            }
            let reopened = StationIconStore()
            await reopened.load()
            #expect(reopened.unlockedPacks == everyPack)
            #expect(!reopened.supporter)
        }
    }

    @Test func packsUnlockOneAtATimeAndARefundLocksOnlyItsOwn() async throws {
        try await withStoreKit { session in
            let store = StationIconStore()
            await store.load()
            try #require(store.unlockedPacks.isEmpty)
            await store.purchase(.pack(.orbit))
            #expect(store.status == .unlocked)
            try #require(store.unlockedPacks == [.orbit])
            #expect(!store.supporter)
            await store.purchase(.pack(.fauna))
            try #require(store.unlockedPacks == [.orbit, .fauna])
            await store.purchase(.pack(.orbit))
            #expect(session.allTransactions().count == 2)

            try session.refundTransaction(identifier: transaction(for: .pack(.orbit), in: session))
            try await reload(store) { store.refunded }
            #expect(store.unlockedPacks == [.fauna])
            #expect(store.refundedPacks == [.orbit])
            #expect(store.status == .revoked)
        }
    }

    @Test func supporterUnlocksEveryPackAndItsRefundKeepsBoughtOnes() async throws {
        try await withStoreKit { session in
            let store = StationIconStore()
            await store.load()
            await store.purchase(.pack(.orbit))
            await store.purchase(.supporter)
            try #require(store.supporter)
            #expect(store.unlockedPacks == everyPack)
            await store.purchase(.supporter)
            await store.purchase(.pack(.fauna))
            #expect(session.allTransactions().count == 2)

            try session.refundTransaction(identifier: transaction(for: .supporter, in: session))
            try await reload(store) { store.refunded }
            #expect(!store.supporter)
            #expect(store.unlockedPacks == [.orbit])
            #expect(store.refundedPacks == everyPack.subtracting([.orbit]))
        }
    }

    @Test func theOriginalUnlockStaysSupporterAcrossLaunchesAndCannotBuyTwice() async throws {
        try await withStoreKit { session in
            let purchase = try await session.buyProduct(identifier: original)
            let store = StationIconStore()
            try await reload(store) { store.supporter }
            #expect(store.supporter)
            #expect(store.unlockedPacks == everyPack)
            await store.purchase(.supporter)
            await store.purchase(.pack(.orbit))
            #expect(session.allTransactions().count == 1)
            await store.restore()
            #expect(store.status == .restored)
            #expect(store.supporter)

            try session.refundTransaction(identifier: UInt(purchase.id))
            try await reload(store) { store.refunded }
            #expect(!store.supporter)
            #expect(store.refundedPacks == everyPack)
        }
    }

    @Test func restoreFindsOnlyThePacksThisAccountBought() async throws {
        try await withStoreKit { session in
            try await session.buyProduct(identifier: StationIconOffer.pack(.orbit).productID)
            try await session.buyProduct(identifier: StationIconOffer.pack(.fauna).productID)
            let store = StationIconStore()
            await store.restore()
            #expect(store.status == .restored)
            #expect(store.unlockedPacks == [.orbit, .fauna])
            #expect(!store.supporter)
            #expect(store.refundedPacks.isEmpty)
            #expect(session.allTransactions().count == 2)
        }
    }

    @Test func failedPurchaseAndRestoreRecoverWithoutPhantomOwnership() async throws {
        try await withStoreKit { session in
            let store = StationIconStore()
            await store.load()
            try await session.setSimulatedError(.generic(.unknown), forAPI: .purchase)
            await store.purchase(.pack(.orbit))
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
            await store.purchase(.pack(.orbit))
            #expect(store.unlockedPacks == [.orbit])
        }
    }

    @Test func cancellingThePurchaseOrTheSignInChangesNothing() async throws {
        try await withStoreKit { session in
            let store = StationIconStore()
            await store.load()
            try await session.setSimulatedError(.generic(.userCancelled), forAPI: .purchase)
            await store.purchase(.supporter)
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
            #expect(store.displayPrice(for: .pack(.orbit)) == nil)
            await store.purchase(.pack(.orbit))
            #expect(store.status == .unavailable)
            #expect(session.allTransactions().isEmpty)
            try await session.setSimulatedError(nil, forAPI: .loadProducts)
            await store.load()
            #expect(store.status == .idle)
            #expect(store.displayPrice(for: .pack(.orbit)) == "$2.99")
        }
    }

    @Test func declinedApprovalAllowsANewRequestAfterCheckingPurchases() async throws {
        try await withStoreKit { session in
            session.askToBuyEnabled = true
            let store = StationIconStore()
            await store.load()
            await store.purchase(.pack(.orbit))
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
            await store.purchase(.pack(.orbit))
            #expect(store.unlockedPacks == [.orbit])
        }
    }

    @Test func deferredApprovalDoesNotChargeAgainAndUnlocksAfterARelaunch() async throws {
        try await withStoreKit { session in
            session.askToBuyEnabled = true
            let store = StationIconStore()
            await store.load()
            await store.purchase(.pack(.orbit))
            try #require(store.status == .pending)
            #expect(store.pendingOffer == .pack(.orbit))
            #expect(store.unlockedPacks.isEmpty)
            await store.purchase(.pack(.orbit))
            await store.purchase(.supporter)
            #expect(store.status == .pending)
            #expect(store.pendingOffer == .pack(.orbit))
            let transactions = session.allTransactions()
            try #require(transactions.count == 1)
            try session.approveAskToBuyTransaction(identifier: transactions[0].identifier)

            // The approval reaches the app that asked, and one launched after it.
            try await reload(store) { store.owns(.orbit) }
            #expect(store.unlockedPacks == [.orbit])
            #expect(store.pendingOffer == nil)
            let relaunched = StationIconStore()
            try await reload(relaunched) { relaunched.owns(.orbit) }
            #expect(relaunched.unlockedPacks == [.orbit])
            #expect(relaunched.pendingOffer == nil)
            #expect(session.allTransactions().count == 1)
        }
    }

    @Test func checkingApprovalKeepsARequestMadeWhileOwningAnotherPack() async throws {
        try await withStoreKit { session in
            let store = StationIconStore()
            await store.load()
            await store.purchase(.pack(.orbit))
            try #require(store.unlockedPacks == [.orbit])
            session.askToBuyEnabled = true
            await store.purchase(.pack(.fauna))
            try #require(store.pendingOffer == .pack(.fauna))
            let request = StationIconRequest(offer: .pack(.fauna), owned: [.orbit])

            await store.load()
            #expect(store.pendingOffer == .pack(.fauna))
            #expect(StationIconOutcome(of: .load, in: store, owned: [.orbit]) == .recovery(.pending))
            #expect(request.approvedPacks(in: store) == nil)

            let pending = try #require(session.allTransactions().first {
                $0.productIdentifier == StationIconOffer.pack(.fauna).productID
            })
            try session.approveAskToBuyTransaction(identifier: pending.identifier)
            let reopened = StationIconStore()
            try await reload(reopened) { reopened.owns(.fauna) }
            #expect(reopened.unlockedPacks == [.orbit, .fauna])
            #expect(request.approvedPacks(in: reopened) == [.fauna])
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
