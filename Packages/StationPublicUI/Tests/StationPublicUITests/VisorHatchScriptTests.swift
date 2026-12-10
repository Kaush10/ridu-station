#if DEBUG || TESTFLIGHT
import Foundation
import Metal
@testable import StationPublicUI
import Testing

/// Largest per-frame movement of either eye's center, and of its arc, across `frames`.
private func largestStep(_ frames: [VisorFrame]) -> (center: Double, arc: Double) {
    var center = 0.0, arc = 0.0
    for (a, b) in zip(frames, frames.dropFirst()) {
        let (ea, eb) = (a.eyes, b.eyes)
        for (x, y) in [(ea.left, eb.left), (ea.right, eb.right)] {
            let d = x.center - y.center
            center = max(center, (d * d).sum().squareRoot())
            arc = max(arc, abs(x.arc - y.arc))
        }
    }
    return (center, arc)
}

struct VisorHatchScriptTests {
    // Build 21: all five unlock beats crammed into 0.35 s. Now about a second, each beat readable.
    @Test func theUnlockTakesAboutASecondInFourReadableBeats() throws {
        let script = VisorScript.unlock
        #expect((0.9...1.0).contains(script.duration))
        // 1. Notice: the eyes reach the clip by 0.24 s, eagerly widened.
        #expect(script.pose(at: 0.24).glance > 0.99)
        #expect(script.pose(at: 0.2).widen == 1)
        // 2. The clip presses in for 40 ms, snicks, then pops out on its spring by 0.44 s.
        let click = try #require(script.click)
        #expect(script.pose(at: 0.22).pop == 0)
        #expect(script.pose(at: click).pop < -0.15)
        #expect(script.pose(at: 0.44).pop > 0.95)
        // 3. The door waits for the pop, then swings 105° by 0.8 s.
        #expect(script.pose(at: 0.4).swing == 0)
        let doorMoves = script.time(where: \.swing, reaches: 0.5)
        #expect(script.pose(at: doorMoves).pop > 0.9)
        #expect(script.pose(at: 0.8).swing == 105)
        // 4. The push-through overlaps the second half of the swing and lands inside the app.
        #expect(script.pose(at: 0.6).zoom == 1)
        let pushes = script.time(where: \.zoom, reaches: 1.01)
        #expect(pushes > 0.6 && pushes < 0.8 && script.pose(at: pushes).swing > 52.5)
        // A weighted door: it leaves from rest and never flings more than a few degrees past open.
        let swings = stride(from: 0.4, through: 0.8, by: 1.0 / 120).map { script.pose(at: $0).swing }
        let steps = zip(swings, swings.dropFirst()).map { $1 - $0 }
        let first = try #require(steps.first), fastest = try #require(steps.max())
        #expect(first < fastest * 0.5)
        #expect(try #require(swings.max()) < 110)
        #expect(script.pose(at: script.duration).zoom == VisorScript.fullZoom)
        #expect(script.pose(at: script.duration).arrival == 1)
    }

    @Test func reduceMotionCrossfadesWithoutMovingTheCamera() {
        let end = VisorScript.crossfade.pose(at: VisorScript.crossfade.duration)
        #expect(end.zoom == 1 && end.swing == 0)
        #expect(end.arrival == 1)
    }

