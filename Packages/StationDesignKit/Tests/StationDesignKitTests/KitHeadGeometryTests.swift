import CoreGraphics
import SwiftUI
import Testing
@testable import StationDesignKit

struct KitHeadGeometryTests {
    let head = PublicHeadGeometry(mediumHeight: 400, expandedHeight: 600, top: 106, screen: 874)

    @Test func compactHeadIsTheStatusBarTheBarAndTheLipRow() {
        #expect(head.top + head.depth(.compact) == 134)
    }

    @Test func detentsSitAtTheLipRowAndUnderEachInstrument() {
        #expect(head.detents == [.compact, .medium, .expanded])
        #expect(head.depth(.compact) == 28)
        #expect(head.depth(.medium) == 428)
        #expect(head.depth(.expanded) == 628)
    }

    @Test(arguments: [88, 106, 110, 134, 150] as [CGFloat])
    func theToolbarBottomSetsAllThreeDetentsRegardlessOfTheInheritedTop(safeTop: CGFloat) {
        let model = PublicHeadModel()
        model.mediumHeight = 140
        model.expandedHeight = 280
        model.frame = PublicHeadFrame(viewport: CGRect(x: 0, y: 0, width: 402, height: 840), safeTop: safeTop,
                                      bottomInset: 34, barBottom: 106)

        let geometry = model.geometry
        #expect(model.frame.origin == 106)
        #expect(model.frame.reachFloor == 178)
        #expect(geometry.screen == 874)
        #expect(geometry.top == 106)
        #expect(geometry.top + geometry.depth(.compact) == 134)
        #expect(geometry.top + geometry.depth(.medium) == 274)
        #expect(geometry.top + geometry.depth(.expanded) == 414)
    }

    @Test func theToolbarAnchorConvertsFromWindowCoordinatesToTheViewport() {
        let viewport = CGRect(x: 0, y: 48, width: 402, height: 792)
        let frame = PublicHeadFrame(viewport: viewport, safeTop: 118, bottomInset: 34, barBottom: 106)
        #expect(frame.top == 58)
        #expect(frame.origin == 106)
        #expect(frame.height == 826)

        let initial = PublicHeadFrame(viewport: viewport, safeTop: 118, bottomInset: 34, barBottom: nil)
        #expect(initial.top == 70)
        #expect(initial.origin == 118)
    }

    @Test(arguments: [nil, 0, -12, 58, 167, 900] as [CGFloat?])
    func anUnusableToolbarBottomFallsBackToTheNavigationSafeArea(barBottom: CGFloat?) {
        let frame = PublicHeadFrame(viewport: CGRect(x: 0, y: 0, width: 402, height: 840), safeTop: 122,
                                    bottomInset: 34, barBottom: barBottom)
        #expect(frame.top == 122)
    }

    @Test func theToolbarBottomCanSitAboveTheNavigationSafeArea() {
        let frame = PublicHeadFrame(viewport: CGRect(x: 0, y: 0, width: 402, height: 840), safeTop: 122,
                                    bottomInset: 34, barBottom: 106)
        #expect(frame.top == 106)
    }

    @Test func slowReleaseSettlesOnTheNearestDetent() {
        #expect(head.settle(depth: 200, velocity: 0) == .compact)
        #expect(head.settle(depth: 250, velocity: 0) == .medium)
        #expect(head.settle(depth: 560, velocity: 120) == .expanded)
        #expect(head.settle(depth: 640, velocity: -300) == .expanded)
    }

    @Test func flickGoesToTheNextDetentTheWayTheFingerWent() {
        #expect(head.settle(depth: 100, velocity: 600) == .medium)
        #expect(head.settle(depth: 450, velocity: 600) == .expanded)
        #expect(head.settle(depth: 450, velocity: -600) == .medium)
        #expect(head.settle(depth: 600, velocity: -1_200) == .medium)
    }

