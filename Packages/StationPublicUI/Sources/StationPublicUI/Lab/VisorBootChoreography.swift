#if DEBUG || TESTFLIGHT
import Foundation

/// The character on top of the hardware pose: where it looks, how it feels, and the signal sweep.
struct VisorFace: Equatable {
    /// Free gaze, -1...1 on each axis, y down.
    var gaze = SIMD2<Double>.zero
    var blink = 0.0
    var happy = 0.0
    /// One eye wide, the other narrowed and lifted.
    var curious = 0.0
    /// The ring runs as a comet.
    var loading = 0.0
    /// Lids down, slow breath.
    var sleep = 0.0
    /// Drowsy half lids, head tilt and a warm amber tint: the signal is still tuning.
    var stalled = 0.0
    /// Eye bob in glass units, negative is up.
    var hop = 0.0
    /// Phosphor breathing, multiplies the pose level.
    var breath = 1.0
    /// The scanline sweep crossing the display, 0...1, or -1 when none is running.
    var sweep = -1.0

    /// This face faded toward the neutral one by `weight` (1 keeps it, 0 is neutral).
    func scaled(by weight: Double) -> VisorFace {
        var face = self
        face.gaze *= weight
        face.blink *= weight
        face.happy *= weight
        face.curious *= weight
        face.loading *= weight
        face.sleep *= weight
        face.stalled *= weight
        face.hop *= weight
        face.breath = 1 + (breath - 1) * weight
        face.sweep = weight > 0.5 ? sweep : -1
        return face
    }

    /// The expression a lab picker holds, as weights over this face.
    static func expression(_ expression: VisorExpression) -> VisorFace {
        var face = VisorFace()
        switch expression {
        case .idle: break
        case .happy: face.happy = 1
        case .curious: face.curious = 1
        case .loading: face.loading = 1
        case .sleep: face.sleep = 1
        case .stalled: face.stalled = 1
        }
        return face
    }

    /// Expression weights laid over a living face: the stronger of the two wins.
    func holding(_ weights: VisorFace) -> VisorFace {
        var face = self
        face.happy = max(happy, weights.happy)
        face.curious = max(curious, weights.curious)
        face.loading = max(loading, weights.loading)
        face.sleep = max(sleep, weights.sleep)
        face.stalled = max(stalled, weights.stalled)
        return face
    }

    static func mix(_ a: VisorFace, _ b: VisorFace, _ k: Double) -> VisorFace {
        func lerp(_ x: Double, _ y: Double) -> Double { x + (y - x) * k }
        var face = VisorFace()
        face.gaze = a.gaze + (b.gaze - a.gaze) * k
        face.blink = lerp(a.blink, b.blink)
        face.happy = lerp(a.happy, b.happy)
        face.curious = lerp(a.curious, b.curious)
        face.loading = lerp(a.loading, b.loading)
        face.sleep = lerp(a.sleep, b.sleep)
        face.stalled = lerp(a.stalled, b.stalled)
        face.hop = lerp(a.hop, b.hop)
        face.breath = lerp(a.breath, b.breath)
        face.sweep = k < 0.5 ? a.sweep : b.sweep
        return face
    }
}

/// Everything one frame of the hatch shows.
struct VisorFrame: Equatable {
    var pose = VisorPose.awake
    var face = VisorFace()

    var level: Double {
        let sleepy = 1 - 0.3 * face.sleep
        return pose.level * face.breath * sleepy
    }

    var amber: Double { face.stalled }
    var eyes: VisorEyes { VisorEyes(pose: pose, face: face) }
}

/// One eye as the shader draws it: a constant-stroke ring whose vertical radius collapses to 0 when shut.
struct VisorEye: Equatable {
    /// The phosphor stroke in glass units. Must match `eyeStroke` in VisorHatch.metal.
    static let stroke = 0.056
    static let openRadii = SIMD2<Double>(0.236, 0.28)
    /// How much wider a shut eye gets, so the lid keeps the open eye's volume.
    static let closedStretch = 1.12

    var center: SIMD2<Double>
    var radii: SIMD2<Double>
    /// How far the lid's middle sags (y down), the sleeping `︶`.
    var bow: Double
    /// 0 a full ring, 1 only the top arc (`^`).
    var arc: Double
    var tilt: Double
    var comet: Double
}

struct VisorEyes: Equatable {
    var left: VisorEye
    var right: VisorEye

