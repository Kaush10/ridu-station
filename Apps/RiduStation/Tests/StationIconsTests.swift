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

    @Test func localOneTimeUnlockLeavesHomeScreenUntouched() async throws {
        let session = try SKTestSession(configurationFileNamed: "Icons")
        session.disableDialogs = true
        session.clearTransactions()
        defer {
            session.clearTransactions()
            session.resetToDefaultState()
        }
        let id = "com.kaush.ridustation.icons"
        let current = UIApplication.shared.alternateIconName
        let product = try #require(try await Product.products(for: [id]).first)
        #expect(product.type == .nonConsumable)
        #expect(product.price == Decimal(string: "4.99"))
        let store = StationIconStore.shared
        await store.load()
        #expect(store.displayPrice == product.displayPrice)
        #expect(!store.owned)
        await store.purchase()
        try #require(store.owned)
        let purchase = try #require(session.allTransactions().first)
        await store.restore()
        #expect(store.owned)
        #expect(store.status == .restored)
        #expect(UIApplication.shared.alternateIconName == current)
        try session.refundTransaction(identifier: purchase.identifier)
        // Refund delivery through StoreKit's local test daemon is asynchronous.
        let deadline = ContinuousClock.now + .seconds(6)
        while store.owned && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
            await store.load()
        }
        #expect(!store.owned)
        #expect(UIApplication.shared.alternateIconName == current)
    }

    @Test func failedPurchaseAndRestoreRecoverWithoutPhantomOwnership() async throws {
        let session = try SKTestSession(configurationFileNamed: "Icons")
        session.disableDialogs = true
        session.clearTransactions()
        defer {
            session.clearTransactions()
            session.resetToDefaultState()
        }
        let store = StationIconStore.shared
        let original = UIApplication.shared.alternateIconName
        await store.load()
        try #require(!store.owned)
        try await session.setSimulatedError(.generic(.unknown), forAPI: .purchase)
        await store.purchase()
        #expect(store.status == .failed)
        #expect(!store.owned)
        #expect(!store.busy)
        try await session.setSimulatedError(nil, forAPI: .purchase)
        try await session.setSimulatedError(.generic(.unknown), forAPI: .appStoreSync)
        await store.restore()
        #expect(store.status == .failed)
        #expect(!store.owned)
        #expect(!store.busy)
        try await session.setSimulatedError(nil, forAPI: .appStoreSync)
        await store.restore()
        #expect(store.status == .nothingToRestore)
        #expect(!store.owned)
        await store.purchase()
        #expect(store.owned)
        #expect(UIApplication.shared.alternateIconName == original)
    }

    @Test func declinedApprovalAllowsANewRequestAfterCheckingPurchases() async throws {
        let session = try SKTestSession(configurationFileNamed: "Icons")
        session.disableDialogs = true
        session.clearTransactions()
        session.askToBuyEnabled = true
        defer {
            session.clearTransactions()
            session.resetToDefaultState()
        }
        let store = StationIconStore.shared
        await store.load()
        await store.purchase()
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
        #expect(!store.owned)
        session.askToBuyEnabled = false
        await store.purchase()
        #expect(store.owned)
    }

    @Test func deferredApprovalDoesNotChargeAgainOrApplyAnIcon() async throws {
        let session = try SKTestSession(configurationFileNamed: "Icons")
        session.disableDialogs = true
        session.clearTransactions()
        session.askToBuyEnabled = true
        defer {
            session.clearTransactions()
            session.resetToDefaultState()
        }
        let store = StationIconStore.shared
        let current = UIApplication.shared.alternateIconName
        await store.load()
        await store.purchase()
        try #require(store.status == .pending)
        #expect(!store.owned)
        await store.purchase()
        let transactions = session.allTransactions()
        try #require(transactions.count == 1)
        try session.approveAskToBuyTransaction(identifier: transactions[0].identifier)
        let deadline = ContinuousClock.now + .seconds(6)
        while !store.owned && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
            await store.load()
        }
        #expect(store.owned)
        #expect(UIApplication.shared.alternateIconName == current)
    }
}
#endif
