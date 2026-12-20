import CoreGraphics
import SwiftUI
import Testing
@testable import StationDesignKit

struct StationOverhangTests {
    private let half = CGRect(x: 0, y: 599.06, width: 402, height: 234.29)
    private let large = CGRect(x: 0, y: 62, width: 402, height: 778)

    private func near(_ value: CGFloat?, _ expected: CGFloat, _ tolerance: CGFloat = 0.0001) -> Bool {
        guard let value else { return false }
        return abs(value - expected) <= tolerance
    }

    private func landedAtHalf() -> StationOverhang {
        var state = StationOverhang(largeEstimate: 778)
        state.halfHeight = 244
        _ = state.report(half)
        state.completeSettle()
        return state
    }

    @Test func aSlowDragCanReportTheFinalFrameBeforeSelectionInBothDirections() {
        var state = landedAtHalf()
        _ = state.report(large)
        #expect(!state.restsOnLarge)
        state.select(.large)
        #expect(state.restsOnLarge)
        _ = state.report(half)
        #expect(!state.restsOnLarge)
        state.select(.half)
        #expect(state.landed == .half)
        #expect(state.settling == nil)
    }

    @Test func progressAndDockFollowTheSheetHeightBetweenItsStops() {
        #expect(StationOverhang.progress(height: 234.29, half: 234.29, large: 778) == 0)
        #expect(StationOverhang.progress(height: 778, half: 234.29, large: 778) == 1)
        #expect(near(StationOverhang.progress(height: 506.145, half: 234.29, large: 778), 0.5))
        #expect(StationOverhang.progress(height: 100, half: 234.29, large: 778) == 0)
        #expect(StationOverhang.progress(height: 900, half: 234.29, large: 778) == 1)

        #expect(StationOverhang.dock(progress: 0) == 0)
        #expect(StationOverhang.dock(progress: 0.5) == 0)
        #expect(StationOverhang.dock(progress: 0.66) == 0)
        #expect(near(StationOverhang.dock(progress: 0.83), 0.5))
        #expect(StationOverhang.dock(progress: 1) == 1)
        #expect(StationOverhang.dock(progress: -0.4) == 0)
        #expect(StationOverhang.dock(progress: 1.4) == 1)
    }

    @Test func progressIsUnknownWithoutTwoDistinctStops() {
        #expect(StationOverhang.progress(height: nil, half: 234.29, large: 778) == nil)
        #expect(StationOverhang.progress(height: 400, half: nil, large: 778) == nil)
        #expect(StationOverhang.progress(height: 400, half: 234.29, large: nil) == nil)
        #expect(StationOverhang.progress(height: 400, half: 234.29, large: 234.29) == nil)
        #expect(StationOverhang.progress(height: 400, half: 234.29, large: 235) == nil)
        #expect(StationOverhang.progress(height: 400, half: 500, large: 300) == nil)

        #expect(StationOverhang().progress == 0)
        #expect(StationOverhang(presenting: .large).progress == 1)
        #expect(StationOverhang(presenting: .large).dock == 1)
    }

    @Test func reduceMotionShowsTheDockWholeFlippingAtItsMidpoint() {
        #expect(StationOverhang.shown(0.3, reduceMotion: false) == 0.3)
        #expect(StationOverhang.shown(0.49, reduceMotion: true) == 0)
        #expect(StationOverhang.shown(0.5, reduceMotion: true) == 1)
        #expect(StationOverhang.shown(0.9, reduceMotion: true) == 1)
    }

    @Test func aFixedStateSitsBetweenItsStops() {
        let mid = CGRect(x: 0, y: 840 - 506.145, width: 402, height: 506.145)
        let state = StationOverhang(sheetFrame: mid, half: 234.29, large: 778)
        #expect(near(state.progress, 0.5))
        #expect(state.dock == 0)
        #expect(near(state.sheetTop, 333.855))
        #expect(!state.landedLarge)
    }