    init(pose: VisorPose, face: VisorFace) {
        let blink = min(max(max(pose.blink, face.blink), 0), 1)
        let happy = min(max(max(pose.happy, face.happy), 0), 1)
        let look = face.gaze * 0.13 + (SIMD2(0.12, -0.13) - face.gaze * 0.13) * pose.glance
        let open = min(max(pose.expand, 0), 1)
        func eye(_ side: Double) -> VisorEye {
            let squint = side > 0 ? 0.42 * face.curious : 0
            let lid = min(max(max(blink, face.sleep, 0.5 * face.stalled, squint), 0), 1)
            var radii = VisorEye.openRadii
            if side < 0 { radii *= 1 + 0.1 * face.curious }
            radii.y *= 1 - 0.26 * happy
            radii.y *= (1 - lid) * open
            radii.x *= 1 + (VisorEye.closedStretch - 1) * lid
            var center = SIMD2(side * 0.465, -0.05) + look
            center.y += pose.hop + face.hop + 0.05 * happy
            // Lids close down toward the lower rim, so a shut eye rests a little low.
            center.y += VisorEye.openRadii.y * 0.3 * max(blink, face.sleep)
            if side > 0 { center.y -= 0.03 * face.curious }
            let bow = 0.055 * lid + 0.015 * face.sleep
            let tilt = side * 0.14 * face.stalled - (side > 0 ? 0.08 * face.curious : 0)
            return VisorEye(center: center, radii: radii, bow: bow, arc: happy, tilt: tilt, comet: face.loading)
        }
        left = eye(-1)
        right = eye(1)
    }
}

/// Eye direction that springs toward the latest touch without a per-frame state write.
struct VisorGaze {
    private var from = SIMD2<Double>.zero
    private var to = SIMD2<Double>.zero
    private var since = -Double.infinity

    init(at value: SIMD2<Double> = .zero) {
        from = value
        to = value
    }

    func value(at now: Double) -> SIMD2<Double> {
        // Before the retarget the gaze sits at `from`; a negative age would blow the exponential up to infinity.
        let k = 1 - exp(-max(now - since, 0) * 14)
        return from + (to - from) * k
    }

    mutating func retarget(to target: SIMD2<Double>, at now: Double) {
        from = value(at: now)
        to = target
        since = now
    }
}

/// The living loop: varied blinks, curious glances on a spring, breathing, a signal sweep, and pokes.
/// A pure function of time plus the touch, so the renderer reads it per frame without writing any state.
struct VisorCharacterRig {
    static let looks: [SIMD2<Double>] = [
        [0, 0], [0.95, -0.95], [-0.85, 0.1], [0.75, -0.15], [0.1, 0.65], [-0.55, -0.55], [0.45, 0.3],
    ]
    /// Looks at the clip, down and up-left lift one eye in curiosity.
    static let curiousLooks: Set<Int> = [1, 4, 5]
    /// The first glance, up at the orange clip, comes this soon so nobody watches still eyes.
    static let firstGlance = 0.35
    static let glanceEvery = 1.05
    static let blinkEvery = 2.4
    static let breathPeriod = 2.6

    private var touch: Touch?

    private struct Touch {
        var gaze: VisorGaze
        var began: Double
        var ended: Double?
    }

    /// A finger landed on the visor: blink at it, perk up, and follow it.
    mutating func touchBegan(at point: SIMD2<Double>, time: Double) {
        var gaze = VisorGaze(at: face(at: time).gaze)
        gaze.retarget(to: point, at: time)
        touch = Touch(gaze: gaze, began: time)
    }

    mutating func touchMoved(to point: SIMD2<Double>, time: Double) {
        guard touch?.ended == nil else { return touchBegan(at: point, time: time) }
        touch?.gaze.retarget(to: point, at: time)
    }

    mutating func touchEnded(time: Double) {
        touch?.ended = time
    }

    /// The face `t` seconds into the loop. `stalled` 0...1 turns it drowsy and amber.
    func face(at t: Double, stalled: Double = 0) -> VisorFace {
        var face = VisorFace()
        let breath = sin(2 * .pi * t / (Self.breathPeriod * (1 + 0.5 * stalled)))
        face.breath = 0.95 + 0.05 * breath
        face.hop = 0.006 * sin(2 * .pi * t / Self.breathPeriod + 1.2)
        face.blink = Self.blink(at: t)
        let (gaze, curious) = Self.glance(at: t)
        let drowse = SIMD2(-0.25 + 0.15 * sin(t * 0.9), 0.4)
        face.gaze = gaze + (drowse - gaze) * (0.6 * stalled)
        face.curious = curious * (1 - stalled)
        face.stalled = stalled
        let sweep = (t.truncatingRemainder(dividingBy: 1.7)) / 0.95
        face.sweep = t >= 0 && sweep < 1 ? sweep : -1

        if let touch {
            let hold = touch.ended.map { 1 - Self.smooth((t - $0) / 0.35) } ?? 1
            if hold > 0 {
                face.gaze += (touch.gaze.value(at: t) - face.gaze) * hold
                let since = t - touch.began
                face.blink = max(face.blink, Self.blinkCurve(since))
                let pulse = since > 0 ? exp(-since / 0.28) * Self.smooth(since / 0.08) : 0
                face.happy = max(face.happy, 0.45 * pulse)
                face.hop -= 0.03 * pulse
            }
        }
        return face
    }

