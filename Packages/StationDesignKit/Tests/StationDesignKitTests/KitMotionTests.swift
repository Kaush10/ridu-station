import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import StationDesignKit

struct KitMotionTests {
    private func path(_ settle: PublicHeadSettle, from: CGFloat, to: CGFloat) -> [CGFloat] {
        stride(from: 0.0, through: 1.5, by: 1.0 / 240).map { settle.depth(from: from, to: to, after: $0) }
    }

    @Test(arguments: [0, 600, 3_000, 20_000] as [CGFloat])
    func aReleaseIntoExpandedGivesALittleAndLandsOnIt(velocity: CGFloat) {
        for from in [428, 600, 627] as [CGFloat] {
            let settle = PublicHeadSettle(from: from, to: 628, velocity: velocity, endStop: true, reduceMotion: false)
            let depths = path(settle, from: from, to: 628)
            #expect(depths.max()! < 628 + 20)
            #expect(abs(depths.last! - 628) < 0.5)
        }
    }

    @Test(arguments: [0, -600, -3_000, -20_000] as [CGFloat])
    func aReleaseIntoCompactGivesALittleAndLandsOnIt(velocity: CGFloat) {
        let settle = PublicHeadSettle(from: 300, to: 28, velocity: velocity, endStop: true, reduceMotion: false)
        let depths = path(settle, from: 300, to: 28)
        #expect(depths.min()! > 28 - 20)
        #expect(abs(depths.last! - 28) < 0.5)
    }

    @Test func aSlowReleaseAtTheEndStopKeepsTheFingersSpeed() {
        let settle = PublicHeadSettle(from: 428, to: 628, velocity: 1_000, endStop: true, reduceMotion: false)
        #expect(settle == .spring(PublicMotion.headStop, unitVelocity: 5))
    }

    @Test func theMiddleDetentKeepsTheSpringAndTheFingersSpeed() {
        let settle = PublicHeadSettle(from: 128, to: 428, velocity: 900, endStop: false, reduceMotion: false)
        #expect(settle == .spring(Spring(response: 0.46, dampingRatio: 0.70), unitVelocity: 3))
    }

    @Test func aFlickAwayFromTheTargetCarriesNoSpeed() {
        let settle = PublicHeadSettle(from: 400, to: 428, velocity: -900, endStop: false, reduceMotion: false)
        #expect(settle == .spring(PublicMotion.headSpring, unitVelocity: 0))
    }

    @Test func reduceMotionLandsTheDrawerAtOnceAndFades() {
        let settle = PublicHeadSettle(from: 28, to: 428, velocity: 2_000, endStop: false, reduceMotion: true)
        #expect(settle == .reducedMotion)
        #expect(settle.depth(from: 28, to: 428, after: 0) == 428)
        #expect(settle.animation == Animation.easeInOut(duration: 0.2))
    }

    @Test func reduceMotionTurnsANumberRollIntoAFade() {
        #expect(PublicMotion.reducedToFade(PublicMotion.number, true) == Animation.easeInOut(duration: 0.2))
        #expect(PublicMotion.reducedToFade(PublicMotion.number, false) == PublicMotion.number)
    }

    @Test func onlyATouchThatMovesTheDrawerToAnotherDetentLands() {
        #expect(PublicHeadSettle.earnsDetentHaptic(from: .compact, to: .medium, touched: true))
        #expect(PublicHeadSettle.earnsDetentHaptic(from: .expanded, to: .compact, touched: true))
        #expect(!PublicHeadSettle.earnsDetentHaptic(from: .compact, to: .medium, touched: false))
        #expect(!PublicHeadSettle.earnsDetentHaptic(from: .medium, to: .medium, touched: true))
    }

    @Test func onlyTheTopDrawerAttachesDetentFeedback() throws {
        let sources = PublicBoundaryTests.packageRoot.appending(path: "Sources/StationDesignKit")
        let head = try String(contentsOf: sources.appending(path: "PublicHead.swift"), encoding: .utf8)
        let drawer = try String(contentsOf: sources.appending(path: "StationDrawer.swift"), encoding: .utf8)
        #expect(head.contains(/\.sensoryFeedback\(\s*PublicHaptics\.detent,\s*trigger:\s*model\.landed\s*\)/))
        #expect(head.contains(/\.sensoryFeedback\(\s*PublicHaptics\.detentCrossed,\s*trigger:\s*model\.crossed\s*\)/))
        #expect(head.contains(/\.sensoryFeedback\(\s*PublicHaptics\.drawerArmed,\s*trigger:\s*model\.armed\s*\)/))
        #expect(!drawer.contains(".sensoryFeedback"))
        #expect(!drawer.contains("PublicHaptics"))
    }

