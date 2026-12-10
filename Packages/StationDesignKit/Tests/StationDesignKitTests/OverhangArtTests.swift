import CoreGraphics
import Testing
@testable import StationDesignKit

struct OverhangArtTests {
    private let half = CGRect(x: 0, y: 599.06, width: 402, height: 234.29)

    private func near(_ value: CGFloat?, _ expected: CGFloat, _ tolerance: CGFloat = 0.0001) -> Bool {
        guard let value else { return false }
        return abs(value - expected) <= tolerance
    }

    @Test func pageArtWaitsForTheSheetAndSkipsAccessibilitySizes() {
        var state = StationOverhang()
        #expect(OverhangArt.artTop(state, accessibility: false, originY: 0) == nil)
        _ = state.report(half)
        #expect(OverhangArt.artTop(state, accessibility: true, originY: 0) == nil)
        #expect(near(OverhangArt.artTop(state, accessibility: false, originY: 0), 459.06))
        #expect(near(OverhangArt.artTop(state, accessibility: false, originY: 62), 397.06))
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

    @Test func overhangCropFillsTheWidthAndCutsTheTop() throws {
        let pompey = try #require(OverhangCrop().place(image: CGSize(width: 484, height: 668), frame: CGSize(width: 300, height: 272)))
        #expect(pompey.minX == 0)
        #expect(near(pompey.minY, -24.842975))
        #expect(pompey.width == 300)
        #expect(near(pompey.height, 414.049587))

        let butcher = try #require(OverhangCrop(scale: 0.84).place(image: CGSize(width: 484, height: 668),
                                                                   frame: CGSize(width: 300, height: 272)))
        #expect(near(butcher.minX, 24))
        #expect(near(butcher.minY, -20.868099))
        #expect(near(butcher.width, 252))
        #expect(near(butcher.height, 347.801653))
        #expect(OverhangCrop().place(image: .zero, frame: CGSize(width: 300, height: 272)) == nil)
        #expect(OverhangCrop().cacheName != OverhangCrop(scale: 0.84).cacheName)
    }
}
