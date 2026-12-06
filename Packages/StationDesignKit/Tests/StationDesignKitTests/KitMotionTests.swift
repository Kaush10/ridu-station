import CoreGraphics
import SwiftUI
import Testing
@testable import StationDesignKit

struct KitMotionTests {
    private func path(_ settle: PublicHeadSettle, from: CGFloat, to: CGFloat) -> [CGFloat] {
        stride(from: 0.0, through: 1.5, by: 1.0 / 240).map { settle.depth(from: from, to: to, after: $0) }
    }

    /// Elastic lets the end stops give a little, never as much as the lip row, however hard the flick.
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
}
