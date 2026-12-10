#if DEBUG || TESTFLIGHT
import Foundation
import Metal
@testable import StationPublicUI
import Testing

struct VisorHatchScriptTests {
    @Test func fastPathRunsFromSleepingGlassToInsideTheAppInAboutHalfASecond() throws {
        let script = VisorScript.fastPath
        let start = script.pose(at: 0)
        #expect(start.level == 0 && start.swing == 0 && start.zoom == 1)
        let end = script.pose(at: script.duration)
        #expect(end.swing == 105)
        #expect(end.arrival == 1)
        #expect(script.duration <= 0.56)
        let click = try #require(script.click)
        #expect(script.pose(at: click).glance == 1)
        // The clip presses in (anticipation) before it pops, and the door waits for the pop.
        #expect(script.pose(at: click).pop < 0)
        let doorStarts = script.time(where: \.swing, reaches: 0.5)
        #expect(doorStarts > click)
        #expect(script.pose(at: doorStarts).pop > 0.5)
    }

    @Test func fastPathIsOnlyIgnitionBeforeTheCommitPoint() {
        let commit = VisorScript.fastPath.pose(at: VisorBootChoreography.commit)
        #expect(commit.blink == 0 && commit.glance == 0 && commit.pop == 0 && commit.swing == 0)
        #expect(commit.expand > 0.99 && commit.level >= 1)
    }

    @Test func payoffPerksWithinTheFirst120Milliseconds() {
        let perk = VisorScript.payoff.pose(at: 0.06)
        #expect(perk.happy > 0.95)
        #expect(perk.hop < -0.03)
        #expect(VisorScript.payoff.pose(at: VisorScript.payoff.duration).arrival == 1)
    }

    @Test func reduceMotionCrossfadesWithoutMovingTheCamera() {
        let end = VisorScript.crossfade.pose(at: VisorScript.crossfade.duration)
        #expect(end.zoom == 1 && end.swing == 0)
        #expect(end.arrival == 1)
    }

    @Test func launchArgumentsPickFinishPhaseAndHUD() {
        #expect(VisorHatchLaunch(arguments: ["app"]) == nil)
        #expect(VisorHatchLaunch(arguments: ["app", "-visorHatchLab"]) == VisorHatchLaunch())
        let light = VisorHatchLaunch(arguments: ["app", "-visorHatchLab", "-visorMode", "light", "-visorPhase", "blink",
                                                 "-visorHideHUD"])
        #expect(light == VisorHatchLaunch(finish: .light, phase: .blink, hidesHUD: true))
        let unknown = VisorHatchLaunch(arguments: ["app", "-visorHatchLab", "-visorMode", "gold", "-visorPhase"])
        #expect(unknown == VisorHatchLaunch())
    }

    @Test func gazeSpringsTowardTheTouchWithoutJumping() {
        var gaze = VisorGaze()
        gaze.retarget(to: SIMD2(1, 0), at: 10)
        #expect(gaze.value(at: 10).x == 0)
        let soon = gaze.value(at: 10.1).x
        #expect(soon > 0.5 && soon < 0.95)
        #expect(gaze.value(at: 12).x > 0.999)
    }
}

struct VisorBootChoreographyTests {
    private let rig = VisorCharacterRig()

    @Test func cachedDataTakesTheFastPathAndOpensInUnder600Milliseconds() throws {
        var boot = VisorBootChoreography(start: 100)
        #expect(boot.phase(at: 100.05) == .igniting)
        boot.ready(at: 100.04)
        let opening = try #require(boot.opening)
        #expect(opening.kind == .fast && opening.at == 100)
        #expect(try #require(boot.end) - 100 <= 0.5601)
        #expect(boot.phase(at: 100.3) == .opening)
        #expect(boot.phase(at: 100.6) == .done)
        #expect(boot.frame(at: 100.56, rig: rig).pose.arrival == 1)
        #expect(abs(try #require(boot.click) - 100.28) < 0.001)
    }

    @Test func readinessBeforeTheFirstFrameStillTakesTheFastPath() {
        let boot = VisorBootChoreography(start: 5, readyAt: 4.2)
        #expect(boot.readyAt == 5)
        #expect(boot.opening?.kind == .fast)
    }