    @Test func draggingTheTopDrawerArmsAndTicksAtTheDetent() {
        let head = PublicHeadModel()
        head.mediumHeight = 400
        head.expandedHeight = 600
        head.frame = PublicHeadFrame(viewport: CGRect(x: 0, y: 0, width: 402, height: 874),
                                     safeTop: 106, bottomInset: 34, barBottom: 106)

        head.hold(40, fromCompact: true, reduceMotion: true)
        #expect(!head.armed)
        #expect(head.crossed == 0)

        head.hold(100, fromCompact: true, reduceMotion: true)
        #expect(head.armed)
        #expect(head.crossed == 0)

        head.hold(440, fromCompact: true, reduceMotion: true)
        #expect(head.crossed == 1)
        head.hold(460, fromCompact: true, reduceMotion: true)
        #expect(head.crossed == 1)

        head.hold(420, fromCompact: false, reduceMotion: true)
        #expect(!head.armed)
        #expect(head.crossed == 2)
    }

    @Test func theTopDrawerTicksOnLandingEvenWithReduceMotion() async throws {
        let head = PublicHeadModel()
        head.scheduleLanding(after: 1, reduceMotion: false)
        let interruptedLanding = try #require(head.landingTask)
        interruptedLanding.cancel()
        await interruptedLanding.value
        #expect(head.landed == 0)

        head.scheduleLanding(after: 0, reduceMotion: true)
        let landing = try #require(head.landingTask)
        await landing.value
        #expect(head.landed == 1)
        #expect(head.flashes == 0)
    }

    @Test func aFingerCatchesTheDrawerWhereItIsDrawn() {
        let model = PublicHeadModel()
        let start = ContinuousClock.now
        let open = PublicHeadSettle(from: 28, to: 428, velocity: 0, endStop: false, reduceMotion: false)
        model.depth = 428
        model.flights = [PublicHeadFlight(settle: open, from: 28, to: 428, start: start)]
        #expect(model.presented(at: start) == 28)
        let midway = model.presented(at: start + .milliseconds(120))
        #expect(midway > 100 && midway < 400)
        #expect(model.presented(at: start + .seconds(3)) == 428)
    }

    @Test func aTapThatTurnsTheDrawerMidFlightStartsFromWhereItIs() {
        let model = PublicHeadModel()
        let start = ContinuousClock.now, turn = start + .milliseconds(80)
        let open = PublicHeadSettle(from: 28, to: 428, velocity: 0, endStop: false, reduceMotion: false)
        let close = PublicHeadSettle(from: 428, to: 28, velocity: 0, endStop: true, reduceMotion: false)
        model.flights = [PublicHeadFlight(settle: open, from: 28, to: 428, start: start)]
        model.depth = 428
        let before = model.presented(at: turn)
        model.flights.append(PublicHeadFlight(settle: close, from: 428, to: 28, start: turn))
        model.depth = 28
        #expect(abs(model.presented(at: turn) - before) < 0.001)
        #expect(abs(model.presented(at: start + .seconds(3)) - 28) < 0.001)
    }

    @Test func aHeldDrawerIsWhereTheFingerIs() {
        let model = PublicHeadModel()
        model.held = 250
        model.flights = [PublicHeadFlight(settle: .reducedMotion, from: 28, to: 428, start: .now)]
        #expect(model.presented(at: .now) == 250)
    }

    @Test func landingDelayTracksFirstCrossingAtMediumAndOnePointAtHardStops() {
        let medium = PublicHeadSettle(from: 28, to: 428, velocity: 0, endStop: false, reduceMotion: false)
        let mediumLanding = medium.landingDelay(from: 28, to: 428)
        #expect(mediumLanding > 0.12 && mediumLanding < 0.45)
        #expect(medium.depth(from: 28, to: 428, after: mediumLanding) >= 428)

        let fastMedium = PublicHeadSettle(from: 28, to: 428, velocity: 1_600, endStop: false, reduceMotion: false)
        #expect(fastMedium.landingDelay(from: 28, to: 428) < mediumLanding)

        let hardStop = PublicHeadSettle(from: 428, to: 28, velocity: 0, endStop: true, reduceMotion: false)
        let hardLanding = hardStop.landingDelay(from: 428, to: 28)
        #expect(hardLanding > 0.1 && hardLanding < 0.9)
        #expect(abs(hardStop.depth(from: 428, to: 28, after: hardLanding) - 28) <= 1.0)

        let reduced = PublicHeadSettle(from: 28, to: 428, velocity: 0, endStop: false, reduceMotion: true)
        #expect(reduced.landingDelay(from: 28, to: 428) == 0)
        #expect(medium.landingDelay(from: 428, to: 428) == 0)
    }

