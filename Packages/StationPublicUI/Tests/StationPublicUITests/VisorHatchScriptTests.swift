#if DEBUG || TESTFLIGHT
import Foundation
import Metal
import QuartzCore
import StationDesignKit
import StationCore
import StationPublicFixtureData
@testable import StationPublicUI
import Synchronization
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
    /// The time and value of `part`'s highest point between `from` and `to`.
    private func peak(of part: KeyPath<VisorPose, Double>, in script: VisorScript, from: Double, to: Double)
        -> (at: Double, value: Double) {
        stride(from: from, through: to, by: 0.001).map { ($0, script.pose(at: $0)[keyPath: part]) }
            .max { $0.1 < $1.1 } ?? (from, 0)
    }

    /// Every 120 Hz frame from `from` to `to` moves the hardware: the clip, the squash, the door or the camera.
    /// Returns the smallest movement found.
    private func stillestStep(in script: VisorScript, from: Double, to: Double) -> Double {
        let poses = stride(from: from, through: to, by: 1.0 / 120).map { script.pose(at: $0) }
        return zip(poses, poses.dropFirst()).map { a, b in
            abs(b.pop - a.pop) + abs(b.scale - a.scale) * 10 + abs(b.swing - a.swing) / 105 + abs(b.zoom - a.zoom)
        }.min() ?? 0
    }

    // Kaush on 001efd1: a dead hold with the door edge-on at 118° for a third of a second, then a three-frame zoom.
    // Now the hatch squashes into the snick and springs past full, the camera starts pushing at 70% of the door's
    // travel, and the push lands on a soft spring in about 0.4 s while the lens racks across.
    @Test func theUnlockSquashesSwingsAndPushesWithoutAHold() throws {
        let script = VisorScript.unlock
        let click = try #require(script.click)
        // 1. Notice: the eyes reach the clip by 0.24 s with a chip-sized pop.
        #expect(script.pose(at: 0.24).glance > 0.99)
        let widest = stride(from: 0.0, through: 0.2, by: 0.001).map { script.pose(at: $0).widen }.max() ?? 0
        #expect(abs(widest - PublicImpulse.chipPop.peak) < 1e-3)
        // 2. The clip presses in and the whole hatch squashes to 0.94 on the snick, then grows back past full.
        #expect(script.pose(at: 0.22).pop == 0 && script.pose(at: 0.16).scale == 1)
        #expect(script.pose(at: click).pop < -0.15)
        #expect(abs(script.pose(at: click).scale - VisorScript.squash) < 1e-9)
        let pop = peak(of: \.pop, in: script, from: click, to: 0.5)
        #expect(pop.value > 1.08)
        let grow = peak(of: \.scale, in: script, from: click, to: script.duration)
        #expect((1.02...1.06).contains(grow.value))
        // 3. The door leaves from rest as the clip lets go and swings about 13% past open.
        let doorAt = script.time(where: \.swing, reaches: 0.001)
        #expect(doorAt > click && doorAt - click < 0.1)
        #expect(grow.at > doorAt)
        let door = peak(of: \.swing, in: script, from: doorAt, to: script.duration)
        #expect((117...120).contains(door.value))
        // 4. The camera pushes at 70% of the door's travel, before the overshoot peaks, and lands in 0.35–0.45 s.
        let pushes = script.time(where: \.zoom, reaches: 1.0001)
        #expect(abs(script.pose(at: pushes).swing - 105 * VisorScript.pushAtDoorTravel) < 3)
        #expect(pushes < door.at)
        let lands = script.time(where: \.zoom, reaches: VisorScript.fullZoom)
        #expect((0.35...0.45).contains(lands - pushes))
        #expect(script.pose(at: script.duration).arrival == 1)
        // 5. No dead frames from the snick to the landing.
        #expect(stillestStep(in: script, from: click, to: lands) > 1e-3)
        // 6. The crossing focus pull rides the push: the hardware goes soft and fades as the app comes sharp.
        #expect(abs(script.time(where: \.focus, reaches: 0.001) - pushes) < 0.005)
        #expect(abs(script.time(where: \.focus, reaches: 1) - lands) < 0.002)
        let middle = script.pose(at: (pushes + lands) / 2)
        #expect(middle.hatchBlur > 0.5 && (0.25...0.8).contains(middle.hatchOpacity))
        #expect(script.pose(at: door.at).hatchBlur > 0 && script.pose(at: pushes - 0.01).hatchBlur == 0)
        #expect(script.pose(at: script.duration).hatchOpacity == 0)
        // 7. Snick to an interactive app well inside 1.2 s.
        #expect(script.duration - click <= 1.2)
        #expect(script.duration < 0.9)
    }

    // Option A (Kaush, run 9): a cached daily open goes straight to Today with at most a crisp quarter-second pop.
    @Test func theCachedPopIsAQuarterSecondWithNoCeremony() throws {
        let snap = VisorScript.snap
        #expect(snap.duration <= 0.25)
        // A bright wake pulse, then back to the resting glow.
        let brightest = stride(from: 0.0, through: 0.1, by: 0.001).map { snap.pose(at: $0).level }.max() ?? 0
        #expect(brightest > 1.25)
        // No clip, no door: the hatch dips, then lifts toward the camera as the lens racks onto the app.
        let times = Array(stride(from: 0.0, through: snap.duration, by: 0.001))
        #expect(times.allSatisfy { snap.pose(at: $0).swing == 0 && snap.pose(at: $0).pop == 0 })
        #expect(abs(snap.pose(at: try #require(snap.click)).scale - 0.96) < 1e-9)
        #expect(snap.pose(at: snap.duration).zoom > 1.5)
        #expect(snap.pose(at: snap.duration).hatchOpacity == 0)
        #expect(snap.pose(at: snap.duration).focus == 1)
        // Moving every frame until the hardware has faded out (the last 30 ms only ease the invisible tail).
        #expect(stillestStep(in: snap, from: 0.05, to: snap.duration - 0.03) > 1e-3)
    }

    @Test func theHatchSpringsAreTheAppsOwn() {
        #expect(VisorSpringSpec.passLatch == VisorSpringSpec(PublicMotion.passLatchSpring))
        #expect(VisorSpringSpec.hatchSwing == VisorSpringSpec(PublicMotion.hatchSwingSpring))
        #expect(VisorSpringSpec.hatchPush == VisorSpringSpec(PublicMotion.hatchPushSpring))
        #expect(VisorSpringSpec.chromeRelease == VisorSpringSpec(PublicMotion.chromeReleaseSpring))
        // Every hatch spring is underdamped, and its analytic crossing and peak match the motion itself.
        for spring in [VisorSpringSpec.passLatch, .hatchSwing, .hatchPush, .chromeRelease] {
            #expect(spring.damping < 1)
            #expect(abs(spring.step(spring.arrives) - 1) < 1e-9)
            #expect(spring.step(spring.peaks) >= spring.step(spring.peaks - 0.002))
            #expect(spring.step(spring.peaks) >= spring.step(spring.peaks + 0.002))
            #expect(abs(spring.step(spring.reaches(0.7)) - 0.7) < 0.02)
        }
        // Each impulse tops out at exactly its peak, then rings back to rest.
        for impulse in [VisorImpulse.medalPop, .chipPop] {
            let samples = stride(from: 0.0, through: 3, by: 0.0005).map { impulse($0) }
            #expect(abs((samples.max() ?? 0) - impulse.peak) < 1e-4)
            #expect(abs(samples.last ?? 1) < 1e-4)
        }
        // A spring released into the last key rings past its time and settles on the key.
        let track = VisorTrack(\.swing, VisorKey(0, 0), VisorKey(0.2, 100, .sprung(.passLatch)))
        #expect(track.value(at: 0.25) > 100)
        #expect(abs(track.value(at: 3) - 100) < 1e-6)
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
    @Test func aSeedPlaysTheSameLooksAndAnotherSeedDoesNot() {
        let a = VisorDirector(seed: 1)
        #expect(a.looks == VisorDirector(seed: 1).looks && a.blinks == VisorDirector(seed: 1).blinks)
        #expect(a.looks.prefix(8).map(\.gaze) != VisorDirector(seed: 2).looks.prefix(8).map(\.gaze))
        #expect(a.blinks.first?.at != VisorDirector(seed: 2).blinks.first?.at)
    }

    // Build 22: a blink every half second or so, staggered lid spam. Now an unhurried blink every 3–6 s, both lids
    // together, and a double at most once in 15 s.
    @Test func blinksAreUnhurriedBothLidsTogetherAndDoublesAreRare() {
        for seed in UInt64(0)..<20 {
            let director = VisorDirector(seed: seed, span: 60)
            for (a, b) in zip(director.blinks, director.blinks.dropFirst()) {
                #expect((VisorDirector.blinkGap.lowerBound...VisorDirector.blinkGap.upperBound * 1.25)
                    .contains(b.at - a.at), "seed \(seed)")
            }
            let doubles = director.blinks.filter(\.double).map(\.at)
            #expect(zip(doubles, doubles.dropFirst()).allSatisfy { $1 - $0 >= VisorDirector.doubleGap })
            #expect(stride(from: 0.0, through: 60, by: 0.01).allSatisfy { director.face(at: $0).lids == .zero })
        }
    }

    // Every move has a target and a hold: at the user 1.5–3 s, away 1.2–2.5 s, never a dart.
    @Test func everyLookIsEasedOntoATargetAndHeld() {
        for seed in UInt64(0)..<20 {
            let looks = VisorDirector(seed: seed, span: 60).looks.dropFirst()
            for (a, b) in zip(looks, looks.dropFirst()) {
                #expect(a.travel >= 0.4, "seed \(seed)")
                let hold = b.at - a.at - a.travel
                let atUser = (a.gaze * a.gaze).sum() < 0.01
                #expect(hold >= (atUser ? VisorDirector.contactHold : VisorDirector.awayHold).lowerBound - 1e-9)
                // It alternates: away, then back to the user.
                #expect(atUser != ((b.gaze * b.gaze).sum() < 0.01))
            }
        }
    }

    // What 20 s on the visor looks like: a handful of blinks, a few unhurried looks, long holds.
    @Test func twentySecondsOfWaitingIsCalm() {
        for seed in UInt64(0)..<40 {
            let director = VisorDirector(seed: seed)
            let blinks = director.blinks.filter { $0.at < 20 }.count
            let moves = director.looks.dropFirst().filter { $0.at < 20 }
            let holds = zip(director.looks, director.looks.dropFirst()).filter { $0.0.at < 20 }
                .map { min($1.at, 20) - $0.at - $0.travel }
            #expect((3...7).contains(blinks), "seed \(seed): \(blinks) blinks")
            #expect(moves.count <= 10, "seed \(seed): \(moves.count) looks")
            #expect((holds.max() ?? 0) >= 2, "seed \(seed)")
        }
    }

    @Test func itSettlesInAfterSevenSecondsWithoutEverFallingAsleep() {
        #expect(VisorDirector.settle(at: 6) == 0 && VisorDirector.settle(at: 9.1) == 1)
        var smiled = 0
        for seed in UInt64(0)..<12 {
            let director = VisorDirector(seed: seed)
            func eyes(at t: Double) -> VisorEyes { VisorFrame(face: director.face(at: t)).eyes }
            let open = (0.0...30).striding(by: 0.01).filter { t in
                !director.blinks.contains { t >= $0.at && t < $0.at + 0.6 * $0.pace }
            }
            // Fully open early on; settled lids sit 16 % lower, never shut.
            let early = open.filter { $0 < 6 && director.face(at: $0).happy == 0 }.map { eyes(at: $0).left.radii.y }
            #expect(early.allSatisfy { $0 > VisorEye.openRadii.y * 0.97 })
            let late = open.filter { $0 > 9 && director.face(at: $0).happy == 0 }.map { eyes(at: $0).left.radii.y }
            #expect(late.allSatisfy { $0 > VisorEye.openRadii.y * 0.8 && $0 < VisorEye.openRadii.y * 0.88 })
            // A gentle breath of 1–2 % in eye size once settled.
            let sizes = (10.0...20).striding(by: 0.01).map { director.face(at: $0).scale.x }
            #expect((1.01...1.02).contains(sizes.max() ?? 0) && (0.98...0.99).contains(sizes.min() ?? 0))
            // A content `^ ^` only once settled.
            #expect(director.smiles.allSatisfy { $0 > 7 })
            if director.smiles.contains(where: { $0 < 30 }) { smiled += 1 }
        }
        #expect(smiled >= 6)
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
}