    @Test func slowDataWaitsInTheLivingLoopThenPaysOff() throws {
        var boot = VisorBootChoreography(start: 0)
        #expect(boot.phase(at: 0.6) == .waiting)
        boot.ready(at: 1.0)
        boot.ready(at: 1.4)
        let opening = try #require(boot.opening)
        #expect(opening.kind == .payoff && opening.at == 1.0)
        #expect(boot.phase(at: 0.9) == .waiting)
        #expect(boot.phase(at: 1.1) == .opening)
        let perk = boot.frame(at: 1.06, rig: rig)
        #expect(perk.pose.happy > 0.95)
        #expect(boot.frame(at: try #require(boot.end), rig: rig).pose.arrival == 1)
    }

    @Test func theWaitingLoopIsNeverStaticEyes() {
        let boot = VisorBootChoreography(start: 0)
        let frames = stride(from: 0.2, through: 1.45, by: 1.0 / 120).map { boot.frame(at: $0, rig: rig) }
        #expect(frames.map(\.face.blink).max() == 1)
        let xs = frames.map(\.face.gaze.x)
        #expect(xs.max()! - xs.min()! > 0.8)
        #expect(frames.contains { $0.face.sweep >= 0 })
        #expect(frames.contains { $0.face.curious > 0.3 })
        let levels = frames.map(\.level)
        #expect(levels.max()! - levels.min()! > 0.03)
    }

    @Test func aStallTurnsAmberThenTheCeilingOpensOntoOfflineData() throws {
        let boot = VisorBootChoreography(start: 0)
        #expect(boot.phase(at: 1.2) == .waiting)
        #expect(boot.phase(at: 1.8) == .stalled)
        #expect(boot.frame(at: 2.0, rig: rig).amber > 0.9)
        let opening = try #require(boot.opening)
        #expect(opening.kind == .payoff && opening.at == VisorBootChoreography.ceiling)
        #expect(try #require(boot.end) < 2.8)
        // The amber fades as the payoff begins.
        #expect(boot.frame(at: 2.35, rig: rig).amber == 0)
    }

    @Test func reduceMotionHoldsAStillFaceAndCrossfades() throws {
        var boot = VisorBootChoreography(start: 0, reduceMotion: true)
        #expect(boot.frame(at: 0.01, rig: rig) == VisorFrame())
        boot.ready(at: 0.5)
        #expect(boot.opening?.kind == .crossfade)
        let mid = boot.frame(at: 0.7, rig: rig)
        #expect(mid.pose.zoom == 1 && mid.pose.fade < 1)
        #expect(boot.phase(at: try #require(boot.end)) == .done)
    }

    @Test func aPokeBlinksAtTheFingerAndFollowsIt() {
        var rig = VisorCharacterRig()
        rig.touchBegan(at: SIMD2(1, -1), time: 3)
        #expect(rig.face(at: 3.07).blink == 1)
        let held = rig.face(at: 3.5)
        #expect(held.gaze.x > 0.95 && held.gaze.y < -0.95)
        rig.touchEnded(time: 3.5)
        #expect(rig.face(at: 4.2).gaze != held.gaze)
    }
}

struct VisorEyeTests {
    @Test func aShutEyeCollapsesItsHeightAndWidensWithAFullStroke() {
        let open = VisorEyes(pose: .awake, face: VisorFace())
        #expect(open.left.radii == VisorEye.openRadii)
        #expect(open.left.bow == 0)
        let shut = VisorEyes(pose: VisorPose(blink: 1), face: VisorFace())
        #expect(shut.left.radii.y == 0 && shut.right.radii.y == 0)
        #expect(abs(shut.left.radii.x - VisorEye.openRadii.x * VisorEye.closedStretch) < 1e-9)
        #expect(shut.left.bow > 0.05)
    }

    @Test func halfwayThroughABlinkTheLidIsHalfway() {
        let half = VisorEyes(pose: VisorPose(blink: 0.5), face: VisorFace())
        #expect(abs(half.left.radii.y - VisorEye.openRadii.y * 0.5) < 1e-9)
    }

