#if DEBUG || TESTFLIGHT
import Foundation
@testable import StationPublicUI
import Testing

struct VisorHatchScriptTests {
    @Test func coldBootRunsFromSleepingGlassToInsideToday() {
        let script = VisorScript.coldBoot
        let start = script.pose(at: 0)
        #expect(start.level == 0 && start.swing == 0 && start.zoom == 1)
        let end = script.pose(at: script.duration)
        #expect(end.swing == 105)
        #expect(end.arrival == 1)
        #expect(script.duration > 1.0 && script.duration < 1.3)
    }

    @Test func theClipLetsGoAfterTheGlanceAndBeforeTheDoorMoves() throws {
        let script = VisorScript.coldBoot
        let click = try #require(script.click)
        #expect(script.pose(at: click).glance == 1)
        #expect(script.pose(at: click).pop == 0)
        let doorStarts = script.time(where: \.swing, reaches: 0.5)
        #expect(doorStarts > click)
        #expect(script.pose(at: doorStarts).pop > 0.95)
    }

    @Test func fastPopOpensWithinAboutHalfASecond() throws {
        let script = VisorScript.fastPop
        #expect(script.duration <= 0.45)
        #expect(try #require(script.click) < 0.1)
        #expect(script.pose(at: script.duration).arrival == 1)
    }

    @Test func reduceMotionCrossfadesWithoutMovingTheCamera() {
        let end = VisorScript.crossfade.pose(at: VisorScript.crossfade.duration)
        #expect(end.zoom == 1 && end.swing == 0)
        #expect(end.arrival == 1)
    }

    @Test func powerOnLeavesASettledAwakeFace() {
        let end = VisorScript.powerOn.pose(at: VisorScript.powerOn.duration)
        #expect(end.level == 1 && end.expand == 1 && end.blink == 0)
        #expect(end.swing == 0 && end.pop == 0)
    }

    @Test func eachLaunchPhaseFreezesOnItsMoment() {
        let script = VisorScript.coldBoot
        let poweron = script.pose(at: VisorPhase.poweron.time)
        #expect(poweron.ignite > 0.9 && poweron.expand < 0.3)
        let unbuckle = script.pose(at: VisorPhase.unbuckle.time)
        #expect(unbuckle.pop > 0.9 && unbuckle.glance == 1 && unbuckle.swing == 0)
        let midswing = script.pose(at: VisorPhase.midswing.time)
        #expect(abs(midswing.swing - 55) < 1)
        let zoom = script.pose(at: VisorPhase.zoom.time)
        #expect(zoom.zoom > 1.5 && zoom.arrival < 1)
    }

    @Test func launchArgumentsPickFinishPhaseAndHUD() {
        #expect(VisorHatchLaunch(arguments: ["app"]) == nil)
        #expect(VisorHatchLaunch(arguments: ["app", "-visorHatchLab"]) == VisorHatchLaunch())
        let light = VisorHatchLaunch(arguments: ["app", "-visorHatchLab", "-visorMode", "light", "-visorPhase", "midswing",
                                                 "-visorHideHUD"])
        #expect(light == VisorHatchLaunch(finish: .light, phase: .midswing, hidesHUD: true))
        let unknown = VisorHatchLaunch(arguments: ["app", "-visorHatchLab", "-visorMode", "gold", "-visorPhase"])
        #expect(unknown == VisorHatchLaunch())
    }

    @Test func gazeEasesTowardTheTouchWithoutJumping() {
        var gaze = VisorGaze()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        gaze.retarget(to: CGPoint(x: 1, y: 0), at: start)
        #expect(gaze.value(at: start).x == 0)
        let soon = gaze.value(at: start.addingTimeInterval(0.1)).x
        #expect(soon > 0.3 && soon < 0.9)
        #expect(gaze.value(at: start.addingTimeInterval(2)).x > 0.999)
    }
}
#endif