    @Test func aHardThrowFromCompactSkipsMediumForExpanded() {
        #expect(head.settle(depth: 100, velocity: 1_200) == .medium)
        #expect(head.settle(depth: 100, velocity: 2_800) == .expanded)
        #expect(head.settle(depth: 40, velocity: 20_000) == .expanded)
    }

    @Test func aHardThrowFromExpandedSkipsMediumForCompact() {
        #expect(head.settle(depth: 600, velocity: -2_800) == .compact)
        #expect(head.settle(depth: 620, velocity: -20_000) == .compact)
    }

    @Test func flickPastTheEndStaysOnTheEndDetent() {
        #expect(head.settle(depth: 680, velocity: 900) == .expanded)
        #expect(head.settle(depth: 20, velocity: -900) == .compact)
    }

    @Test func headWithoutExpandedInstrumentStopsAtMedium() {
        let short = PublicHeadGeometry(mediumHeight: 400, expandedHeight: 0, top: 106, screen: 874)
        #expect(short.detents == [.compact, .medium])
        #expect(short.settle(depth: 600, velocity: 900) == .medium)
        #expect(short.depth(.expanded) == 428)
    }

    @Test func expandedInstrumentTallerThanTheScreenIsCutToTheDeepestShare() {
        let tall = PublicHeadGeometry(mediumHeight: 400, expandedHeight: 900, top: 106, screen: 1_000)
        #expect(abs(tall.expandedShown - 786) < 0.001)
        #expect(abs(tall.depth(.expanded) - 814) < 0.001)
    }

    @Test func dragFollowsTheFingerBetweenTheEndsAndStretchesPastThem() {
        #expect(head.dragged(from: 428, by: 100) == 528)
        #expect(head.dragged(from: 428, by: -300) == 128)
        let over = head.dragged(from: 628, by: 10_000)
        #expect(over > 628 && over < 628 + 110)
        let under = head.dragged(from: 28, by: -10_000)
        #expect(under < 28 && under > 28 - 110)
    }

    @Test func barRollsAndPageDimsBetweenCompactAndMedium() {
        #expect(head.progress(28) == 0)
        #expect(head.progress(228) == 0.5)
        #expect(head.progress(428) == 1)
        #expect(head.progress(628) == 1)
    }

    @Test func instrumentsCrossFadeOverTheFirstPartOfTheWayToExpanded() {
        #expect(head.swap(428) == 0)
        #expect(head.swap(488) == 0.5)
        #expect(head.swap(548) == 1)
        #expect(head.swap(628) == 1)
    }

    @Test func frostComesInAsTheInstrumentLeavesItsRestUnderTheBar() {
        #expect(head.frost(at: 428) == PublicHeadFrostBand(depth: 72, height: 0, strength: 0))
        #expect(head.frost(at: 414) == PublicHeadFrostBand(depth: 72, height: 72, strength: 0.5))
        #expect(head.frost(at: 400) == PublicHeadFrostBand(depth: 72, height: 72, strength: 1))
        #expect(head.frost(at: 36) == PublicHeadFrostBand(depth: 72, height: 8, strength: 1))
    }