    @Test func expressionsShapeTheEyes() {
        var curious = VisorFace()
        curious.curious = 1
        let eyes = VisorEyes(pose: .awake, face: curious)
        #expect(eyes.left.radii.y > VisorEye.openRadii.y)
        #expect(eyes.right.radii.y < VisorEye.openRadii.y * 0.7)
        var stalled = VisorFace()
        stalled.stalled = 1
        let drowsy = VisorEyes(pose: .awake, face: stalled)
        #expect(abs(drowsy.left.radii.y - VisorEye.openRadii.y * 0.5) < 1e-9)
        #expect(drowsy.left.tilt < 0 && drowsy.right.tilt > 0)
        let happy = VisorEyes(pose: VisorPose(happy: 1), face: VisorFace())
        #expect(happy.left.arc == 1)
    }
}

/// Renders the real shader offscreen and measures what it draws.
@MainActor
struct VisorShaderTests {
    private static let size = CGSize(width: 402, height: 874)
    private static let scale = 2.0

    private func render(_ frame: VisorFrame) throws -> (pixels: [UInt8], width: Int, height: Int) {
        let core = try #require(VisorRenderCore(colorFormat: .bgra8Unorm_srgb))
        let width = Int(Self.size.width * Self.scale), height = Int(Self.size.height * Self.scale)
        let uniforms = VisorUniforms(frame, size: Self.size, scale: Self.scale, finish: .dark, tilt: .zero, time: 0)
        return (try #require(core.snapshot(uniforms, width: width, height: height)), width, height)
    }

    /// Linear green light down one pixel column.
    private func column(_ image: (pixels: [UInt8], width: Int, height: Int), x: Int, rows: Range<Int>) -> [Double] {
        rows.map { y in
            let byte = Double(image.pixels[(y * image.width + x) * 4 + 1]) / 255
            return byte <= 0.04045 ? byte / 12.92 : pow((byte + 0.055) / 1.055, 2.4)
        }
    }

    /// Lengths of the runs of lit pixels, top to bottom.
    private func runs(_ values: [Double], above threshold: Double) -> [Int] {
        var runs: [Int] = []
        var current = 0
        for value in values {
            if value > threshold { current += 1 } else if current > 0 { runs.append(current); current = 0 }
        }
        if current > 0 { runs.append(current) }
        return runs
    }

    private func eyePixel(_ point: SIMD2<Double>) -> (x: Int, y: Int) {
        let (center, radius) = VisorUniforms.geometry(for: Self.size)
        let p = (center + point * 0.865 * radius) * Self.scale
        return (Int(p.x), Int(p.y))
    }

    @Test func closedEyesKeepTheOpenStrokeWeight() throws {
        let column = eyePixel(SIMD2(-0.459, 0)).x
        let top = eyePixel(SIMD2(0, -0.5)).y, bottom = eyePixel(SIMD2(0, 0.4)).y
        let open = try render(VisorFrame())
        let shut = try render(VisorFrame(pose: VisorPose(blink: 1)))
        let openRuns = runs(self.column(open, x: column, rows: top..<bottom), above: 0.6)
        let shutRuns = runs(self.column(shut, x: column, rows: top..<bottom), above: 0.6)
        // Open: the ring crosses the column twice. Shut: one lid.
        #expect(openRuns.count == 2)
        #expect(shutRuns.count == 1)
        let stroke = try #require(openRuns.first), lid = try #require(shutRuns.first)
        // About 14 pt of stroke at this size: never a sliver.
        #expect(stroke >= 20)
        #expect(Double(lid) >= Double(stroke) * 0.85)
        #expect(Double(lid) <= Double(stroke) * 1.3)
    }

    @Test func theUnlitDisplayShowsItsPhosphorRows() throws {
        let image = try render(VisorFrame())
        let x = eyePixel(SIMD2(0.02, 0.55)).x, y = eyePixel(SIMD2(0, 0.55)).y
        let values = column(image, x: x, rows: y..<(y + 40))
        let brightest = try #require(values.max()), darkest = try #require(values.min())
        #expect(brightest / darkest > 1.3)
    }
}

struct VisorColdLaunchTests {
    @Test func coldLaunchStaysOutOfLabsFixturesAndTests() {
        #expect(VisorColdLaunch.runs(arguments: ["app"], environment: [:], enabled: true))
        #expect(!VisorColdLaunch.runs(arguments: ["app"], environment: [:], enabled: false))
        for flag in ["-artLab", "-visorHatchLab", "-PublicFixture"] {
            #expect(!VisorColdLaunch.runs(arguments: ["app", flag, "today"], environment: [:], enabled: true))
        }
        #expect(!VisorColdLaunch.runs(arguments: ["app"], environment: ["XCTestConfigurationFilePath": "/x"], enabled: true))
    }
}
struct VisorHatchControllerTests {
    /// Draws frames at 120 Hz from wall time `from`.
    private func draw(_ controller: VisorHatchController, from: Double, seconds: Double) -> [VisorFrame] {
        stride(from: from, to: from + seconds, by: 1.0 / 120).map { now in
            defer { controller.didDraw(at: now) }
            return controller.frame(at: now)
        }
    }

