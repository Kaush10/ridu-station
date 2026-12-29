import CoreGraphics
import Testing
@testable import StationDesignKit

struct PublicEdgeFadeTests {
    @Test func halfOpacityRoundsUpAtTheBottomRampMidpoint() throws {
        let visible = CGRect(x: 0, y: 0, width: 354, height: 210)
        let mask = try #require(PublicEdgeFade.overhang.clipMask(width: 354, height: 210, visible: visible))
        let data = try #require(mask.dataProvider?.data)
        let bytes = try #require(CFDataGetBytePtr(data))
        #expect(bytes[157 * mask.bytesPerRow + 177] == 128)
    }

    @Test func edgeFadeMatchesTheMeasuredProfile() {
        let fade = PublicEdgeFade.overhang
        #expect(fade.alpha(x: 0.5, y: 0.1) == 0.5)
        #expect(fade.alpha(x: 0.5, y: 0.75) == 0.5)
        #expect(fade.alpha(x: 0.5, y: 0.3) == 1)
        #expect(fade.alpha(x: 0.08, y: 0.3) == 0.5)
        #expect(fade.alpha(x: 0, y: 0) == 0)
        #expect(fade.alpha(x: 1, y: 0) == 0)
        #expect(fade.alpha(x: 0, y: 1) == 0)
        #expect(fade.alpha(x: 1, y: 1) == 0)
    }

    @Test func disabledOrNonFiniteFadeEdgesStayOpaqueWithoutNaN() throws {
        let none = PublicEdgeFade(top: 0, sides: 0, bottomFrom: 1)
        #expect(none.alpha(x: 0, y: 0) == 1)
        #expect(none.alpha(x: 0.5, y: 0.5) == 1)
        #expect(none.alpha(x: 1, y: 1) == 1)

        let negative = PublicEdgeFade(top: -0.2, sides: -0.1, bottomFrom: 1.5)
        #expect(negative.alpha(x: 0, y: 0) == 1)
        #expect(negative.alpha(x: 0.5, y: 0.5) == 1)
        #expect(negative.alpha(x: 1, y: 1) == 1)

        let nonFinite = PublicEdgeFade(top: .nan, sides: .nan, bottomFrom: .nan)
        #expect(nonFinite.alpha(x: 0.5, y: 0.5) == 1)
        let rect = CGRect(x: 0, y: 0, width: 16, height: 16)
        let mask = try #require(nonFinite.clipMask(width: 16, height: 16, visible: rect))
        #expect(nonFinite.clipMask(width: 16, height: 16, visible: rect) === mask)

        #expect(PublicEdgeFade.overhang.alpha(x: .nan, y: 0.3) == 0)
        #expect(PublicEdgeFade.overhang.alpha(x: 0.5, y: .nan) == 0)
        #expect(none.alpha(x: .infinity, y: 0.5) == 0)
        #expect(none.alpha(x: 0.5, y: -.infinity) == 0)
    }

    @Test func clipMaskRejectsOverflowOversizedAndNonFiniteInputs() throws {
        let fade = PublicEdgeFade.overhang
        let unitRect = CGRect(x: 0, y: 0, width: 16, height: 16)
        #expect(fade.clipMask(width: Int.max, height: 2, visible: unitRect) == nil)
        #expect(fade.clipMask(width: 10_000, height: 10_000, visible: CGRect(x: 0, y: 0, width: 10_000, height: 10_000)) == nil)
        #expect(fade.clipMask(width: 0, height: 16, visible: unitRect) == nil)
        #expect(fade.clipMask(width: -4, height: 16, visible: unitRect) == nil)
        #expect(fade.clipMask(width: 16, height: 16, visible: CGRect(x: CGFloat.nan, y: 0, width: 16, height: 16)) == nil)
        #expect(fade.clipMask(width: 16, height: 16, visible: .null) == nil)
        #expect(fade.clipMask(width: 16, height: 16, visible: .zero) == nil)

        let unFaded = PublicEdgeFade(top: 0, sides: 0, bottomFrom: 1)
        let mask = try #require(unFaded.clipMask(width: 16, height: 16, visible: unitRect))
        #expect(mask.width == 16 && mask.height == 16)

        let infiniteVisible = try #require(fade.clipMask(width: 16, height: 16, visible: .infinite))
        #expect(infiniteVisible.width == 16 && infiniteVisible.height == 16)
    }
}
