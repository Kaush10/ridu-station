import Testing
@testable import StationPublicUI

struct EndgameBarScaleTests {
    @Test func theLowestScoreShowsAStubAndTheBestStopsShortOfTheEnd() {
        let scale = EndgameBarScale(scores: [40_000, 30_000, 50_000])

        #expect(scale.range == 30_000...51_500)
        #expect(scale.fraction(30_000) == 0.08)
        #expect(abs(scale.fraction(40_000) - 0.507_906_976_744) < 1e-9)
        #expect(abs(scale.fraction(50_000) - 0.935_813_953_488) < 1e-9)
    }

    @Test func aCycleWithoutAScoreDrawsNoBar() {
        #expect(EndgameBarScale(scores: [30_000, 50_000]).fraction(nil) == 0)
        #expect(EndgameBarScale(scores: []).range == 0...0)
    }

    @Test func oneScoreOrAFlatRunSitsOnTheStub() {
        #expect(EndgameBarScale(scores: [20_000]).range == 20_000...20_600)
        #expect(EndgameBarScale(scores: [20_000]).fraction(20_000) == 0.08)
        #expect(EndgameBarScale(scores: [9, 9]).range == 9...9)
        #expect(EndgameBarScale(scores: [9, 9]).fraction(9) == 0.08)
    }
}
