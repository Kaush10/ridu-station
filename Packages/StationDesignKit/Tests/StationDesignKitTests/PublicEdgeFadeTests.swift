import CoreGraphics
import Testing
@testable import StationDesignKit

struct PublicEdgeFadeTests {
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
}