    @Test func launchArgumentsPickFinishPhaseAndHUD() {
        #expect(VisorHatchLaunch(arguments: ["app"]) == nil)
        #expect(VisorHatchLaunch(arguments: ["app", "-visorHatchLab"]) == VisorHatchLaunch())
        let light = VisorHatchLaunch(arguments: ["app", "-visorHatchLab", "-visorMode", "light", "-visorPhase", "latch",
                                                 "-visorHideHUD"])
        #expect(light == VisorHatchLaunch(finish: .light, phase: .latch, hidesHUD: true))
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

struct VisorWakeTests {
    private func samples(_ wake: VisorWake) -> [(t: Double, face: VisorFace)] {
        stride(from: 0.0, through: wake.duration, by: 1.0 / 240).map { ($0, wake.face(at: $0)) }
    }

    @Test func everyWakeStartsOnDarkGlassAndHandsOverANeutralOpenFace() {
        for wake in VisorWake.allCases {
            #expect(wake.face(at: 0).breath == 0, "\(wake)")
            let end = wake.face(at: wake.duration)
            #expect(abs(end.gaze.x) < 0.03 && abs(end.gaze.y) < 0.03, "\(wake)")
            #expect(end.blink < 0.01 && end.lids.max() < 0.01, "\(wake)")
            #expect(abs(end.scale.x - 1) < 0.01 && abs(end.scale.y - 1) < 0.01, "\(wake)")
            #expect(abs(end.hop) < 0.002 && end.breath > 0.99, "\(wake)")
        }
    }

    // Build 21: the visor sat on dim thin slits, then a beam cut across the opening eyes.
    @Test func noWakeShowsADimHalfOpenSlit() {
        for wake in VisorWake.allCases {
            for (t, face) in samples(wake) {
                for lid in [max(face.blink, face.lids.x), max(face.blink, face.lids.y)] where lid > 0.05 && lid < 0.95 {
                    #expect(face.breath > 0.9, "\(wake) at \(t)")
                }
            }
        }
    }

    @Test func theEyesAreOpenWhenTheUnlockMayTakeThem() {
        for wake in VisorWake.allCases {
            let face = wake.face(at: wake.awake)
            #expect(face.blink < 0.01 && face.lids.max() < 0.01 && face.breath > 0.99, "\(wake)")
            #expect(wake.awake < wake.duration)
        }
    }

    @Test func thePeekOpensTheLeftEyeAheadOfTheRight() throws {
        let frames = samples(.peek)
        let left = try #require(frames.first { $0.face.lids.x < 0.5 }).t
        let right = try #require(frames.first { $0.face.lids.y < 0.5 }).t
        #expect(right - left > 0.045 && right - left < 0.07)
    }

    @Test func consecutiveLaunchesNeverRepeatAWake() {
        var seen = Set<VisorWake>()
        for seed in UInt64(0)..<200 {
            var random = VisorRandom(seed: seed)
            for last in [nil] + VisorWake.allCases {
                let next = VisorWake.next(after: last, using: &random)
                #expect(next != last)
                seen.insert(next)
            }
        }
        #expect(seen == Set(VisorWake.allCases))
    }
}

struct VisorDirectorTests {
    @Test func aSeedPlaysTheSameBeatsAndAnotherSeedDoesNot() {
        let a = VisorDirector(seed: 1).cues.prefix(12).map(\.beat)
        #expect(a == VisorDirector(seed: 1).cues.prefix(12).map(\.beat))
        #expect(a != VisorDirector(seed: 2).cues.prefix(12).map(\.beat))
        #expect(VisorDirector(seed: 1).cues.first?.at != VisorDirector(seed: 2).cues.first?.at)
    }

    @Test func beatsComeEveryFewHundredMillisecondsNeverTwiceInARowAndBlinksNeverStop() {
        for seed in UInt64(0)..<20 {
            let cues = VisorDirector(seed: seed, span: 60).cues
            var kinds = Set<VisorDirector.Beat>()
            var lastBlink = 0.0
            for (a, b) in zip(cues, cues.dropFirst()) {
                #expect(a.beat != b.beat)
                #expect(VisorDirector.spacing.contains(b.at - a.at))
                kinds.insert(a.beat)
                if [.blink, .doubleBlink].contains(a.beat) { lastBlink = a.at }
                #expect(b.at - lastBlink < VisorDirector.blinkGap + VisorDirector.spacing.upperBound)
            }
            #expect(kinds.count >= 7, "seed \(seed): \(kinds)")
        }
    }

    @Test func theLivingLoopNeverSnapsOverHalfAMinute() {
        for seed in UInt64(0)..<6 {
            let director = VisorDirector(seed: seed)
            let frames = stride(from: 0.0, through: 30, by: 1.0 / 120).map {
                VisorFrame(face: director.face(at: $0))
            }
            let step = largestStep(frames)
            #expect(step.center < 0.04, "seed \(seed)")
            #expect(step.arc < 0.15, "seed \(seed)")
        }
    }

    @Test func blinksLetOneLidLead20To30Milliseconds() throws {
        let director = VisorDirector(seed: 7)
        let cue = try #require(director.cues.first { $0.beat == .blink })
        let times = stride(from: cue.at, through: cue.at + 0.15, by: 0.0005)
        let left = try #require(times.first { director.face(at: $0).lids.x >= 1 })
        let right = try #require(times.first { director.face(at: $0).lids.y >= 1 })
        #expect((0.019...0.031).contains(abs(right - left)))
    }
}

struct VisorBootChoreographyTests {
    private let rig = VisorCharacterRig(seed: 3)

    @Test func readyEarlyStillLetsTheWakeOpenTheEyesThenUnlocks() throws {
        var boot = VisorBootChoreography(start: 100, wake: .scan)
        #expect(boot.phase(at: 100.05) == .waking)
        boot.ready(at: 100.05)
        let opening = try #require(boot.opening)
        #expect(opening.kind == .unlock && opening.at == 100 + VisorWake.scan.awake)
        #expect(abs(try #require(boot.end) - (100.4 + VisorScript.unlock.duration)) < 1e-9)
        #expect(abs(try #require(boot.click) - 100.66) < 1e-9)
        #expect(boot.frame(at: try #require(boot.end), rig: rig).pose.arrival == 1)
    }

    @Test func readinessBeforeTheFirstFrameCountsFromTheFirstFrame() {
        let boot = VisorBootChoreography(start: 5, wake: .bounce, readyAt: 4.2)
        #expect(boot.readyAt == 5)
        #expect(boot.opening?.at == 5.4)
    }

    @Test func slowDataKeepsTheEyesLivingThenUnlocksFromWhereTheyAre() throws {
        var boot = VisorBootChoreography(start: 0, wake: .bounce)
        #expect(boot.phase(at: 0.5) == .waking)
        #expect(boot.phase(at: 1.2) == .waiting)
        boot.ready(at: 1.3)
        boot.ready(at: 1.4)
        #expect(try #require(boot.opening).at == 1.3)
        #expect(boot.phase(at: 1.35) == .opening)
        // By the end of the notice beat the live face has handed the eyes to the clip.
        let noticed = boot.frame(at: 1.3 + VisorBootChoreography.steer, rig: rig)
        #expect(noticed.face == VisorFace().scaled(by: 0) && noticed.pose.glance > 0.99)
    }

    // Build 21: the unlock cut in with a 2-frame `^ ^` pop and a half-clipped crescent. Whatever the eyes are doing,
    // the handoff is continuous.
    @Test func theHandoffIntoTheLatchGlanceNeverSnaps() throws {
        for seed in UInt64(0)..<8 {
            for wake in VisorWake.allCases {
                for ready in [0.05, 0.6, 0.97, 1.37, 1.9] {
                    let rig = VisorCharacterRig(seed: seed)
                    let boot = VisorBootChoreography(start: 0, wake: wake, readyAt: ready)
                    let at = try #require(boot.opening).at
                    let frames = stride(from: max(at - 0.3, 0), through: at + 0.6, by: 1.0 / 120).map {
                        boot.frame(at: $0, rig: rig)
                    }
                    let step = largestStep(frames)
                    #expect(step.center < 0.04, "seed \(seed) \(wake) ready \(ready)")
                    #expect(step.arc < 0.15, "seed \(seed) \(wake) ready \(ready)")
                    // At the instant of the handoff, the eyes do not move at all.
                    let before = boot.frame(at: at - 1e-6, rig: rig).eyes
                    let after = boot.frame(at: at, rig: rig).eyes
                    let d = before.left.center - after.left.center
                    #expect((d * d).sum() < 1e-8 && abs(before.left.radii.y - after.left.radii.y) < 1e-3)
                }
            }
        }
    }

    @Test func theWakeCrossfadesIntoTheLoopWithoutAJump() {
        for wake in VisorWake.allCases {
            let boot = VisorBootChoreography(start: 0, wake: wake, hasCeiling: false)
            let frames = stride(from: 0.0, through: wake.duration + 0.5, by: 1.0 / 120).map { boot.frame(at: $0, rig: rig) }
            #expect(largestStep(frames).center < 0.04, "\(wake)")
            // Across the handoff window the glow does not step.
            let handoff = Int((wake.duration - VisorBootChoreography.handoff - 0.05) * 120)
            let levels = frames.dropFirst(handoff).map(\.level)
            #expect(zip(levels, levels.dropFirst()).allSatisfy { abs($1 - $0) < 0.02 }, "\(wake)")
        }
    }

    @Test func aStallTurnsAmberThenTheCeilingOpensOntoOfflineData() throws {
        let boot = VisorBootChoreography(start: 0, wake: .bounce)
        #expect(boot.phase(at: 1.2) == .waiting)
        #expect(boot.phase(at: 1.8) == .stalled)
        #expect(boot.frame(at: 2.0, rig: rig).amber > 0.9)
        let opening = try #require(boot.opening)
        #expect(opening.kind == .unlock && opening.at == VisorBootChoreography.ceiling)
        #expect(try #require(boot.end) < 3.2)
        // The amber fades over the notice beat.
        #expect(boot.frame(at: 2.2 + VisorBootChoreography.steer, rig: rig).amber == 0)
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

    @Test func eachLidAndEachEyeCanMoveOnItsOwn() {
        var face = VisorFace()
        face.lids = SIMD2(1, 0)
        face.scale = SIMD2(1.08, 0.93)
        let eyes = VisorEyes(pose: .awake, face: face)
        #expect(eyes.left.radii.y == 0)
        #expect(abs(eyes.right.radii.y - VisorEye.openRadii.y * 0.93) < 1e-9)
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
        var happy = VisorFace()
        happy.happy = 1
        #expect(VisorEyes(pose: .awake, face: happy).left.arc == 1)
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

    // Build 21: halfway into `^ ^` the lower ring was blended with its end caps into a half-clipped crescent. Now the
    // ring trims cleanly: the column through the eye crosses only the top stroke, at full weight.
    @Test func halfwayIntoAHappyArcTheRingIsTrimmedNotCrescented() throws {
        var face = VisorFace()
        face.happy = 0.5
        let eye = VisorEyes(pose: .awake, face: face).left
        let column = eyePixel(eye.center).x
        let top = eyePixel(SIMD2(0, -0.5)).y, bottom = eyePixel(SIMD2(0, 0.4)).y
        let open = try render(VisorFrame())
        let happy = try render(VisorFrame(face: face))
        let stroke = try #require(runs(self.column(open, x: eyePixel(SIMD2(-0.459, 0)).x, rows: top..<bottom),
                                       above: 0.6).first)
        let arc = runs(self.column(happy, x: column, rows: top..<bottom), above: 0.6)
        #expect(arc.count == 1)
        #expect(Double(try #require(arc.first)) >= Double(stroke) * 0.8)
        // Nothing half-lit where the trimmed bottom of the ring used to be.
        let below = self.column(happy, x: column, rows: eyePixel(eye.center).y..<bottom)
        #expect(below.allSatisfy { $0 < 0.35 })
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
    private func makeController() -> VisorHatchController {
        let controller = VisorHatchController()
        controller.wakeStore = UserDefaults(suiteName: "visor-tests-\(UUID().uuidString)") ?? .standard
        return controller
    }

    @Test func everyBootWakesDifferentlyFromTheOneBefore() {
        let controller = makeController()
        var wakes: [VisorWake] = []
        for seed in UInt64(0)..<12 {
            controller.boot(seed: seed)
            wakes.append(controller.lastWake ?? .scan)
        }
        #expect(zip(wakes, wakes.dropFirst()).allSatisfy { $0 != $1 })
        #expect(Set(wakes).count >= 3)
    }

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
        let controller = makeController()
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
        let controller = makeController()
        controller.boot(ceiling: false)
        _ = draw(controller, from: 9_000, seconds: 0.6)
        controller.poke(at: [-0.5, 0.5], began: true)
        let frames = draw(controller, from: 9_000.6, seconds: 0.5)
        #expect(frames.allSatisfy { isFinite($0.eyes) })
        #expect(try #require(frames.last).face.gaze.x < -0.3)
    }

    // The real cold launch: a 600 ms main-thread stall right after the first frame carried wall time across the
    // whole opening, so the door went from shut to wide open in one frame.
    @Test func aLaunchStallSlowsTheHatchInsteadOfTeleportingTheDoor() throws {
        let controller = makeController()
        controller.boot(readyAfter: 0, seed: 1, wake: .scan)
        var frames = [controller.frame(at: 50)]
        controller.didDraw(at: 50)
        frames += draw(controller, from: 50.6, seconds: 2.5)
        let swings = frames.map(\.pose.swing)
        let steps = zip(swings, swings.dropFirst()).map { abs($1 - $0) }
        #expect(try #require(swings.max()) >= 100)
        let arrivals = frames.map(\.pose.arrival)
        let arrivalSteps = zip(arrivals, arrivals.dropFirst()).map { abs($1 - $0) }
        // Unclamped, the stall frame jumps straight to arrival 1 and swing 105: compare with the script's own pace.
        let script = VisorScript.unlock
        let paced = stride(from: 0.0, through: script.duration, by: 1.0 / 120).map { script.pose(at: $0) }
        let pacedSwing = zip(paced, paced.dropFirst()).map { abs($1.swing - $0.swing) }.max() ?? 0
        let pacedArrival = zip(paced, paced.dropFirst()).map { abs($1.arrival - $0.arrival) }.max() ?? 0
        #expect(try #require(steps.max()) <= pacedSwing + 1e-6)
        #expect(try #require(arrivalSteps.max()) <= pacedArrival + 1e-6)
    }

    @Test func theDoorWaitsForTheAppToBeReadyAndItsFramesToBeCalm() {
        let controller = makeController()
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