    private func isFinite(_ eyes: VisorEyes) -> Bool {
        [eyes.left, eyes.right].allSatisfy { eye in
            [eye.center.x, eye.center.y, eye.radii.x, eye.radii.y, eye.bow, eye.tilt].allSatisfy(\.isFinite)
        }
    }

    // Build 20: a finger on the idle visor flooded it with lime. The touch was stamped in wall time while the
    // loop ran on its own clock, so the gaze spring evaluated exp(+huge) and the eye geometry went NaN for good.
    @Test func aPokeOnTheRestingVisorKeepsTheEyesFiniteAndLetsGo() throws {
        let controller = VisorHatchController()
        controller.rest()
        let wall = 400_000.0
        _ = draw(controller, from: wall, seconds: 1)
        controller.poke(at: [0.6, -0.4], began: true)
        let held = draw(controller, from: wall + 1, seconds: 0.4)
        controller.release()
        let after = draw(controller, from: wall + 1.4, seconds: 1.5)
        #expect((held + after).allSatisfy { isFinite($0.eyes) })
        // The eyes go to the finger while it is down, then the loop takes them back.
        #expect(try #require(held.last).face.gaze.x > 0.4)
        #expect(try #require(after.last).face.happy < 0.05)
    }

    @Test func aPokeDuringTheBootWaitStaysFinite() throws {
        let controller = VisorHatchController()
        controller.boot(ceiling: false)
        _ = draw(controller, from: 9_000, seconds: 0.6)
        controller.poke(at: [-0.5, 0.5], began: true)
        let frames = draw(controller, from: 9_000.6, seconds: 0.5)
        #expect(frames.allSatisfy { isFinite($0.eyes) })
        #expect(try #require(frames.last).face.gaze.x < -0.3)
    }

    // The real cold launch: a 600 ms main-thread stall right after the first frame carried wall time across the
    // whole fast path, so the door went from shut to wide open in one frame.
    @Test func aLaunchStallSlowsTheHatchInsteadOfTeleportingTheDoor() throws {
        let controller = VisorHatchController()
        controller.boot(readyAfter: 0)
        var frames = [controller.frame(at: 50)]
        controller.didDraw(at: 50)
        frames += draw(controller, from: 50.6, seconds: 2.5)
        let swings = frames.map(\.pose.swing)
        let steps = zip(swings, swings.dropFirst()).map { abs($1 - $0) }
        #expect(try #require(swings.max()) >= 100)
        let arrivals = frames.map(\.pose.arrival)
        let arrivalSteps = zip(arrivals, arrivals.dropFirst()).map { abs($1 - $0) }
        // Unclamped, the stall frame jumps straight to arrival 1 and swing 105: compare with the script's own pace.
        let script = VisorScript.fastPath
        let paced = stride(from: 0.0, through: script.duration, by: 1.0 / 120).map { script.pose(at: $0) }
        let pacedSwing = zip(paced, paced.dropFirst()).map { abs($1.swing - $0.swing) }.max() ?? 0
        let pacedArrival = zip(paced, paced.dropFirst()).map { abs($1.arrival - $0.arrival) }.max() ?? 0
        #expect(try #require(steps.max()) <= pacedSwing + 1e-6)
        #expect(try #require(arrivalSteps.max()) <= pacedArrival + 1e-6)
    }