private extension ClosedRange where Bound == Double {
    func striding(by step: Double) -> StrideThrough<Double> { stride(from: lowerBound, through: upperBound, by: step) }
}

struct VisorBootChoreographyTests {
    private let rig = VisorCharacterRig(seed: 3)

    @Test func calmBeforeTheWakeHasOpenedTheEyesStillLetsItFinish() throws {
        var boot = VisorBootChoreography(start: 100, wake: .scan)
        #expect(boot.phase(at: 100.05) == .waking)
        boot.dataReady(at: 100.32)
        boot.ready(at: 100.35)
        #expect(!boot.isFast)
        // The ready look runs into the wake's last beat: the door goes as soon as both are done.
        let opening = try #require(boot.opening)
        let at = 100.35 + VisorBootChoreography.readyLook
        #expect(opening.kind == .unlock && abs(opening.at - at) < 1e-9)
        #expect(abs(try #require(boot.end) - (at + VisorScript.unlock.duration)) < 1e-9)
        #expect(abs(try #require(boot.click) - (at + 0.265)) < 1e-9)
        #expect(boot.frame(at: try #require(boot.end), rig: rig).pose.arrival == 1)
    }

    // Option A: data in before the first frame holds the dark visor while the app lays out, then snaps open.
    @Test func aCachedLaunchHoldsTheDarkVisorThenSnapsOpen() throws {
        var boot = VisorBootChoreography(start: 10, wake: .cozy)
        boot.dataReady(at: 9.5)
        #expect(boot.isFast && boot.holdsDark)
        // Until the app is calm, only the ceiling is scheduled.
        #expect(boot.opening?.at == 10 + VisorBootChoreography.ceiling)
        // Hydrating: dark glass, lids down, nothing glowing.
        let held = boot.frame(at: 10.05, rig: rig)
        #expect(held.level == 0 && held.face.blink == 1)
        boot.ready(at: 10.06)
        // Calm early still holds the dark visor for a beat.
        let opening = try #require(boot.opening)
        #expect(opening.kind == .snap && opening.at == 10 + VisorBootChoreography.fastHold)
        #expect(abs(try #require(boot.end) - (opening.at + VisorScript.snap.duration)) < 1e-9)
        // The wake pulse lights the eyes within a few frames of the snap.
        #expect(boot.frame(at: opening.at + 0.05, rig: rig).level > 1)
        #expect(boot.frame(at: try #require(boot.end), rig: rig).pose.hatchOpacity == 0)
    }