    @Test func frostStaysWithinTheOpeningAndTheTunedBandDuringExpandedScroll() {
        #expect(head.frost(at: 28, scrollRise: 200) == PublicHeadFrostBand(depth: 72, height: 0, strength: 0))
        #expect(head.frost(at: 628, scrollRise: 0) == PublicHeadFrostBand(depth: 72, height: 0, strength: 0))
        #expect(head.frost(at: 628, scrollRise: 14) == PublicHeadFrostBand(depth: 72, height: 72, strength: 0.5))
        #expect(head.frost(at: 488, scrollRise: 14, scrollShare: head.swap(488))
                == PublicHeadFrostBand(depth: 72, height: 72, strength: 0.25))
        #expect(head.frost(at: 428, scrollRise: 14, scrollShare: head.swap(428))
                == PublicHeadFrostBand(depth: 72, height: 0, strength: 0))
        #expect(head.frost(at: 228, band: 0) == PublicHeadFrostBand(depth: 0, height: 0, strength: 0))
    }

    @Test func frostFadeFinishesWithinTheVisibleOpening() {
        #expect(head.frost(at: 28).depth == 0)
        #expect(head.frost(at: 46).depth == 18)
        #expect(head.frost(at: 66).depth == 38)
        #expect(head.frost(at: 120).depth == 72)
    }

    @Test func instrumentRidesTheFootOutThenHoldsWhileTheFootRevealsTheRest() {
        #expect(head.window(28) == 0)
        #expect(head.window(228) == 200)
        #expect(head.slide(228) == -200)
        #expect(head.slide(428) == 0)
        #expect(head.window(528) == 500)
        #expect(head.slide(528) == 0)
        #expect(head.window(1_000) == 600)
    }

    @Test func theDrumTurnsToTheWordmarkOnceTheDrawerHeadsOpen() {
        let model = PublicHeadModel()
        model.mediumHeight = 400
        model.expandedHeight = 600
        model.frame = PublicHeadFrame(viewport: CGRect(x: 0, y: 0, width: 402, height: 874), safeTop: 106,
                                      bottomInset: 0, barBottom: 106)
        #expect(!model.showsTitle)
        model.held = 220
        #expect(!model.showsTitle)
        model.held = 236
        #expect(model.showsTitle)
        model.held = nil
        model.detent = .medium
        #expect(model.showsTitle)
        model.detent = .compact
        #expect(!model.showsTitle)
    }

    @Test func aDrumFaceAtRestDrawsAtItsOwnSizeAndRisesAsItTurnsAway() {
        let size = CGSize(width: 258, height: 30)
        #expect(PublicHeadDrumProjection(radians: 0, depth: 22).effectValue(size: size).isIdentity)

        let turning = PublicHeadDrumProjection(radians: .pi / 4, depth: 22).effectValue(size: size)
        let center = CGPoint(x: 129, y: 15)
        let w = turning.m13 * center.x + turning.m23 * center.y + turning.m33
        let x = (turning.m11 * center.x + turning.m21 * center.y + turning.m31) / w
        let y = (turning.m12 * center.x + turning.m22 * center.y + turning.m32) / w
        #expect(abs(x - 129) < 0.001)
        #expect(y < 15 - 14)
    }

    @Test func scrimVeilAndLampSpillScaleSmoothlyAcrossAllThreeDetents() {
        #expect(head.scrimOpacity(28) == 0)
        #expect(abs(head.scrimOpacity(428) - 0.30) < 0.0001)
        #expect(abs(head.scrimOpacity(628) - 0.40) < 0.0001)
        #expect(abs(head.scrimOpacity(528) - 0.35) < 0.0001)

        #expect(head.veilBlur(28) == 0)
        #expect(abs(head.veilBlur(428) - 5) < 0.0001)
        #expect(abs(head.veilBlur(628) - 8) < 0.0001)
        #expect(abs(head.veilBlur(528) - 6.5) < 0.0001)

        let compactSpill = head.lampSpill(28, armed: false, glinting: false, reduceMotion: false)
        #expect(compactSpill == PublicLampSpill(width: 220, height: 30, opacity: 0.14))

        let openSpill = head.lampSpill(428, armed: false, glinting: false, reduceMotion: false)
        #expect(openSpill == PublicLampSpill(width: 260, height: 40, opacity: 0.20))

        let armedSpill = head.lampSpill(28, armed: true, glinting: false, reduceMotion: false)
        #expect(armedSpill.opacity > compactSpill.opacity)

        let glintSpill = head.lampSpill(428, armed: false, glinting: true, reduceMotion: false)
        #expect(glintSpill.opacity > openSpill.opacity)

        let reducedSpill = head.lampSpill(428, armed: true, glinting: true, reduceMotion: true)
        #expect(reducedSpill == PublicLampSpill(width: 260, height: 40, opacity: 0.20))
    }
}
