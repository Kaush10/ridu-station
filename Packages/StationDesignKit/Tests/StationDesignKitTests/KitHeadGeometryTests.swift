import CoreGraphics
import os
import SwiftUI
import Testing
@testable import StationDesignKit

struct KitHeadGeometryTests {
    let head = PublicHeadGeometry(mediumHeight: 400, expandedHeight: 600, top: 106, screen: 874)

    @Test func sidebarTravelKeepsTheSameHeadFrame() {
        func frame(_ x: CGFloat, y: CGFloat = 0, width: CGFloat = 402) -> PublicHeadFrame {
            PublicHeadFrame(viewport: CGRect(x: x, y: y, width: width, height: 840),
                            safeTop: 106, bottomInset: 34, barBottom: 106)
        }
        #expect(frame(0) == frame(300))
        #expect(frame(0) != frame(0, y: 10))
        #expect(frame(0) != frame(0, width: 440))
    }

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

    // The readout went missing from Today's bar: a head draws once before its viewport is measured, and that pass put
    // the drum in the bar at zero width.
    @Test func theDrumNeverEntersTheBarAtZeroWidth() {
        #expect(PublicHeadModel().frame.drumWidth(trailingItems: 1) == nil)
        func width(_ viewport: CGFloat, trailingItems: Int) -> CGFloat? {
            PublicHeadFrame(viewport: CGRect(x: 0, y: 0, width: viewport, height: 840), safeTop: 106, bottomInset: 34,
                            barBottom: nil).drumWidth(trailingItems: trailingItems)
        }
        #expect(width(402, trailingItems: 1) == 258)
        #expect(width(440, trailingItems: 1) == 296)
        #expect(width(402, trailingItems: 0) == 258)
        #expect(width(402, trailingItems: 2) == 146)
    }

    @Test func theToolbarBottomCanSitAboveTheNavigationSafeArea() {
        let frame = PublicHeadFrame(viewport: CGRect(x: 0, y: 0, width: 402, height: 840), safeTop: 122,
                                    bottomInset: 34, barBottom: 106)
        #expect(frame.top == 106)
    }

