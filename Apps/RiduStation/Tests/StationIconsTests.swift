#if os(iOS)
import Foundation
@testable import StationPublicUI
import StoreKit
import StoreKitTest
import Testing
import UIKit

@MainActor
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
        for icon in icons {
            let light = try #require(UIImage(named: icon.artwork, in: .main, compatibleWith: .init(userInterfaceStyle: .light)))
            let dark = try #require(UIImage(named: icon.artwork, in: .main, compatibleWith: .init(userInterfaceStyle: .dark)))
            #expect(light.cgImage?.width == 540)
            #expect(dark.cgImage?.width == 540)
            #expect(light.cgImage !== dark.cgImage)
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
}
#endif