    // Kaush on 1af46c5: every daily open played the whole ceremony. A launch Today drew from its cache pops, however
    // long the archive took to open; only an uncached one plays the ceremony.
    @Test func aCachedOpenPopsEvenWhenTheArchiveIsSlow() throws {
        for cached in [true, false] {
            var boot = VisorBootChoreography(start: 0, wake: .peek)
            boot.dataReady(at: 1.4, cached: cached)
            boot.ready(at: 1.45)
            #expect(try #require(boot.opening).kind == (cached ? .snap : .unlock))
        }
    }

    @Test func dataWithinThreeTenthsSnapsAndLaterDataPlaysTheCeremony() throws {
        for (data, kind) in [(0.29, VisorBootChoreography.Opening.snap), (0.31, .unlock), (1.4, .unlock)] {
            var boot = VisorBootChoreography(start: 0, wake: .peek)
            boot.dataReady(at: data)
            boot.ready(at: data + 0.1)
            #expect(try #require(boot.opening).kind == kind, "data at \(data)")
        }
        // A cached launch whose main thread never calms still opens by the ceiling, on the snap.
        var stuck = VisorBootChoreography(start: 0, wake: .peek)
        stuck.dataReady(at: 0)
        #expect(stuck.opening?.kind == .snap && stuck.opening?.at == VisorBootChoreography.ceiling)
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
        // Ready: the eyes look up at the user first, then the clip goes.
        let at = 1.3 + VisorBootChoreography.readyLook
        #expect(try #require(boot.opening).at == at)
        #expect(boot.phase(at: 1.35) == .waiting && boot.phase(at: at + 0.01) == .opening)
        let looking = boot.frame(at: at - 0.01, rig: rig)
        #expect((looking.face.gaze * looking.face.gaze).sum().squareRoot() < 0.05, "\(looking.face.gaze)")
        // By the end of the notice beat the live face has handed the eyes to the clip.
        let noticed = boot.frame(at: at + VisorBootChoreography.steer, rig: rig)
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

    @Test func theSnapNeverJumpsTheEyesFromDarkOrFromALiveFace() throws {
        for seed in UInt64(0)..<6 {
            for data in [0.0, 0.12, 0.28] {
                let rig = VisorCharacterRig(seed: seed)
                var boot = VisorBootChoreography(start: 0, wake: .scan, dataAt: data)
                boot.ready(at: data + 0.1)
                let at = try #require(boot.opening).at
                let frames = stride(from: max(at - 0.1, 0), through: at + 0.45, by: 1.0 / 120).map {
                    boot.frame(at: $0, rig: rig)
                }
                let step = largestStep(frames)
                #expect(step.center < 0.08, "seed \(seed) data \(data)")
                #expect(step.arc < 0.15, "seed \(seed) data \(data)")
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

    // Build 22: a slow network turned the eyes drowsy and amber. A wait is now just a calm wait. The hatch waits for
    // Today's first screen to settle, and the 8 s safety cap still opens onto cached or offline data.
    @Test func aLongWaitStaysCalmThenTheCeilingOpensOntoOfflineData() throws {
        let boot = VisorBootChoreography(start: 0, wake: .bounce)
        #expect(boot.phase(at: 1.2) == .waiting && boot.phase(at: 7.9) == .waiting)
        let opening = try #require(boot.opening)
        #expect(VisorBootChoreography.ceiling == 8)
        #expect(opening.kind == .unlock && opening.at == VisorBootChoreography.ceiling)
        #expect(try #require(boot.end) < 9)
        let patient = VisorBootChoreography(start: 0, wake: .cozy, hasCeiling: false)
        #expect(patient.opening == nil && patient.phase(at: 18) == .waiting)
        #expect(patient.frame(at: 18, rig: rig).face.settle == 1)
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
        let settled = VisorEyes(pose: .awake, face: .expression(.settled))
        #expect(abs(settled.left.radii.y - VisorEye.openRadii.y * (1 - VisorDirector.settledLid)) < 1e-9)
        #expect(settled.left.tilt == 0 && settled.right.tilt == 0)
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
        let core = try #require(VisorRenderCore(colorFormat: .bgra8Unorm_srgb, bundle: visorShaderBundle))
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
        for flag in ["-artLab", "-visorHatchLab", "-PublicFixture", "-stationState"] {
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

    // Run 10: readiness alone no longer opens the door. A cached readiness waits for Today's proof (`drawn`).
    @Test func theDoorWaitsForTodaysProofNotReadinessAlone() {
        let controller = makeController()
        controller.boot(seed: 2, wake: .scan)
        var progress = PublicLaunchProgress()
        progress.cache = true
        controller.launch(.cachedReady, progress)
        _ = draw(controller, from: 50, seconds: 2, beats: true)
        #expect(controller.hostPhase == .closed)
        progress.drawn = true
        controller.launch(.cachedReady, progress, sections: ["battery", "broadcast:Version"])
        _ = draw(controller, from: 52, seconds: 1, beats: true)
        #expect(controller.hostPhase == .open)
        #expect(controller.report?.hasSuffix(";sections=battery,broadcast:Version") == true)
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

    /// Draws frames at 120 Hz from wall time `from`. With `beats`, a calm main thread ticks its heartbeat too.
    private func draw(_ controller: VisorHatchController, from: Double, seconds: Double,
                      beats: Bool = false) -> [VisorFrame] {
        stride(from: from, to: from + seconds, by: 1.0 / 120).map { now in
            if beats { controller.mainBeat(at: now, interval: 1.0 / 120) }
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
        // Pinned to the slowest wake, so the finger lands once the living loop has the eyes.
        controller.boot(ceiling: false, seed: 3, wake: .cozy)
        _ = draw(controller, from: 9_000, seconds: 1.3)
        controller.poke(at: [-0.5, 0.5], began: true)
        let frames = draw(controller, from: 9_001.3, seconds: 0.5)
        #expect(frames.allSatisfy { isFinite($0.eyes) })
        #expect(try #require(frames.last).face.gaze.x < -0.3)
    }

    // The real cold launch: a 600 ms main-thread stall right after the first frame carried wall time across the
    // whole opening, so the door went from shut to wide open in one frame.
    @Test func aLaunchStallSlowsTheHatchInsteadOfTeleportingTheDoor() throws {
        let controller = makeController()
        controller.boot(readyAfter: 0.5, seed: 1, wake: .scan)
        controller.mainBeat(at: 50, interval: 1.0 / 120)
        var frames = [controller.frame(at: 50)]
        controller.didDraw(at: 50)
        frames += draw(controller, from: 50.6, seconds: 2.5, beats: true)
        let swings = frames.map(\.pose.swing)
        let steps = zip(swings, swings.dropFirst()).map { abs($1 - $0) }
        #expect(try #require(swings.max()) >= 100)
        let arrivals = frames.map(\.pose.arrival)
        let arrivalSteps = zip(arrivals, arrivals.dropFirst()).map { abs($1 - $0) }
        // Unclamped, the stall frame jumps straight to arrival 1 and swing 105: compare with the script's own pace.
        let script = VisorScript.unlock
        guard case .boot(let boot?) = controller.playback else { throw CancellationError() }
        #expect(boot.opening?.kind == .unlock)
        let paced = stride(from: 0.0, through: script.duration, by: 1.0 / 120).map { script.pose(at: $0) }
        let pacedSwing = zip(paced, paced.dropFirst()).map { abs($1.swing - $0.swing) }.max() ?? 0
        let pacedArrival = zip(paced, paced.dropFirst()).map { abs($1.arrival - $0.arrival) }.max() ?? 0
        // Within a few percent: the opening lands between 120 Hz slots, so a step can straddle the peak speed.
        #expect(try #require(steps.max()) <= pacedSwing * 1.05)
        #expect(try #require(arrivalSteps.max()) <= pacedArrival * 1.05)
    }

    // The render thread keeps a steady 120 Hz through any main-thread stall, so its frames prove nothing about the
    // app. The door waits for the main thread's own heartbeat to calm down.
    @Test func theDoorWaitsForTheMainThreadsHeartbeatNotTheRenderThreadsFrames() {
        let controller = makeController()
        controller.boot(ceiling: false)
        controller.ready()
        var wall = 70.0
        var beat = 70.0
        func frame() -> Double? {
            _ = controller.frame(at: wall)
            controller.didDraw(at: wall)
            wall += 1.0 / 120
            if case .boot(let boot?) = controller.playback { return boot.readyAt }
            return nil
        }
        // Ready, but the main thread is still laying the app out: its beats land 13–40 ms apart.
        for i in 0..<30 {
            controller.mainBeat(at: beat, interval: 1.0 / 120)
            beat += i.isMultiple(of: 2) ? 0.04 : 0.0134
            #expect(frame() == nil)
            #expect(frame() == nil)
        }
        // Calm at 120 Hz: the door opens within a few beats.
        var opened: Double?
        for _ in 0..<12 {
            controller.mainBeat(at: beat, interval: 1.0 / 120)
            beat += 1.0 / 120
            opened = opened ?? frame()
        }
        #expect(opened != nil)
    }

    @Test func aCachedColdLaunchSnapsOpenAndTheSlowOnePlaysTheCeremony() throws {
        for cached in [true, false] {
            let controller = makeController()
            controller.boot(readyAfter: cached ? nil : 0.9, seed: 4, wake: .bounce)
            if cached { controller.ready() }
            let frames = draw(controller, from: 1_000, seconds: 3, beats: true)
            guard case .boot(let boot?) = controller.playback else { throw CancellationError() }
            let opening = try #require(boot.opening)
            #expect(opening.kind == (cached ? .snap : .unlock))
            #expect(controller.hostPhase == .open)
            let opened = try #require(frames.firstIndex { $0.pose.hatchOpacity == 0 })
            if cached {
                // Dark while the app lays out, then open about half a second after the first frame.
                #expect(frames.prefix(10).allSatisfy { $0.level == 0 })
                #expect(Double(opened) / 120 < 0.12 + VisorScript.snap.duration + 0.05)
            } else {
                #expect(Double(opened) / 120 > 0.9 + VisorScript.unlock.duration)
            }
        }
    }

    /// The main thread beats over the launch ground while Metal compiles: no frame can be drawn yet.
    private func beat(_ controller: VisorHatchController, from: Double, seconds: Double) {
        for time in stride(from: from, to: from + seconds, by: 1.0 / 120) {
            controller.mainBeat(at: time, interval: 1.0 / 120)
        }
    }

    // The first open after an install: Metal compiled for about a second, the app was ready long before the first
    // frame, and that frame went straight into the pop. The hatch was over before anyone saw it awake. A first layout
    // that stalls the main thread through the whole compile (no beats) changes nothing.
    @Test(arguments: [(true, 1.2), (false, 1.2), (true, 0)])
    func aColdShaderCompileStillWakesTheHatchBeforeItOpens(_ cached: Bool, beats: Double) throws {
        let controller = makeController()
        controller.boot(seed: 2, wake: .scan)
        controller.ready(cached: cached)
        beat(controller, from: 50, seconds: beats)
        #expect(controller.hostPhase == .closed)
        controller.engine.stage.withLock { $0.compileTime = 1.2 }
        let frames = draw(controller, from: 50 + beats, seconds: 3, beats: true)
        let opens = try #require(frames.firstIndex { $0.pose != .awake })
        #expect(frames[..<opens].contains { $0.level > 0.9 && $0.face.blink < 0.1 }, "eyes open before the hatch moves")
        guard case .boot(let boot?) = controller.playback else { throw CancellationError() }
        #expect(boot.opening?.kind == (cached ? .snap : .unlock))
        #expect(controller.hostPhase == .open)
    }

    // A stalled main thread left the launch ground up behind the hatch, and the pop faded onto blank ground.
    @Test func theDoorWaitsForTheLaunchGroundToClear() {
        let controller = makeController()
        controller.engine.stage.withLock { $0.isGrounded = true }
        controller.boot(seed: 2, wake: .scan)
        controller.ready(cached: true)
        let covered = draw(controller, from: 50, seconds: 2, beats: true)
        #expect(covered.allSatisfy { $0.pose == .awake })
        controller.engine.stage.withLock { $0.isGrounded = false }
        _ = draw(controller, from: 52, seconds: 1, beats: true)
        #expect(controller.hostPhase == .open)
    }

    @Test func anAppWithNoMetalOpensWithoutTheHatch() {
        let ready = makeController()
        ready.engine.stage.withLock { $0.isGrounded = true }
        ready.boot(seed: 2, wake: .scan)
        ready.ready(cached: true)
        beat(ready, from: 50, seconds: 2.9)
        #expect(ready.hostPhase == .closed)
        beat(ready, from: 52.9, seconds: 0.2)
        #expect(ready.hostPhase == .open)

        let stalled = makeController()
        stalled.boot(seed: 2, wake: .scan)
        beat(stalled, from: 50, seconds: 7.9)
        #expect(stalled.hostPhase == .closed)
        beat(stalled, from: 57.9, seconds: 0.2)
        #expect(stalled.hostPhase == .open)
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

/// Counts frames from the render thread.
private nonisolated final class FrameCount: Sendable {
    private let count = Atomic(0)
    var value: Int { count.load(ordering: .acquiring) }
    @discardableResult func bump() -> Int { count.add(1, ordering: .acquiringAndReleasing).newValue }
}

@MainActor
private func waitUntil(seconds: Double, _ predicate: () -> Bool) {
    let deadline = Date().addingTimeInterval(seconds)
    while !predicate(), Date() < deadline { Thread.sleep(forTimeInterval: 0.002) }
}

@Suite(.serialized)
struct VisorRenderThreadTests {
    // Zero hitches: the hatch draws on its own thread, so a 500 ms main-thread stall costs it no frames.
    @Test func theRenderThreadKeepsItsCadenceWhileTheMainThreadIsBlocked() {
        let frames = FrameCount()
        let loop = VisorRenderThread(ticker: .timer(1.0 / 120)) { _, _ in
            frames.bump()
            return .draw
        }
        loop.start()
        waitUntil(seconds: 1) { frames.value > 3 }
        let before = frames.value
        Thread.sleep(forTimeInterval: 0.5)
        let during = frames.value - before
        #expect(during >= 45, "\(during) frames while main was blocked")
        loop.stop()
        waitUntil(seconds: 1) { !loop.isRunning }
        #expect(!loop.isRunning)
        let after = frames.value
        Thread.sleep(forTimeInterval: 0.05)
        #expect(frames.value == after)
    }

    @Test func aStepThatSaysStopTearsTheThreadDownByItself() {
        let frames = FrameCount()
        let loop = VisorRenderThread(ticker: .timer(1.0 / 240)) { _, _ in frames.bump() >= 10 ? .stop : .draw }
        loop.start()
        waitUntil(seconds: 1) { !loop.isRunning }
        #expect(!loop.isRunning)
        #expect(frames.value == 10)
    }

    @Test func anIdleStepPausesUntilWoken() {
        let frames = FrameCount()
        let loop = VisorRenderThread(ticker: .timer(1.0 / 240)) { _, _ in
            frames.bump()
            return .idle
        }
        loop.start()
        waitUntil(seconds: 1) { frames.value == 1 }
        Thread.sleep(forTimeInterval: 0.08)
        #expect(frames.value == 1)
        loop.wake()
        waitUntil(seconds: 1) { frames.value == 2 }
        #expect(frames.value == 2)
        loop.stop()
        waitUntil(seconds: 1) { !loop.isRunning }
        #expect(!loop.isRunning)
    }

    // The whole boot on a real render thread: it opens, hands the host the open phase, and tears itself down, so the
    // hatch costs nothing after launch.
    @Test func theBootOpensOnTheRenderThreadAndTearsItDown() {
        let controller = VisorHatchController()
        controller.wakeStore = UserDefaults(suiteName: "visor-tests-\(UUID().uuidString)") ?? .standard
        controller.boot(seed: 7)
        controller.ready()
        let engine = controller.engine
        let loop = VisorRenderThread(ticker: .timer(1.0 / 120)) { time, _ in
            engine.render(at: time).done ? .stop : .draw
        }
        let started = CACurrentMediaTime()
        loop.start()
        // A calm main thread beats until the render thread has gone.
        while loop.isRunning, CACurrentMediaTime() - started < 4 {
            controller.mainBeat(at: CACurrentMediaTime(), interval: 1.0 / 60)
            Thread.sleep(forTimeInterval: 1.0 / 120)
        }
        #expect(!loop.isRunning)
        #expect(CACurrentMediaTime() - started < 2)
        #expect(engine.stage.withLock { $0.hostPhase } == .open)
        controller.syncPhase()
        #expect(controller.hostPhase == .open)
    }
}

/// The phases the render thread reported, in order.
nonisolated private final class PhaseLog: Sendable {
    private let phases = Mutex<[VisorStage.HostPhase]>([])
    func record(_ phase: VisorStage.HostPhase) { phases.withLock { $0.append(phase) } }
    var value: [VisorStage.HostPhase] { phases.withLock { $0 } }
}

@Suite(.serialized)
struct VisorRenderPathTests {
    // P0 on 001efd1: `didDraw` set the phase event in a `defer`, after `return events` had copied it, so the render
    // thread never told the host the door was swinging or open. The veil never armed and the hatch never left: taps
    // were dead. Here only the render thread steps the stage, the way the device does.
    @Test func theRenderThreadTellsTheHostEveryPhase() {
        let engine = VisorEngine()
        let log = PhaseLog()
        engine.connect(phase: { [engine] in log.record(engine.hostPhase) }, sample: nil)
        engine.stage.withLock {
            $0.boot(wake: .scan, seed: 7, readyAfter: nil, ceiling: true)
            $0.ready()
        }
        let loop = VisorRenderThread(ticker: .timer(1.0 / 120)) { time, _ in engine.render(at: time).done ? .stop : .draw }
        let started = CACurrentMediaTime()
        loop.start()
        while loop.isRunning, CACurrentMediaTime() - started < 4 {
            engine.mainBeat(at: CACurrentMediaTime(), interval: 1.0 / 60)
            Thread.sleep(forTimeInterval: 1.0 / 120)
        }
        #expect(!loop.isRunning)
        #expect(log.value == [.revealing, .open])
    }
}

struct VisorFinishTests {
    private static let size = CGSize(width: 402, height: 874)
    private static let scale = 2.0

    private func plate(_ texture: VisorTexture, hardware: VisorHardware = .none) throws -> (pixels: [UInt8], width: Int) {
        let core = try #require(VisorRenderCore(colorFormat: .bgra8Unorm_srgb, bundle: visorShaderBundle))
        let width = Int(Self.size.width * Self.scale), height = Int(Self.size.height * Self.scale)
        let uniforms = VisorUniforms(VisorFrame(), size: Self.size, scale: Self.scale, finish: .dark, texture: texture,
                                     hardware: hardware, tilt: .zero, time: 0)
        return (try #require(core.snapshot(uniforms, width: width, height: height)), width)
    }

    @Test func radioPanelsLeaveTheScreenLatchAndSurroundUntouched() throws {
        let bare = try plate(.beadBlasted)
        let radio = try plate(.beadBlasted, hardware: .standard)
        let (center, radius) = VisorUniforms.geometry(for: Self.size)
        let stride = bare.width * 4
        let top = Int((center.y - 1.3 * radius) * Self.scale) * stride
        let bottom = Int((center.y + 1.3 * radius) * Self.scale) * stride
        #expect(bare.pixels[top..<bottom].elementsEqual(radio.pixels[top..<bottom]))
        #expect(!bare.pixels[..<top].elementsEqual(radio.pixels[..<top]))
        #expect(!bare.pixels[bottom...].elementsEqual(radio.pixels[bottom...]))
    }

    /// Mean BGRA→RGB bytes over a square of `side` pixels at (x, y).
    private func mean(_ image: (pixels: [UInt8], width: Int), x: Int, y: Int, side: Int = 40) -> SIMD3<Double> {
        var sum = SIMD3<Double>.zero
        for row in y..<(y + side) {
            for column in x..<(x + side) {
                let i = (row * image.width + column) * 4
                sum += SIMD3(Double(image.pixels[i + 2]), Double(image.pixels[i + 1]), Double(image.pixels[i]))
            }
        }
        return sum / Double(side * side)
    }

    private func render(_ frame: VisorFrame, finish: VisorFinish, glare: Double = VisorFinish.defaultGlare,
                        blur: Double = 0) throws -> (pixels: [UInt8], width: Int) {
        let core = try #require(VisorRenderCore(colorFormat: .bgra8Unorm_srgb, bundle: visorShaderBundle))
        let width = Int(Self.size.width * Self.scale), height = Int(Self.size.height * Self.scale)
        let uniforms = VisorUniforms(frame, size: Self.size, scale: Self.scale, finish: finish, glare: glare,
                                     tilt: .zero, time: 1)
        return (try #require(core.snapshot(uniforms, blur: blur, width: width, height: height)), width)
    }

    /// The variance of the green channel's Laplacian over the whole image: high when sharp, low when soft.
    private static func sharpness(_ image: (pixels: [UInt8], width: Int)) -> Double {
        let height = image.pixels.count / 4 / image.width
        func green(_ x: Int, _ y: Int) -> Double { Double(image.pixels[(y * image.width + x) * 4 + 1]) }
        var values: [Double] = []
        for y in stride(from: 1, to: height - 1, by: 2) {
            for x in stride(from: 1, to: image.width - 1, by: 2) {
                values.append(4 * green(x, y) - green(x - 1, y) - green(x + 1, y) - green(x, y - 1) - green(x, y + 1))
            }
        }
        let mean = values.reduce(0, +) / Double(values.count)
        return values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
    }

    // The crossing focus pull: halfway through the push the hardware itself is soft, not just fading.
    @Test func theHatchGoesSoftAsTheLensRacksOntoTheApp() throws {
        let core = try #require(VisorRenderCore(colorFormat: .bgra8Unorm_srgb, bundle: visorShaderBundle))
        try #require(core.blurs)
        let script = VisorScript.unlock
        let pushes = script.time(where: \.zoom, reaches: 1.0001)
        let pose = script.pose(at: pushes + 0.12)
        let frame = VisorFrame(pose: pose)
        let sharp = try render(frame, finish: .dark)
        let soft = try render(frame, finish: .dark, blur: pose.hatchBlur * VisorPose.hatchBlurRadius * Self.scale)
        #expect(pose.hatchBlur > 0.3)
        #expect(Self.sharpness(soft) < Self.sharpness(sharp) * 0.3, "\(Self.sharpness(soft)) vs \(Self.sharpness(sharp))")
    }

    /// sRGB colours of the pixels between `inner` and `outer`, as fractions of the bezel's radius.
    private func ring(_ image: (pixels: [UInt8], width: Int), from inner: Double, to outer: Double)
        -> [SIMD3<Double>] {
        let (center, radius) = VisorUniforms.geometry(for: Self.size)
        let c = center * Self.scale, r = radius * Self.scale
        var colors: [SIMD3<Double>] = []
        for y in stride(from: Int(c.y - r), to: Int(c.y + r), by: 2) {
            for x in stride(from: Int(c.x - r), to: Int(c.x + r), by: 2) {
                let d = ((Double(x) - c.x) * (Double(x) - c.x) + (Double(y) - c.y) * (Double(y) - c.y)).squareRoot() / r
                guard d >= inner, d < outer else { continue }
                let i = (y * image.width + x) * 4
                colors.append(SIMD3(Double(image.pixels[i + 2]), Double(image.pixels[i + 1]), Double(image.pixels[i])))
            }
        }
        return colors
    }

    private static func luminance(_ c: SIMD3<Double>) -> Double {
        func linear(_ v: Double) -> Double { v <= 10.31 ? v / 3294.6 : pow((v / 255 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(c.x) + 0.7152 * linear(c.y) + 0.0722 * linear(c.z)
    }

    /// Yellow to amber: hue 35–62°, saturated and lit. The lime phosphor sits near 70–90°, the orange clip near 20°.
    private static func isYellow(_ c: SIMD3<Double>) -> Bool {
        let high = max(c.x, c.y, c.z), low = min(c.x, c.y, c.z)
        guard high > 50, (high - low) / high > 0.3, high == c.x || high == c.y else { return false }
        let hue: Double = high == c.x ? 60 * (c.y - c.z) / (high - low) : 60 * (2 + (c.z - c.x) / (high - low))
        return (35...62).contains(hue)
    }

    // Build 22: Slow Net and Offline Stall turned the eyes amber. A wait of any length stays lime.
    @Test(arguments: [2.0, 10, 18])
    func aLongWaitNeverTintsTheVisor(_ t: Double) throws {
        let boot = VisorBootChoreography(start: 0, wake: .scan, hasCeiling: false)
        let image = try render(boot.frame(at: t, rig: VisorCharacterRig(seed: 5)), finish: .dark)
        let glass = ring(image, from: 0, to: 0.82)
        #expect(glass.filter(Self.isYellow).isEmpty)
        #expect(glass.contains { $0.y > 180 && $0.y > $0.x * 1.1 }, "the eyes are lit lime")
    }

    /// The dark glass's brightest neutral reflection over the chassis tone around it, with the phosphor off.
    private func glareRatio(_ glare: Double) throws -> Double {
        let dark = VisorFrame(pose: VisorPose(level: 0))
        let image = try render(dark, finish: .dark, glare: glare)
        let neutral = ring(image, from: 0, to: 0.86).filter { max($0.x, $0.y, $0.z) - min($0.x, $0.y, $0.z) < 28 }
        let peak = neutral.map(Self.luminance).max() ?? 1
        let plate = ring(image, from: 1.06, to: 1.25).map(Self.luminance).sorted()
        return peak / plate[plate.count / 2]
    }

    // Kaush on 001efd1: 39× the chassis was too bright and 4.5× looked flat and dead. The default sits near 14×, and
    // the lab's Glare slider runs the whole range with the same highlight.
    @Test func theDarkGlassGlareSitsNearFourteenTimesTheChassis() throws {
        let standard = try glareRatio(VisorFinish.defaultGlare)
        #expect((12...16).contains(standard), "default glare \(standard)× chassis")
        let none = try glareRatio(0), full = try glareRatio(1)
        #expect(none < standard && standard < full, "\(none) < \(standard) < \(full)")
        let dark = VisorFrame(pose: VisorPose(level: 0))
        let light = try render(dark, finish: .light)
        let lightPeak = ring(light, from: 0, to: 0.86).map(Self.luminance).max() ?? 0
        #expect(lightPeak > 0.4, "light keeps its crisp glare")
    }

    // Kaush on run 8: the gunmetal "does not match the sidebar or the app's hardware looks". The plate is the app's
    // chassis: sidebarGround #141518 across the lower plate, lifting toward the Top Drawer's slab #24262A under the
    // softbox, neutral like both, never the blue cast of #1F2229.
    @Test(arguments: VisorTexture.allCases)
    func theDarkPlateIsTheSidebarsChassis(_ texture: VisorTexture) throws {
        let image = try plate(texture)
        let lower = mean(image, x: image.width / 2 - 20, y: 1_500)
        let topLeft = mean(image, x: 20, y: 40)
        #expect(abs(lower.x - 0x14) <= 3 && abs(lower.y - 0x15) <= 3 && abs(lower.z - 0x18) <= 3, "\(lower)")
        #expect(abs(topLeft.x - 0x24) <= 5 && abs(topLeft.y - 0x26) <= 5 && abs(topLeft.z - 0x2A) <= 5, "\(topLeft)")
        #expect(topLeft.z - topLeft.x < 9, "neutral, not blue: \(topLeft)")
    }

    // Fine brushed runs in hairlines: along a line the grain barely changes, across the lines it does.
    @Test func brushedHairlinesRunAlongThePlateAndBeadBlastIsEven() throws {
        func spread(_ image: (pixels: [UInt8], width: Int), alongRow: Bool) -> Double {
            let values = (0..<64).map { k -> Double in
                let (x, y) = alongRow ? (300 + k, 1_520) : (300, 1_520 + k)
                return Double(image.pixels[(y * image.width + x) * 4 + 1])
            }
            let steps = zip(values, values.dropFirst()).map { abs($1 - $0) }
            return steps.reduce(0, +) / Double(steps.count)
        }
        let brushed = try plate(.fineBrushed), bead = try plate(.beadBlasted)
        #expect(spread(brushed, alongRow: true) < spread(brushed, alongRow: false) * 0.7)
        let even = spread(bead, alongRow: true) / max(spread(bead, alongRow: false), 1e-6)
        #expect(even > 0.6 && even < 1.6)
        #expect(brushed.pixels != bead.pixels)
    }
}
#endif

struct PublicLaunchReadinessTests {
    @Test func readinessSettlesOnceEveryLaunchReadIsIn() {
        #expect(!PublicLaunchReadiness.booting.isReady)
        #expect(PublicLaunchReadiness.settled(offline: false) == .liveReady)
        #expect(PublicLaunchReadiness.settled(offline: true) == .offlineReady)
        #expect(PublicLaunchReadiness.liveReady.isReady && PublicLaunchReadiness.offlineReady.isReady)
    }

    // Kaush on 001efd1: the check-in card snapped in after the hatch had let him in, because the hatch opened as soon
    // as the archive did. Here the check-in read takes 1.2 s: the hatch's ready signal waits for it, and the first
    // screen at that moment is the first screen three seconds later.
    @Test @MainActor func theFirstScreenAtReadyIsTheFirstScreenThreeSecondsLater() async throws {
        let station = PublicStation(services: try PublicFixture.services(for: .today, checkInLatency: 1.2))
        let launched = ContinuousClock.now
        let start = Task { await station.start() }
        while !station.launchReadiness.isReady { try await Task.sleep(for: .milliseconds(5)) }
        let readyAfter = ContinuousClock.now - launched
        let atReady = (board: TodayBoard(station.inputs), cards: TodayAccountCards(in: station.inputs))
        #expect(readyAfter >= .seconds(1.2), "ready only once the check-in read is in")
        #expect(atReady.cards.checkIn != nil, "the check-in card is on the first screen")
        try await Task.sleep(for: .seconds(3))
        #expect(TodayBoard(station.inputs) == atReady.board)
        #expect(TodayAccountCards(in: station.inputs) == atReady.cards)
        await start.value
    }

    // Kaush on 1af46c5: every daily open waited on HoYoLAB (5 to 7 s on his phone) and played the whole ceremony.
    // With an earlier session's launch cache, Today is ready the moment the archive opens, every first-screen card
    // drawn: the check-in, the pass, the battery and the broadcast. The reads that land later bring newer values
    // (the fixture's archive is a day older than its network), but no card appears or goes.
    @Test @MainActor func aCachedOpenIsReadyBeforeAnyReadAndTheReadsAddOrRemoveNoCard() async throws {
        func cards(_ station: PublicStation) -> [String] {
            let board = TodayBoard(station.inputs), account = TodayAccountCards(in: station.inputs)
            return [board.battery != nil ? "battery" : nil, board.engagement != nil ? "engagement" : nil,
                    board.thisWeek != nil ? "this week" : nil, account.pass != nil ? "pass" : nil,
                    account.checkIn != nil ? "check-in" : nil, station.inputs.events != nil ? "broadcast" : nil,
                    station.inputs.banners != nil ? "banners" : nil, "slabs \(board.slabs.count)",
                    "active \(String(describing: board.activeNow).count > 0)"].compactMap(\.self)
        }
        for offline in [false, true] {
            let station = PublicStation(services: try PublicFixture.services(for: .today, latency: 0.4,
                                                                              offline: offline, warmCache: true))
            let start = Task { await station.start() }
            // What the station had in hand the moment it said ready.
            var atSignal: PublicLaunchProgress?
            station.onLaunchChange = { readiness, progress in
                if readiness.isReady, atSignal == nil { atSignal = progress }
            }
            while !station.launchReadiness.isReady { try await Task.sleep(for: .milliseconds(5)) }
            #expect(station.launchReadiness == .cachedReady)
            #expect(atSignal?.cache == true && atSignal?.feeds == false && atSignal?.refresh == false
                && atSignal?.checkIn == false, "\(String(describing: atSignal))")
            let atReady = cards(station)
            #expect(atReady.contains("check-in") && atReady.contains("broadcast") && atReady.contains("battery"))
            await start.value
            #expect(cards(station) == atReady)
            #expect(station.inputs.isOffline == offline)
        }
    }

    #if DEBUG || TESTFLIGHT
    // Run 10: Today proves its first screen drawn only from a pass that ran after readiness, with no art loading.
    @Test @MainActor func todaysProofCountsOnlyAfterReadinessWithNoArtLoading() async throws {
        let station = PublicStation(services: try PublicFixture.services(for: .today, latency: 0.4, warmCache: true))
        func screen(ready: Bool, art: Int) -> TodayFirstScreen {
            let board = TodayBoard(station.inputs)
            return TodayFirstScreen(board: board, cards: TodayAccountCards(in: station.inputs), inputs: station.inputs,
                                    ready: ready).loading(art)
        }
        station.todayDrew(screen(ready: false, art: 0))
        #expect(!station.launchProgress.drawn, "a pass before readiness drew from data nobody vouched for")
        let start = Task { await station.start() }
        while !station.launchReadiness.isReady { try await Task.sleep(for: .milliseconds(5)) }
        station.todayDrew(screen(ready: false, art: 0))
        station.todayDrew(screen(ready: true, art: 1))
        #expect(!station.launchProgress.drawn, "a stale pass, or art still loading, proves nothing")
        station.todayDrew(screen(ready: true, art: 0))
        #expect(station.launchProgress.drawn)
        #expect(station.launchSections.contains("battery") && station.launchSections.contains("check-in")
            && station.launchSections.contains { $0.hasPrefix("broadcast:") }, "\(station.launchSections)")
        await start.value
    }
    #endif

    @Test func aKeptCheckInCarriesItsStreakIntoANewDayAndStartsANewMonthOver() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "launch-cache-\(UUID().uuidString)")
        let cache = PublicLaunchCache(folder: folder)
        let account = try #require(HoYoLABAccountID(rawValue: "123456"))
        let rewards = [CheckIn.Reward(name: "Polychrome", count: 20)]
        let day = try #require(GameDay(year: 2026, month: 12, day: 9))
        cache.keep(CheckIn(signedToday: true, totalDays: 9, rewards: rewards), for: account, on: day)
        #expect(cache.checkIn(for: account, on: day) == CheckIn(signedToday: true, totalDays: 9, rewards: rewards))
        let tomorrow = try #require(GameDay(year: 2026, month: 12, day: 10))
        #expect(cache.checkIn(for: account, on: tomorrow) == CheckIn(signedToday: false, totalDays: 9, rewards: rewards))
        let nextMonth = try #require(GameDay(year: 2027, month: 1, day: 1))
        #expect(cache.checkIn(for: account, on: nextMonth) == CheckIn(signedToday: false, totalDays: 0, rewards: []))
        #expect(cache.checkIn(for: try #require(HoYoLABAccountID(rawValue: "999")), on: day) == nil)
    }

    @Test @MainActor func aStationIsReadyOnceItStarts() async throws {
        let station = PublicStation(services: try PublicFixture.services(for: .today))
        #expect(station.launchReadiness == .booting)
        await station.start()
        #expect(station.launchReadiness == .liveReady)
    }
}

#if DEBUG || TESTFLIGHT
// Run 9: the wait reads as work, not a stare, and the display never reads as "no signal".
struct VisorWaitTests {
    // Kaush on 1af46c5: a scan bar every 1.7 s "reads as mechanical". The bar is rare, and no two gaps, speeds or
    // brightnesses repeat, on any seed.
    @Test(arguments: 0..<12)
    func theScanBarIsRareAndNeverPeriodic(_ seed: Int) throws {
        let director = VisorDirector(seed: UInt64(seed), span: 120)
        let sweeps = director.sweeps
        try #require(sweeps.count >= 6)
        #expect(try #require(sweeps.first).at >= 2.5)
        let gaps = zip(sweeps, sweeps.dropFirst()).map { $1.at - $0.at }
        #expect(gaps.allSatisfy { $0 >= 4 }, "\(gaps)")
        func spread(_ values: [Double]) -> Double {
            let mean = values.reduce(0, +) / Double(values.count)
            return (values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count)).squareRoot()
        }
        #expect(spread(gaps) > 1.5, "gaps \(gaps)")
        #expect(spread(sweeps.map(\.duration)) > 0.1 && spread(sweeps.map(\.gain)) > 0.1)
        // About one pass every ten seconds, never the 1.7 s loop.
        #expect(Double(sweeps.count) / 120 < 0.2)
        // Between passes the display has no bar at all.
        #expect(director.face(at: try #require(sweeps.first).at - 0.1).sweep == -1)
    }

    // The readout shows only what the station reported: nothing before the first stage, each stage as it lands.
    @Test func theReadoutLightsOnlyTheStagesTheStationReported() {
        let rig = VisorCharacterRig(seed: 5)
        var boot = VisorBootChoreography(start: 0, wake: .scan, hasCeiling: false)
        #expect(boot.frame(at: 2, rig: rig).readout.alpha == 0)
        boot.progressed(done: 1, steps: 3, at: 0.1)
        let one = boot.frame(at: 2, rig: rig).readout
        #expect(one.style == .pips && one.steps == 3 && abs(one.lit - 1) < 1e-9 && one.alpha > 0.99)
        boot.progressed(done: 2, steps: 3, at: 3)
        #expect(abs(boot.frame(at: 3.1, rig: rig).readout.lit - 1.5) < 0.2)
        #expect(abs(boot.frame(at: 4, rig: rig).readout.lit - 2) < 1e-9)
        // A repeat report adds nothing.
        boot.progressed(done: 2, steps: 3, at: 5)
        #expect(boot.progress.stamps.count == 2)
    }

    // The reading eyes go to the readout's pending pip, then back up to check in.
    @Test func readingEyesWorkTheReadoutAndCheckBackIn() {
        let rig = VisorCharacterRig(seed: 9)
        var boot = VisorBootChoreography(start: 0, wake: .scan, hasCeiling: false)
        boot.progressed(done: 1, steps: 3, at: 0.1)
        let gazes = stride(from: 1.5, through: 20, by: 0.05).map { boot.frame(at: $0, rig: rig).face.gaze }
        #expect(gazes.contains { $0.y > 0.5 }, "the eyes read the readout")
        #expect(gazes.contains { abs($0.x) < 0.1 && abs($0.y) < 0.1 }, "and look back up")
        #expect(!gazes.contains { $0.y < -0.3 }, "no looks up and away while reading")
        var stare = VisorBootChoreography(start: 0, wake: .scan, hasCeiling: false)
        stare.waitStyle = .stare
        stare.progressed(done: 1, steps: 3, at: 0.1)
        #expect(!stride(from: 1.5, through: 20, by: 0.05).contains { stare.frame(at: $0, rig: rig).face.gaze.y > 0.5 })
    }

    // Run 10: the 0.3 s cap popped the hatch onto a Today that had not drawn yet (a near-black frame, then the deck's
    // power-on). A cached open opens one main-thread beat after Today's proof, however late that beat lands, and
    // never before it: the beat is what proves the proof's pass reached the screen.
    @Test func aCachedPopOpensOneBeatAfterTodaysProofAndNeverWithoutIt() throws {
        var stage = VisorStage()
        stage.boot(wake: .scan, seed: 1, readyAfter: nil, ceiling: true)
        stage.ready(cached: true)
        for frame in 0..<240 { _ = stage.render(at: 10 + Double(frame) / 120) }
        guard case .boot(let held?) = stage.playback else { throw CancellationError() }
        #expect(held.dataAt != nil && held.readyAt == nil, "no beat yet: the door holds")
        stage.mainBeat(at: 12, interval: 1.0 / 120)
        _ = stage.render(at: 12.005)
        guard case .boot(let stillHeld?) = stage.playback else { throw CancellationError() }
        #expect(stillHeld.readyAt == nil, "the beat that heard the proof is not yet proof of its commit")
        // The next beat comes 400 ms late behind the live reads: it still opens the door, on the pop.
        stage.mainBeat(at: 12.4, interval: 1.0 / 120)
        _ = stage.render(at: 12.41)
        guard case .boot(let opened?) = stage.playback else { throw CancellationError() }
        #expect(opened.readyAt != nil && opened.opening?.kind == .snap)
    }

    // A cached pop whose proof lands after the readout came up fades the readout as the pop begins, never cuts it.
    @Test func aLateCachedProofFadesTheReadoutInsteadOfCuttingIt() throws {
        let rig = VisorCharacterRig(seed: 4)
        var boot = VisorBootChoreography(start: 0, wake: .scan)
        boot.progressed(done: 1, steps: 3, at: 0.1)
        boot.dataReady(at: 1.0, cached: true)
        boot.ready(at: 1.02)
        #expect(try #require(boot.opening).kind == .snap)
        #expect(boot.frame(at: 0.99, rig: rig).readout.alpha > 0.9)
        let fading = boot.frame(at: 1.06, rig: rig).readout.alpha
        #expect(fading > 0.1 && fading < 0.9, "\(fading)")
        #expect(boot.frame(at: 1.13, rig: rig).readout.alpha == 0)
    }

    // Run 9: the unlock's host phase reads open as the camera arrives, a few frames before the boot is done, and the
    // slow path never wrote its frame trace or its end. Every opening hands both over, once.
    @Test(arguments: [0.05, 0.5])
    func everyOpeningHandsOverItsTraceAndEndOnce(_ readyAfter: Double) {
        var stage = VisorStage()
        stage.tracing = true
        stage.boot(wake: .scan, seed: 1, readyAfter: readyAfter, ceiling: true)
        var traces = 0
        for frame in 0..<720 {
            let t = 20 + Double(frame) / 120
            stage.mainBeat(at: t, interval: 1.0 / 120)
            let events = stage.render(at: t).events
            if events.trace != nil { traces += 1 }
            // Run 10: the host tears the hatch down on the first open frame; nothing is drawn after it.
            if events.phase == .open { break }
        }
        #expect(traces == 1 && stage.doneWall != nil)
    }

    // A cached open pops: no readout, no ready look.
    @Test func aCachedPopShowsNoReadout() {
        let rig = VisorCharacterRig(seed: 2)
        var boot = VisorBootChoreography(start: 0, wake: .scan)
        boot.progressed(done: 1, steps: 3, at: 0)
        boot.dataReady(at: 0, cached: true)
        boot.ready(at: 0.05)
        #expect(boot.opening?.kind == .snap)
        #expect(stride(from: 0.0, through: 0.5, by: 0.01).allSatisfy { boot.frame(at: $0, rig: rig).readout.alpha == 0 })
    }
}
#endif