    @Test(arguments: [1.0, 1.5, 2.5] as [Double])
    func criticallyDampedAndOverdampedImpulsesPeakCleanly(dampingRatio: Double) {
        let impulse = PublicImpulse(response: 0.32, dampingRatio: dampingRatio, peak: 0.12)
        #expect(impulse.startVelocity.isFinite)
        #expect(impulse.startVelocity > 0)
        let samples = stride(from: 0.0, through: 3.0, by: 1.0 / 2_000).map {
            impulse.spring.value(target: 0.0, initialVelocity: impulse.startVelocity, time: $0)
        }
        #expect(abs((samples.max() ?? 0) - impulse.peak) / impulse.peak < 0.01)
        #expect(abs(samples.last ?? 1) < impulse.peak * 0.01)
    }

    @Test func nearCriticalUndampedAndInvalidImpulseParametersStayFinite() {
        let undamped = PublicImpulse(response: 0.32, dampingRatio: 0, peak: 0.12)
        #expect(abs(undamped.startVelocity - (0.12 * 2 * Double.pi / 0.32)) < 1e-9)

        let justUnder = PublicImpulse(response: 0.32, dampingRatio: 1 - 1e-10, peak: 0.12)
        let critical = PublicImpulse(response: 0.32, dampingRatio: 1, peak: 0.12)
        let justOver = PublicImpulse(response: 0.32, dampingRatio: 1 + 1e-10, peak: 0.12)
        #expect(abs(justUnder.startVelocity - critical.startVelocity) < 1e-6)
        #expect(abs(justOver.startVelocity - critical.startVelocity) < 1e-6)

        let invalid: [PublicImpulse] = [
            PublicImpulse(response: 0, dampingRatio: 0.5, peak: 0.12),
            PublicImpulse(response: -0.3, dampingRatio: 0.5, peak: 0.12),
            PublicImpulse(response: .nan, dampingRatio: 0.5, peak: 0.12),
            PublicImpulse(response: .infinity, dampingRatio: 0.5, peak: 0.12),
            PublicImpulse(response: 0.32, dampingRatio: -0.2, peak: 0.12),
            PublicImpulse(response: 0.32, dampingRatio: .nan, peak: 0.12),
            PublicImpulse(response: 0.32, dampingRatio: .infinity, peak: 0.12),
            PublicImpulse(response: 0.32, dampingRatio: 0.5, peak: .nan),
            PublicImpulse(response: 0.32, dampingRatio: 0.5, peak: .infinity),
            PublicImpulse(response: 0.32, dampingRatio: 0.5, peak: -.infinity),
            PublicImpulse(response: 0.32, dampingRatio: 0.5, peak: 0),
        ]
        for impulse in invalid {
            #expect(impulse.startVelocity == 0)
        }
        #expect(PublicImpulse.startVelocity(response: 1e-308, dampingRatio: 1.0, peak: 1.0) == 0)
        #expect(PublicImpulse.startVelocity(response: 0.32, dampingRatio: 1e200, peak: 1.0).isFinite)
    }

    /// 08.14: a jump presents its sheet when a head closing from medium or expanded has landed on compact.
    @Test func aJumpWaitsUntilAClosingHeadHasLanded() {
        let landing = PublicMotion.headLanding(reduceMotion: false)
        #expect(landing > 0.1 && landing < 0.9)
        for open in [CGFloat(220), 428, 640] {
            let close = PublicHeadSettle(from: open, to: 28, velocity: 0, endStop: true, reduceMotion: false)
            #expect(abs(close.depth(from: open, to: 28, after: landing) - 28) <= 1.0)
            #expect(abs(close.depth(from: open, to: 28, after: landing * 0.5) - 28) > 1.0)
        }
        #expect(PublicMotion.headLanding(reduceMotion: true) == 0)
    }
}