    @Test func thePresentationIsTheFirstSettleAndTheArtShowsOnceItLands() {
        var state = StationOverhang(largeEstimate: 778)
        #expect(state.landed == nil)
        state.halfHeight = 244
        let unmeasured = CGRect(x: 0, y: 415.03, width: 402, height: 418.33)
        let animates1 = state.report(unmeasured)
        #expect(animates1)
        state.completeSettle()
        #expect(state.landed == nil)
        #expect(state.settling == .half)
        #expect(state.presence == 0)
        state.select(.half)
        let animates2 = state.report(half)
        #expect(animates2)
        #expect(state.presence == 0)
        #expect(state.halfRest == nil)
        state.completeSettle()
        #expect(state.landed == .half)
        #expect(state.halfRest == half)
        #expect(state.presence == 1)
    }

    @Test func aHalfThatMovesSendsTheDrawerBackToPresentingOntoIt() {
        var state = StationOverhang(largeEstimate: 778)
        let unmeasured = CGRect(x: 0, y: 415.03, width: 402, height: 418.33)
        _ = state.report(unmeasured)
        state.completeSettle()
        #expect(state.landed == .half)

        state.halfHeight = 244
        #expect(state.landed == nil)
        #expect(state.settling == .half)
        #expect(state.halfRest == nil)
        #expect(state.presence == 0)
        let animates = state.report(half)
        #expect(animates)
        state.completeSettle()
        #expect(state.landed == .half)
        #expect(state.halfRest == half)

        state.halfHeight = 244
        #expect(state.landed == .half)
        state.select(.large)
        _ = state.report(large)
        state.completeSettle()
        state.halfHeight = 260
        #expect(state.landedLarge)
    }

    @Test func dragFramesApplyLiveAndOnlySettlesAndSnapBacksAnimate() {
        var state = landedAtHalf()
        #expect(state.halfRest == half)

        let animates2 = state.report(CGRect(x: 0, y: 500, width: 402, height: 333.35))
        #expect(!animates2)
        let animates3 = state.report(CGRect(x: 0, y: 492.86, width: 402, height: 341.87))
        #expect(!animates3)
        let animates4 = state.report(half)
        #expect(animates4)
        #expect(state.landAnimations == 2)

        let animates5 = state.report(CGRect(x: 0, y: 420, width: 402, height: 414))
        #expect(!animates5)
        state.select(.large)
        let animates6 = state.report(large)
        #expect(animates6)
        let animates7 = state.report(large.insetBy(dx: 0, dy: 0.1))
        #expect(animates7)
        #expect(state.landAnimations == 4)
        #expect(state.reports == 7)
    }

    @Test func aDismissDragAtTheHalfKeepsItsHeightAndFadesTheArtWithoutAnimating() {
        var state = landedAtHalf()
        let dragged = CGRect(x: 0, y: 716.205, width: 402, height: 234.29)
        let animates8 = state.report(dragged)
        #expect(!animates8)
        #expect(state.sheetTop == 716.205)
        #expect(state.progress == 0)
        #expect(near(state.presence, 0.5))
        let animates9 = state.report(half)
        #expect(animates9)
        #expect(state.presence == 1)
    }

    @Test func aSheetThatHasLeftIgnoresItsTeardownFrameUntilItLandsAgain() {
        var state = landedAtHalf()
        let gone = CGRect(x: 0, y: 876.11, width: 402, height: 234.29)
        let animates13 = state.report(gone)
        #expect(!animates13)
        #expect(state.left)
        #expect(state.presence == 0)

        let teardown = CGRect(x: 0, y: 0, width: 402, height: 220)
        let animates14 = state.report(teardown)
        #expect(!animates14)
        #expect(state.sheetTop == 876.11)
        #expect(state.presence == 0)

        let animates15 = state.report(half)
        #expect(animates15)
        #expect(!state.left)
        #expect(state.presence == 1)
    }