    /// Paper 03.3: a Go to row the window draws down to the lip takes its own taps there; the lip keeps its row and
    /// the reach below it, and a closed head's lip still reaches up for a 44-pt target.
    @Test func anOpenLipLeavesTheWindowAboveItsRowToTheWindow() {
        let lipRow = CGRect(x: 119, y: 776, width: 164, height: 28)
        let open = LipTarget(open: true).path(in: lipRow)
        let closed = LipTarget(open: false).path(in: lipRow)

        #expect(!open.contains(CGPoint(x: 200, y: 770)))
        #expect(!open.contains(CGPoint(x: 200, y: 775.5)))
        #expect(open.contains(CGPoint(x: 200, y: 776.5)))
        #expect(open.contains(CGPoint(x: 200, y: 811)))
        #expect(open.contains(CGPoint(x: 113, y: 790)))
        #expect(closed.contains(CGPoint(x: 200, y: 770)))
        #expect(closed.boundingRect.height == PublicMetric.tap)
        #expect(open.boundingRect.height == PublicHeadGeometry.lipRow + 8)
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

    @Test func compactRecedeLeavesThePageAloneWithoutReadingScrollGeometry() {
        var reads = 0
        func viewportBottom() -> CGFloat {
            reads += 1
            return 1.5
        }

        for depth: CGFloat in [0, 28] {
            let scale = head.recedeScale(at: depth, amount: 0.02)
            #expect(scale == 1)
            #expect(PublicHeadSlide.recedeAnchor(scale: scale, viewportBottom: viewportBottom) == .center)
        }
        #expect(reads == 0)

        let medium = head.recedeScale(at: 428, amount: 0.02)
        #expect(medium == 0.98)
        #expect(PublicHeadSlide.recedeAnchor(scale: medium, viewportBottom: viewportBottom) == UnitPoint(x: 0.5, y: 1.5))
        #expect(reads == 1)
        #expect(head.recedeScale(at: 628, amount: 0.02) == 0.97)
    }

    @Test func instrumentsCrossFadeOverTheFirstPartOfTheWayToExpanded() {
        #expect(head.swap(428) == 0)
        #expect(head.swap(488) == 0.5)
        #expect(head.swap(548) == 1)
        #expect(head.swap(628) == 1)
    }

    @Test func frostComesInAsTheInstrumentLeavesItsRestUnderTheBar() {
        #expect(head.frost(at: 428) == PublicHeadFrostBand(depth: 0, strength: 0))
        #expect(head.frost(at: 388) == PublicHeadFrostBand(depth: 72, strength: 0.5))
        #expect(head.frost(at: 348) == PublicHeadFrostBand(depth: 72, strength: 1))
        #expect(head.frost(at: 36) == PublicHeadFrostBand(depth: 8, strength: 1))
    }

    @Test func frostStaysWithinTheOpeningAndTheTunedBandDuringExpandedScroll() {
        #expect(head.frost(at: 28, scrollRise: 200) == PublicHeadFrostBand(depth: 0, strength: 0))
        #expect(head.frost(at: 628, scrollRise: 0) == PublicHeadFrostBand(depth: 0, strength: 0))
        #expect(head.frost(at: 628, scrollRise: 14) == PublicHeadFrostBand(depth: 72, strength: 0.5))
        #expect(head.frost(at: 488, scrollRise: 14) == PublicHeadFrostBand(depth: 72, strength: 0.5))
        #expect(head.frost(at: 228, band: 0) == PublicHeadFrostBand(depth: 0, strength: 0))
    }

    @Test func expandedScrollOnlyInvalidatesTheMaskDuringTheFrostRamp() {
        let model = PublicHeadModel()
        let maskChanges = OSAllocatedUnfairLock(initialState: 0)
        let chromeChanges = OSAllocatedUnfairLock(initialState: 0)
        withObservationTracking {
            _ = (model.geometry, model.shown, model.showsTitle)
        } onChange: {
            chromeChanges.withLock { $0 += 1 }
        }

        func observeMask() {
            withObservationTracking {
                _ = model.scrollRise
            } onChange: {
                maskChanges.withLock { $0 += 1 }
            }
        }

        func scroll(to offset: CGFloat) {
            model.scrollRise = PublicHeadGeometry.frostScrollRise(offset: offset, topInset: 12)
        }

        observeMask()
        for offset: CGFloat in [-20, -12, -11.5] { scroll(to: offset) }
        #expect(model.scrollRise == 0)
        #expect(maskChanges.withLock { $0 } == 0)

        scroll(to: -11.25)
        #expect(model.scrollRise == 0.75)
        #expect(maskChanges.withLock { $0 } == 1)

        observeMask()
        scroll(to: 16)
        #expect(model.scrollRise == 28)
        #expect(maskChanges.withLock { $0 } == 2)
        observeMask()
        for offset: CGFloat in [17, 40, 100] { scroll(to: offset) }
        #expect(maskChanges.withLock { $0 } == 2)

        scroll(to: -12)
        #expect(model.scrollRise == 0)
        #expect(maskChanges.withLock { $0 } == 3)
        #expect(chromeChanges.withLock { $0 } == 0)
    }

    @Test(arguments: [0, 0.75, 14, 28] as [CGFloat])
    func nativeFrostTracksTheShaderAlphaWithAndWithoutAnOverlappingFoot(rise: CGFloat) {
        for (open, foot) in [(600.0, 0.0), (400, 24), (95, 24), (80, 24), (48, 24), (24, 24),
                             (8, 1), (72, 3), (72.5, 1)] as [(CGFloat, CGFloat)] {
            let band = min(72, open)
            let frost = PublicHeadFrostBand(depth: rise == 0 ? 0 : band, strength: rise / 28)
            let stops = frost.maskStops(open: open, foot: foot).map {
                (position: $0.location * open, alpha: CGFloat($0.color.resolve(in: EnvironmentValues()).opacity))
            }
            #expect(stops.first?.position == 0)
            #expect(stops.last?.position == open)
            var maxError: CGFloat = 0
            for index in 0...1_000 {
                let y = open * CGFloat(index) / 1_000
                guard let end = stops.dropFirst().firstIndex(where: { $0.position >= y }) else {
                    Issue.record("Mask has no stop at or after \(y)")
                    break
                }
                let lower = stops[end - 1], upper = stops[end]
                let blend = upper.position > lower.position ? (y - lower.position) / (upper.position - lower.position) : 0
                let alpha = lower.alpha + blend * (upper.alpha - lower.alpha)
                let t = min(1, y / band)
                let smoothstep = t * t * (3 - 2 * t)
                let footAlpha = foot > 0 ? min(1, (open - y) / foot) : 1
                let shaderAlpha = footAlpha * (1 - (rise / 28) * (1 - smoothstep))
                maxError = max(maxError, abs(alpha - shaderAlpha))
            }
            #expect(maxError < 1.0 / 255, "Alpha error at opening \(open), foot \(foot)")
        }
    }

    @Test func frostFadeFinishesWithinTheVisibleOpening() {
        #expect(head.frost(at: 28).depth == 0)
        #expect(head.frost(at: 46).depth == 18)
        #expect(head.frost(at: 66).depth == 38)
        #expect(head.frost(at: 120).depth == 72)
    }

    @Test func instrumentSlidesPartOfTheWayWithTheFootThenHoldsWhileTheFootRevealsTheRest() {
        #expect(head.window(28) == 0)
        #expect(head.slide(28) == -140)
        #expect(head.window(228) == 200)
        #expect(head.slide(228) == -70)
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

    @Test func theDrumNeverShowsTheReadoutAndTheWordmarkTogether() {
        #expect(PublicHeadDrumFace.opacity(of: .readout, turn: 0) == 1)
        #expect(PublicHeadDrumFace.opacity(of: .title, turn: 1) == 1)
        // The spring runs past both ends.
        for turn in stride(from: -0.1, through: 1.1, by: 0.05) {
            let readout = PublicHeadDrumFace.opacity(of: .readout, turn: turn)
            let title = PublicHeadDrumFace.opacity(of: .title, turn: turn)
            #expect(min(readout, title) < 0.0001, "Both faces show at \(turn)")
        }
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
        #expect(head.veilBlur(128) == 2.1875)
        #expect(abs(head.veilBlur(428) - 5) < 0.0001)
        #expect(abs(head.veilBlur(628) - 8) < 0.0001)
        #expect(abs(head.veilBlur(528) - 6.5) < 0.0001)

        let compactSpill = head.lampSpill(28)
        #expect(compactSpill == PublicLampSpill(width: 220, height: 30, opacity: 0.14))

        let openSpill = head.lampSpill(428)
        #expect(openSpill == PublicLampSpill(width: 260, height: 40, opacity: 0.20))

        #expect(head.lampSpill(228) == PublicLampSpill(width: 240, height: 35, opacity: 0.17))
        #expect(head.lampSpill(628) == openSpill)
    }

    @Test func frostMaskStopsGuardZeroNegativeAndNonFiniteDimensions() {
        let cases: [(PublicHeadFrostBand, CGFloat, CGFloat)] = [
            (PublicHeadFrostBand(depth: 0, strength: 1), 100, 24),
            (PublicHeadFrostBand(depth: -10, strength: 0.5), 100, 24),
            (PublicHeadFrostBand(depth: .nan, strength: 0.5), 100, 24),
            (PublicHeadFrostBand(depth: .infinity, strength: 0.5), 100, 24),
            (PublicHeadFrostBand(depth: 72, strength: 1), 0, 24),
            (PublicHeadFrostBand(depth: 72, strength: 1), -20, 24),
            (PublicHeadFrostBand(depth: 72, strength: 1), .nan, 24),
            (PublicHeadFrostBand(depth: 72, strength: 1), .infinity, .nan),
            (PublicHeadFrostBand(depth: 72, strength: .nan), 100, 24),
            (PublicHeadFrostBand(depth: 200, strength: 1), 50, 10),
        ]
        let environment = EnvironmentValues()
        for (band, open, foot) in cases {
            let stops = band.maskStops(open: open, foot: foot)
            #expect(!stops.isEmpty)
            for stop in stops {
                #expect(stop.location.isFinite && stop.location >= 0 && stop.location <= 1)
                let opacity = stop.color.resolve(in: environment).opacity
                #expect(opacity.isFinite && opacity >= 0 && opacity <= 1)
            }
            for (earlier, later) in zip(stops, stops.dropFirst()) {
                #expect(earlier.location <= later.location)
            }
        }
        #expect(PublicHeadGeometry.rubber(.nan) == 0)
        #expect(PublicHeadGeometry.rubber(.infinity) == 0)
    }

    @Test func headSettleGuardsNonPositiveSpeedAndExtremeHorizons() {
        #expect(PublicHeadSettle.clampedSpeed(0) == PublicHeadSettle.minSpeed)
        #expect(PublicHeadSettle.clampedSpeed(-2) == PublicHeadSettle.minSpeed)
        #expect(PublicHeadSettle.clampedSpeed(.nan) == 1.0)
        #expect(PublicHeadSettle.clampedSpeed(.infinity) == 1.0)
        #expect(PublicHeadSettle.clampedSpeed(0.5) == 0.5)

        #expect(PublicHeadSettle.stepCount(forHorizon: 0) == PublicHeadSettle.minSteps)
        #expect(PublicHeadSettle.stepCount(forHorizon: -5) == PublicHeadSettle.minSteps)
        #expect(PublicHeadSettle.stepCount(forHorizon: .nan) == PublicHeadSettle.minSteps)
        #expect(PublicHeadSettle.stepCount(forHorizon: -.infinity) == PublicHeadSettle.minSteps)
        #expect(PublicHeadSettle.stepCount(forHorizon: .infinity) == PublicHeadSettle.maxSteps)
        #expect(PublicHeadSettle.stepCount(forHorizon: 1e20) == PublicHeadSettle.maxSteps)
        #expect(PublicHeadSettle.stepCount(forHorizon: 1.0) == 240)

        let settle = PublicHeadSettle(from: 28, to: 428, velocity: 0, endStop: false, reduceMotion: false)
        let baseline = settle.landingDelay(from: 28, to: 428, speed: 1.0)
        let zeroSpeed = settle.landingDelay(from: 28, to: 428, speed: 0)
        let negativeSpeed = settle.landingDelay(from: 28, to: 428, speed: -3)
        let nanSpeed = settle.landingDelay(from: 28, to: 428, speed: .nan)
        #expect(zeroSpeed.isFinite && abs(zeroSpeed - baseline / PublicHeadSettle.minSpeed) < 1e-9)
        #expect(negativeSpeed == zeroSpeed)
        #expect(nanSpeed == baseline)

        let hugeSpring = PublicHeadSettle.spring(Spring(response: 10_000, dampingRatio: 0.5), unitVelocity: 0)
        let hugeDelay = hugeSpring.landingDelay(from: 28, to: 428, speed: 1.0)
        #expect(hugeDelay.isFinite && hugeDelay >= 0)

        let badInput = PublicHeadSettle(from: .nan, to: 428, velocity: .infinity, endStop: true, reduceMotion: false)
        #expect(badInput.landingDelay(from: .nan, to: 428, speed: 1.0) == 0)
    }
}