    /// A blink: shut in 60 ms, a beat closed, open in 110 ms.
    static func blinkCurve(_ x: Double) -> Double {
        switch x {
        case ..<0: 0
        case ..<0.06: (x / 0.06) * (x / 0.06)
        case ..<0.085: 1
        case ..<0.195: 1 - smooth((x - 0.085) / 0.11)
        default: 0
        }
    }

    /// Blinks at varied times, about every 1.8–3.4 s, sometimes doubled. The first comes 0.3 s in.
    static func blink(at t: Double) -> Double {
        guard t >= 0 else { return 0 }
        let cell = Int(t / blinkEvery)
        var value = 0.0
        for k in max(cell - 1, 0)...cell {
            let at = Double(k) * blinkEvery + (k == 0 ? 0.3 : 0.35 + 1.5 * unit(k, 2))
            value = max(value, blinkCurve(t - at))
            if unit(k, 3) < 0.3 { value = max(value, blinkCurve(t - at - 0.24)) }
        }
        return value
    }

    /// Where the eyes look and how curious they are: a new look about every second, sprung with a little overshoot.
    static func glance(at t: Double) -> (SIMD2<Double>, Double) {
        guard t > 0 else { return (.zero, 0) }
        func switchTime(_ i: Int) -> Double {
            i <= 1 ? firstGlance * Double(i) : firstGlance + Double(i - 1) * glanceEvery + 0.25 * unit(i, 1)
        }
        func look(_ i: Int) -> Int { i <= 0 ? 0 : i % looks.count }
        var i = Int(t / glanceEvery) + 1
        while i > 0, t < switchTime(i) { i -= 1 }
        guard i >= 1 else { return (.zero, 0) }
        let since = t - switchTime(i)
        let from = looks[look(i - 1)], to = looks[look(i)]
        let gaze = from + (to - from) * spring(since)
        let curiousFrom = curiousLooks.contains(look(i - 1)) ? 0.55 : 0
        let curiousTo = curiousLooks.contains(look(i)) ? 0.55 : 0
        return (gaze, curiousFrom + (curiousTo - curiousFrom) * smooth(since / 0.2))
    }

    /// An underdamped spring's step response: quick, with about 8% overshoot.
    static func spring(_ t: Double, response: Double = 0.26, damping: Double = 0.62) -> Double {
        guard t > 0 else { return 0 }
        let omega = 2 * .pi / response
        let damped = omega * (1 - damping * damping).squareRoot()
        return 1 - exp(-damping * omega * t) * (cos(damped * t) + damping * omega / damped * sin(damped * t))
    }

    static func smooth(_ x: Double) -> Double {
        let x = min(max(x, 0), 1)
        return x * x * (3 - 2 * x)
    }

    static func unit(_ i: Int, _ salt: Int) -> Double {
        let x = sin(Double(i) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return x - x.rounded(.down)
    }
}

/// The boot: ignition, then either straight through (data ready) or the living loop until it is, then the payoff.
/// A pure function of time and the ready signal, so the renderer evaluates it per frame and tests can scrub it.
struct VisorBootChoreography {
    /// Ready by here takes the fast path; later readiness waits in the loop and opens with the payoff.
    static let commit = 0.17
    /// Still waiting here: the face turns drowsy and amber.
    static let stallAfter = 1.5
    /// Never hold anyone longer than this: open onto cached or offline data.
    static let ceiling = 2.2

    enum Opening: Equatable {
        case fast, payoff, crossfade

        var script: VisorScript {
            switch self {
            case .fast: .fastPath
            case .payoff: .payoff
            case .crossfade: .crossfade
            }
        }
    }

    enum Phase: Equatable {
        case igniting, waiting, stalled, opening, done
    }

    let start: Double
    let reduceMotion: Bool
    let hasCeiling: Bool
    private(set) var readyAt: Double?

    init(start: Double, reduceMotion: Bool = false, readyAt: Double? = nil, hasCeiling: Bool = true) {
        self.start = start
        self.reduceMotion = reduceMotion
        self.hasCeiling = hasCeiling
        self.readyAt = readyAt.map { max($0, start) }
    }

    /// The data is in. The first signal wins.
    mutating func ready(at time: Double) {
        if readyAt == nil { readyAt = max(time, start) }
    }

