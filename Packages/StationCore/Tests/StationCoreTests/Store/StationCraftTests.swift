import Foundation
import Testing
@testable import StationCore

struct StationCraftTests {
    #if RIDU_PAID_PASS || DEBUG
    @Test(arguments: StationCraft.packs + [StationCollection.icons.productID])
    func retiredIconsQualifyForUpgrade(id: String) {
        let account = StationCraft(verified: [id])
        #expect(account.collections == [.icons])
        #expect(account.canUpgrade)
        #expect(!account.hasPass)
    }

    @Test(arguments: [StationCraft.upgrade, StationCraft.supporter, StationCraft.pass])
    func lifetimeAccess(id: String) {
        let account = StationCraft(verified: [id])
        #expect(account.remaining.isEmpty)
        #expect(!account.canUpgrade)
        #expect(account.bestOffer(prices: [:]) == nil)
    }

    @Test func onlyShowSavingsWhenCheaperInThisStorefront() {
        var ids: Set<String> = [StationCollection.icons.productID]
        let prices: [String: Decimal] = [StationCraft.upgrade: 6.99, StationCollection.frames.productID: 4.99,
                                         StationCollection.skins.productID: 3.99, StationCollection.finishes.productID: 2.99]
        #expect(StationCraft(verified: ids).bestOffer(prices: prices) == StationCraft.upgrade)
        ids.insert(StationCollection.frames.productID)
        #expect(StationCraft(verified: ids).bestOffer(prices: prices) == nil)
    }
    #endif

    @Test func freeExitPreservesPhotoAndCropWithoutGrantingFrame() {
        var preset = StationPreset(uid: StoreFixtures.uid, name: "Daily")
        preset.art = .photo
        preset.frame = .smoked
        preset.x = 0.12
        let free = preset.withFreeFrame
        #expect(free.art == .photo && free.x == preset.x && free.frame == .bleed)
        #if RIDU_PAID_PASS || DEBUG
        #expect(preset.resolved(for: .init(verified: [])) == free)
        #expect(preset.resolved(for: .init(verified: [StationCraft.pass])) == preset)
        #endif
        preset.art = .hardware
        #expect(preset.withFreeFrame.frame == .stock)
        preset.frame = .bleed
        #expect(preset.withFreeFrame == preset)
    }

    @Test func maskStripsEveryIdentityFieldAtExport() throws {
        let run = AssaultCycle.Run(boss: "Hidden - ???", stars: 2, score: 16920,
                                   bossArt: URL(string: "https://example.org/hidden.png"))
        let data = try JSONEncoder().encode(PublicWidgetSnapshot.Trial(run))
        let values = try #require(JSONSerialization.jsonObject(with: data) as? [String: Int])
        #expect(values == ["stars": 2, "score": 16920])
    }
}