    @Test func theDoorWaitsForTheAppToBeReadyAndItsFramesToBeCalm() {
        let controller = VisorHatchController()
        controller.frameInterval = 1.0 / 120
        controller.boot(ceiling: false)
        controller.ready()
        // Ready, but the main thread is still laying the app out: frames land 13–40 ms apart on a 120 Hz screen.
        var wall = 70.0
        func frame() -> Double? {
            _ = controller.frame(at: wall)
            controller.didDraw(at: wall)
            if case .boot(let boot?) = controller.playback { return boot.readyAt }
            return nil
        }
        for i in 0..<30 {
            #expect(frame() == nil)
            wall += i.isMultiple(of: 2) ? 0.04 : 0.0134
        }
        // Calm at 120 Hz: the door opens within a few frames.
        var opened: Double?
        for _ in 0..<12 {
            opened = opened ?? frame()
            wall += 1.0 / 120
        }
        #expect(opened != nil)
    }

    @Test func theClockFollowsTheDisplayButNeverJumpsMoreThanAThirtiethPerFrame() {
        var clock = VisorClock()
        let first = clock.advance(to: 10)
        #expect(first == nil)
        let stall = clock.advance(to: 10.6)
        #expect(abs((stall ?? 0) - 0.6) < 1e-9)
        #expect(abs(clock.time - 1.0 / 30) < 1e-9)
        clock.advance(to: 10.6 + 1.0 / 120)
        #expect(abs(clock.time - (1.0 / 30 + 1.0 / 120)) < 1e-9)
    }

    @Test func theCalmGateNeedsReadinessTheSettleAndFourQuietFrames() {
        var gate = VisorCalmGate()
        var opens: [Bool] = (0..<10).map { gate.frame(gap: 1.0 / 120, at: Double($0) / 120, interval: 1.0 / 120) }
        #expect(!opens.contains(true))
        gate.ready(at: 0.1)
        let quiet = 1.0 / 120
        let frames: [(gap: Double, at: Double)] = [(quiet, 0.11), (0.05, 0.2), (quiet, 0.21), (quiet, 0.22),
                                                   (quiet, 0.23), (quiet, 0.24)]
        opens = frames.map { gate.frame(gap: $0.gap, at: $0.at, interval: quiet) }
        // Ready at 0.1; settled from 0.18; the 50 ms frame resets the calm run, which completes on the fourth.
        #expect(opens == [false, false, false, false, false, true])
    }

    // The glass slab trace: catch-up frames a few ms apart after a 755 ms stall, then steady 120 Hz.
    @Test func catchUpFramesAfterAStallDoNotHoldTheDoorShut() {
        var gate = VisorCalmGate()
        gate.ready(at: 0)
        let interval = 1.0 / 120
        var time = 0.0
        var opened = false
        for gap in [0.755, 0.004, 0.003, 0.0045] + Array(repeating: interval, count: 6) {
            time += min(gap, 1.0 / 30)
            opened = gate.frame(gap: gap, at: time, interval: interval) || opened
        }
        #expect(opened)
    }

    @Test func theCalmGateFollowsA60HzDisplayButStillCatchesADroppedFrame() {
        var gate = VisorCalmGate()
        gate.ready(at: 0)
        let interval = 1.0 / 60
        var opens = (1...3).map { gate.frame(gap: interval, at: Double($0) * interval, interval: interval) }
        // A dropped frame at 60 Hz (33 ms) starts the count over; four steady frames then open.
        opens.append(gate.frame(gap: 2 * interval, at: 5 * interval, interval: interval))
        opens += (6...9).map { gate.frame(gap: interval, at: Double($0) * interval, interval: interval) }
        #expect(opens == [false, false, false, false, false, false, false, true])
    }
}
#endif

struct PublicLaunchReadinessTests {
    @Test func readinessMovesThroughTheLaunchMilestones() {
        #expect(!PublicLaunchReadiness.booting.isReady)
        #expect(PublicLaunchReadiness.booting.archiveOpened(holdingCache: true) == .cachedReady)
        #expect(PublicLaunchReadiness.booting.archiveOpened(holdingCache: false) == .booting)
        #expect(PublicLaunchReadiness.cachedReady.feedsRefreshed(offline: false) == .liveReady)
        #expect(PublicLaunchReadiness.booting.feedsRefreshed(offline: true) == .offlineReady)
        #expect(PublicLaunchReadiness.offlineReady.isReady)
    }

    @Test @MainActor func aStationIsReadyOnceItStarts() async throws {
        let station = PublicStation(services: try PublicFixture.services(for: .today))
        #expect(station.launchReadiness == .booting)
        await station.start()
        #expect(station.launchReadiness == .liveReady)
    }
}