    /// When the opening starts, and which one, once it is known.
    var opening: (kind: Opening, at: Double)? {
        let ceiling = hasCeiling ? start + Self.ceiling : nil
        guard let ready = [readyAt, ceiling].compactMap(\.self).min() else { return nil }
        if reduceMotion { return (.crossfade, ready) }
        if ready - start <= Self.commit { return (.fast, start) }
        return (.payoff, ready)
    }

    /// When the clip lets go, for the haptic.
    var click: Double? {
        guard let opening, let click = opening.kind.script.click else { return nil }
        return opening.at + click
    }

    var end: Double? {
        opening.map { $0.at + $0.kind.script.duration }
    }

    func phase(at t: Double) -> Phase {
        if let end, t >= end { return .done }
        if let opening, t >= opening.at, opening.kind != .fast || t - start >= Self.commit { return .opening }
        if !reduceMotion, t - start < Self.commit { return .igniting }
        return stalled(at: t) > 0.5 ? .stalled : .waiting
    }

    func stalled(at t: Double) -> Double {
        VisorCharacterRig.smooth((t - start - Self.stallAfter) / 0.35)
    }

    func frame(at t: Double, rig: VisorCharacterRig) -> VisorFrame {
        let elapsed = t - start
        if reduceMotion {
            guard let opening, t >= opening.at else { return VisorFrame() }
            return VisorFrame(pose: VisorScript.crossfade.pose(at: t - opening.at))
        }
        if let opening, t >= opening.at {
            if opening.kind == .fast { return VisorFrame(pose: VisorScript.fastPath.pose(at: elapsed)) }
            let local = t - opening.at
            let loop = waiting(at: t, rig: rig)
            let face = loop.face.scaled(by: 1 - VisorCharacterRig.smooth(local / 0.09))
            return VisorFrame(pose: VisorScript.payoff.pose(at: local), face: face)
        }
        if elapsed < Self.commit { return VisorFrame(pose: VisorScript.fastPath.pose(at: max(elapsed, 0))) }
        return waiting(at: t, rig: rig)
    }

    /// The living loop's own clock at boot time `t`: the rig's face and its touches both run on it.
    func loopTime(at t: Double) -> Double { t - start - Self.commit }

    private func waiting(at t: Double, rig: VisorCharacterRig) -> VisorFrame {
        VisorFrame(face: rig.face(at: loopTime(at: t), stalled: stalled(at: t)))
    }
}

/// Animation time. It follows the display, but each drawn frame advances it by at most a thirtieth of a second,
/// so a main-thread stall during launch slows the hatch for a beat instead of skipping the clip, door and zoom.
struct VisorClock {
    static let maxStep = 1.0 / 30
    private(set) var time = 0.0
    private var wall: Double?

    /// Moves to a frame drawn at wall time `now`. Returns the real gap since the previous frame, nil on the first.
    @discardableResult
    mutating func advance(to now: Double) -> Double? {
        defer { wall = now }
        guard let wall else { return nil }
        let gap = now - wall
        time += min(max(gap, 0), Self.maxStep)
        return gap
    }
}

/// Holds the door until the app behind it is ready to use: the data signal, a settle for the screen to lay out,
/// then a run of frames that each land on the display's refresh, proving the main thread and GPU are calm.
struct VisorCalmGate {
    static let settle = 0.08
    static let calmFrames = 4
    private(set) var readySince: Double?
    private var calm = 0

    /// The data is in, at animation time `time`. The first signal wins; the calm count starts over from here.
    mutating func ready(at time: Double) {
        guard readySince == nil else { return }
        readySince = time
        calm = 0
    }

    /// Records a drawn frame and its real gap on a display refreshing every `interval` seconds. True once the app
    /// is ready and calm. A calm frame lands within half a refresh of its slot, so one dropped frame starts over.
    mutating func frame(gap: Double?, at time: Double, interval: Double) -> Bool {
        if let gap { calm = gap <= interval * 1.5 ? calm + 1 : 0 }
        guard let readySince else { return false }
        return time - readySince >= Self.settle && calm >= Self.calmFrames
    }
}

/// Whether the Visor Hatch plays over the app's real cold launch.
enum VisorColdLaunch {
    static let enabledKey = "visorColdLaunchEnabled"
    static let finishKey = "visorFinish"
    /// Labs, fixtures and tests own the screen at launch: the hatch stays out of their way.
    static let bypassArguments: Set<String> = ["-artLab", "-visorHatchLab", "-PublicFixture"]

    static func runs(arguments: [String], environment: [String: String], enabled: Bool) -> Bool {
        enabled
            && !arguments.contains(where: bypassArguments.contains)
            && environment["XCTestConfigurationFilePath"] == nil
    }
}
#endif