    @Test func landingOnLargeChangesOnlyWhenASettleCompletes() {
        var state = landedAtHalf()
        #expect(!state.landedLarge)

        _ = state.report(CGRect(x: 0, y: 206.65, width: 402, height: 631.7))
        #expect(!state.landedLarge)
        state.select(.large)
        let animates10 = state.report(large)
        #expect(animates10)
        #expect(!state.landedLarge)
        state.completeSettle()
        #expect(state.landedLarge)
        #expect(state.largeRest == large)
        #expect(state.settling == nil)

        let animates11 = state.report(CGRect(x: 0, y: 300, width: 402, height: 540))
        #expect(!animates11)
        #expect(state.landedLarge)
        state.select(.half)
        #expect(state.landedLarge)
        let animates12 = state.report(half)
        #expect(animates12)
        #expect(state.landedLarge)
        state.completeSettle()
        #expect(!state.landedLarge)

        state.completeSettle()
        #expect(!state.landedLarge)
    }

    @Test func overhangDrawersSizeLikeHeroPeeksUnderTheScreenCap() {
        #expect(StationDrawerKind.overhang.detents(accessibility: false, measured: 226, bottomSafeArea: 34) == [.height(220), .large])
        #expect(StationDrawerKind.overhang.detents(accessibility: false, measured: 226, bottomSafeArea: 34,
                                                   screenHeight: 874) == [.height(220), .large])
        #expect(StationDrawerKind.heroPeek.detents(accessibility: false, measured: 600, bottomSafeArea: 34,
                                                   screenHeight: 874) == [.height(508), .large])
        #expect(StationDrawerKind.heroPeek.detents(accessibility: false, measured: 600, bottomSafeArea: 34) == [.height(584), .large])
        #expect(StationDrawerKind.heroPeek.preferredDetent(accessibility: false, measured: 414, screenHeight: 874) == .height(432))
        #expect(StationDrawerKind.overhang.preferredDetent(accessibility: false, measured: 600, bottomSafeArea: 34,
                                                           screenHeight: 874) == .height(508))
        #expect(StationDrawerKind.overhang.detents(accessibility: false) == [.medium, .large])
        #expect(StationDrawerKind.fitted.detents(accessibility: false, measured: 600, screenHeight: 874) == [.height(600)])

        #expect(StationDrawerKind.overhang.acceptsMeasurement(at: .height(244), accessibility: false))
        #expect(!StationDrawerKind.overhang.acceptsMeasurement(at: .large, accessibility: false))
    }

    /// 04.6: glass at the half and through the drag; the ground changes only when the sheet lands.
    @Test func theGroundIsSolidOnlyWhileTheSheetRestsOnItsLargeStop() {
        func ground(_ state: StationOverhang) -> StationSheetSurface {
            StationDrawerKind.overhang.surface(onLarge: state.restsOnLarge, accessibility: false)
        }
        func heroInset(_ state: StationOverhang) -> StationSheetSurface {
            StationDrawerKind.overhang.surface(onLarge: state.onLarge, accessibility: false)
        }
        var state = landedAtHalf()
        #expect(ground(state) == .glass)
        _ = state.report(CGRect(x: 0, y: 840 - 506.145, width: 402, height: 506.145))
        #expect(ground(state) == .glass)
        state.select(.large)
        _ = state.report(large)
        #expect(ground(state) == .glass)
        #expect(heroInset(state) == .glass)
        state.completeSettle()
        #expect(ground(state) == .solid)
        #expect(heroInset(state) == .solid)

        _ = state.report(CGRect(x: 0, y: 102, width: 402, height: 738))
        #expect(ground(state) == .glass)
        #expect(heroInset(state) == .solid)
        _ = state.report(large)
        #expect(ground(state) == .solid)

        _ = state.report(CGRect(x: 0, y: 300, width: 402, height: 540))
        state.select(.half)
        _ = state.report(half)
        #expect(ground(state) == .glass)
        #expect(heroInset(state) == .solid)
        state.completeSettle()
        #expect(ground(state) == .glass)
        #expect(heroInset(state) == .glass)

        #expect(ground(StationOverhang(presenting: .large)) == .solid)
        #expect(ground(StationOverhang(presenting: .half)) == .glass)
    }

    /// Measured on iOS 27.2 (07.2, a content pan): the sheet reached its large frame mid-drag, the finger went on to
    /// scroll the content, and the selection arrived 223 ms after the last frame. No frame followed it.
    @Test func aSheetAlreadyOnItsStopWhenTheSelectionArrivesLandsThere() {
        func ground(_ state: StationOverhang) -> StationSheetSurface {
            StationDrawerKind.heroPeek.surface(onLarge: state.restsOnLarge, accessibility: false)
        }
        var state = landedAtHalf()
        for (top, height) in [(100.66, 738.76), (74.87, 765.08), (62.0, 778.0)] {
            _ = state.report(CGRect(x: 0, y: top, width: 402, height: height))
            #expect(ground(state) == .glass)
        }
        #expect(!state.landedLarge)
        state.select(.large)
        #expect(state.landedLarge)
        #expect(state.settling == nil)
        #expect(ground(state) == .solid)
        let again = state.report(large)
        #expect(!again)
        #expect(ground(state) == .solid)

        _ = state.report(CGRect(x: 0, y: 300, width: 402, height: 540))
        #expect(ground(state) == .glass)
        _ = state.report(half)
        #expect(state.landedLarge)
        state.select(.half)
        #expect(!state.landedLarge)
        #expect(state.landed == .half)
        #expect(ground(state) == .glass)
    }

    /// A selection made mid-flight still waits for the sheet's frames, and a reversal before the landing never lands on
    /// the stop it left.
    @Test func aSelectionMidFlightWaitsForTheFrameAndAReversalNeverLandsLarge() {
        var state = landedAtHalf()
        _ = state.report(CGRect(x: 0, y: 206.65, width: 402, height: 631.7))
        state.select(.large)
        #expect(!state.landedLarge)
        #expect(state.settling == .large)
        _ = state.report(CGRect(x: 0, y: 150, width: 402, height: 690))
        state.select(.half)
        #expect(!state.landedLarge)
        let settles = state.report(half)
        #expect(settles)
        state.completeSettle()
        #expect(state.landed == .half)
        #expect(!state.restsOnLarge)
    }

    /// Measured on iOS 27.2: the settle onto `.large` finished 21 pt short, and the sheet then rose to its rest.
    @Test func theGroundStaysSolidWhileALandedSheetFinishesRising() {
        func ground(_ state: StationOverhang) -> StationSheetSurface {
            StationDrawerKind.overhang.surface(onLarge: state.restsOnLarge, accessibility: false)
        }
        var state = landedAtHalf()
        state.select(.large)
        _ = state.report(CGRect(x: 0, y: 83.84, width: 402, height: 755.92))
        state.completeSettle()
        #expect(ground(state) == .solid)
        _ = state.report(CGRect(x: 0, y: 62.85, width: 402, height: 755.92))
        #expect(ground(state) == .solid)
        _ = state.report(large)
        #expect(ground(state) == .solid)

        _ = state.report(CGRect(x: 0, y: 70, width: 402, height: 770))
        #expect(ground(state) == .glass)
        _ = state.report(CGRect(x: 0, y: 50, width: 402, height: 790))
        #expect(ground(state) == .solid)
        _ = state.report(large)
        #expect(ground(state) == .solid)
    }

    @Test func presentingAnotherSheetCannotMoveTheFullStop() {
        var state = landedAtHalf()
        state.select(.large)
        _ = state.report(CGRect(x: 0.8, y: 110, width: 400.3, height: 729.3))
        state.completeSettle()
        _ = state.report(large)

        // The presenting sheet scales back as the child expands, then returns to full size.
        let frames = [CGRect(x: 7.2, y: 61.2, width: 387.5, height: 750),
                      CGRect(x: 16, y: 62, width: 370, height: 716.1),
                      CGRect(x: 3.4, y: 61.5, width: 395.3, height: 765), large]
        for frame in frames {
            _ = state.report(frame)
            #expect(state.largeRest == large)
            #expect(state.restsOnLarge)
        }
        _ = state.report(CGRect(x: 0, y: 63, width: 402, height: 777))
        #expect(!state.restsOnLarge)
    }

    @Test func accessibilitySizesOpenOverhangDrawersAtLarge() {
        #expect(StationDrawerKind.overhang.detents(accessibility: true, measured: 226, bottomSafeArea: 34) == [.large])
        #expect(StationDrawerKind.overhang.preferredDetent(accessibility: true, measured: 226) == .large)
    }
}
