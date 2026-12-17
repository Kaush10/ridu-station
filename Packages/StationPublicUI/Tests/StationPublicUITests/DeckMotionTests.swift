import Foundation
import StationDesignKit
import Testing
@testable import StationPublicUI

struct DeckMotionTests {
    @Test func batteryTabFeedbackCountsCrossingsAndKeepsQuickReleases() {
        let feedback = DeckTabFeedback()
        feedback.track(35)
        #expect(feedback.arms == 0)
        feedback.track(36)
        feedback.track(50)
        #expect(feedback.arms == 1)
        feedback.track(20)
        feedback.track(40)
        feedback.tuck()
        #expect(feedback.arms == 2)
        #expect(feedback.tucks == 1)

        feedback.track(42)
        feedback.reset()
        #expect(feedback.arms == 3)
        #expect(feedback.tucks == 1)
        feedback.tuck()
        #expect(feedback.arms == 3)
        #expect(feedback.tucks == 2)
    }

    @Test func verticalDragsAndShortCorrectionsStayOnTheSamePage() {
        #expect(DeckSwipe.step(CGSize(width: 50, height: 63), predicted: CGSize(width: 161, height: 76)) == nil)
        #expect(DeckSwipe.step(CGSize(width: -18, height: 1), predicted: CGSize(width: -20, height: 1)) == nil)
        #expect(DeckSwipe.step(CGSize(width: -18, height: 1), predicted: CGSize(width: 80, height: 1)) == nil)
    }

    @Test func shortFlicksAndDeliberatePullsAdvanceOnePage() {
        #expect(DeckSwipe.step(CGSize(width: -18, height: 2), predicted: CGSize(width: -91, height: 4)) == 1)
        #expect(DeckSwipe.step(CGSize(width: 85, height: 10), predicted: .zero) == -1)
        #expect(DeckSwipe.offset(0) == 0)
        #expect(DeckSwipe.offset(-64) == -DeckSwipe.offset(64))
        #expect(DeckSwipe.offset(600) < 16)
    }

    @Test func insetSurfacesResolveToGlassOnlyAtThePeek() {
        let wells = [AgentSheetStyle.lcd(16), PublicSurface.well(radius: 17),
                     CodexSheetStyle.readout]
        for well in wells {
            #expect(well.resolved(for: .glass) == PublicSurface.glassWell(shape: well.shape))
            #expect(well.resolved(for: .solid) == well)
        }
        for card in [AgentSheetStyle.card(18), CodexSheetStyle.card] {
            #expect(card.resolved(for: .glass) != card)
            #expect(card.resolved(for: .solid) == card)
        }
    }
}
