#if DEBUG || TESTFLIGHT
import Foundation

/// The character on top of the hardware pose: where it looks and how it feels.
nonisolated struct VisorFace: Equatable {
    /// Free gaze, -1...1 on each axis, y down.
    var gaze = SIMD2<Double>.zero
    /// Both lids, 0 open and 1 shut.
    var blink = 0.0
    /// Each lid on its own (left, right), on top of `blink`: staggered blinks and one-eyed peeks.
    var lids = SIMD2<Double>.zero
    /// Each eye's size (left, right): asymmetric peeks and eager widening.
    var scale = SIMD2<Double>(1, 1)
    var happy = 0.0
    /// One eye wide, the other narrowed and lifted: the "huh?".
    var curious = 0.0
    /// The ring runs as a comet.
    var loading = 0.0
    /// Lids down, slow breath.
    var sleep = 0.0
    /// Settled in for a long wait: lids a little lower and softer. Never asleep, never a warning.
    var settle = 0.0
    /// Eye bob in glass units, negative is up.
    var hop = 0.0
    /// Phosphor glow, multiplies the pose level: breathing while awake, 0 to 1 as the tube wakes.
    var breath = 1.0
    /// The rare scan bar crossing the display, 0...1, or -1 when none is running.
    var sweep = -1.0
    /// How bright this pass of the scan bar is, already faded at its ends.
    var sweepGain = 0.0

    /// This face faded toward the neutral one by `weight` (1 keeps it, 0 is neutral).
    func scaled(by weight: Double) -> VisorFace {
        var face = self
        face.gaze *= weight
        face.blink *= weight
        face.lids *= weight
        face.scale = 1 + (scale - 1) * weight
        face.happy *= weight
        face.curious *= weight
        face.loading *= weight
        face.sleep *= weight
        face.settle *= weight
        face.hop *= weight
        face.breath = 1 + (breath - 1) * weight
        face.sweepGain *= weight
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
        case .settled: face.settle = 1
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
        face.settle = max(settle, weights.settle)
        return face
    }

    static func mix(_ a: VisorFace, _ b: VisorFace, _ k: Double) -> VisorFace {
        func lerp(_ x: Double, _ y: Double) -> Double { x + (y - x) * k }
        var face = VisorFace()
        face.gaze = a.gaze + (b.gaze - a.gaze) * k
        face.blink = lerp(a.blink, b.blink)
        face.lids = a.lids + (b.lids - a.lids) * k
        face.scale = a.scale + (b.scale - a.scale) * k
        face.happy = lerp(a.happy, b.happy)
        face.curious = lerp(a.curious, b.curious)
        face.loading = lerp(a.loading, b.loading)
        face.sleep = lerp(a.sleep, b.sleep)
        face.settle = lerp(a.settle, b.settle)
        face.hop = lerp(a.hop, b.hop)
        face.breath = lerp(a.breath, b.breath)
        face.sweep = k < 0.5 ? a.sweep : b.sweep
        face.sweepGain = k < 0.5 ? a.sweepGain * (1 - k) : b.sweepGain * k
        return face
    }
}

/// How the eyes spend a wait the app is still loading through.
nonisolated enum VisorWaitStyle: String, CaseIterable {
    /// They read the progress readout under them, now and then glancing up to check in. The default.
    case reading
    /// They look up and away as if working something out, and back.
    case thinking
    /// The run 6 loop: mostly at the user, with looks around the room.
    case stare

    static let standard = VisorWaitStyle.reading

    var title: String {
        switch self {
        case .reading: "Reading"
        case .thinking: "Thinking"
        case .stare: "Stare"
        }
    }
}

/// The tiny progress readout on the pocket display, under the eyes.
nonisolated enum VisorReadoutStyle: String, CaseIterable {
    /// One phosphor pip per launch stage. The default.
    case pips
    /// A short bar in one segment per stage.
    case bar
    case off

    static let standard = VisorReadoutStyle.pips

    var title: String {
        switch self {
        case .pips: "Pips"
        case .bar: "Bar"
        case .off: "Off"
        }
    }

    /// The shader's switch: matches `readout` in VisorHatch.metal.
    var index: Float {
        switch self {
        case .off: 0
        case .pips: 1
        case .bar: 2
        }
    }
}

/// The launch's real progress (`PublicLaunchProgress`), stamped on the boot's clock as each stage came in.
nonisolated struct VisorProgress: Equatable {
    /// How many stages there are: cache, sync and, for a linked account, the check-in. 0 before the station says.
    var steps = 0
    /// When each stage came in, in order.
    var stamps: [Double] = []

    mutating func update(done: Int, steps: Int, at time: Double) {
        self.steps = steps
        while stamps.count < min(done, steps) { stamps.append(time) }
    }

    /// The stages in by `t`, each lighting over a quarter second.
    func lit(at t: Double) -> Double {
        stamps.reduce(0) { $0 + VisorSpring.smooth((t - $1) / 0.25) }
    }

    /// The stage still out at `t` (the last one once all are in).
    func current(at t: Double) -> Int {
        min(stamps.filter { $0 <= t }.count, max(steps - 1, 0))
    }
}

/// The readout as the shader draws it.
nonisolated struct VisorReadout: Equatable {
    var style = VisorReadoutStyle.off
    var steps = 0
    var lit = 0.0
    var alpha = 0.0
}

/// Everything one frame of the hatch shows.
nonisolated struct VisorFrame: Equatable {
    var pose = VisorPose.awake
    var face = VisorFace()
    var readout = VisorReadout()

    var level: Double {
        let sleepy = 1 - 0.3 * face.sleep
        return pose.level * face.breath * sleepy
    }

    var eyes: VisorEyes { VisorEyes(pose: pose, face: face) }
}

/// One eye as the shader draws it: a constant-stroke ring whose vertical radius collapses to 0 when shut.
nonisolated struct VisorEye: Equatable {
    /// The phosphor stroke in glass units. Must match `eyeStroke` in VisorHatch.metal.
    static let stroke = 0.056
    static let openRadii = SIMD2<Double>(0.236, 0.28)
    /// How much wider a shut eye gets, so the lid keeps the open eye's volume.
    static let closedStretch = 1.12

    var center: SIMD2<Double>
    var radii: SIMD2<Double>
    /// How far the lid's middle sags (y down), the sleeping `︶`.
    var bow: Double
    /// 0 a full ring, 1 only the top arc (`^`). In between, the ring trims from the bottom up.
    var arc: Double
    var tilt: Double
    var comet: Double
}

nonisolated struct VisorEyes: Equatable {
    /// Where the eyes sit when they look at the orange clip at 2 o'clock.
    static let latch = SIMD2<Double>(0.09, -0.13)

    var left: VisorEye
    var right: VisorEye

    init(pose: VisorPose, face: VisorFace) {
        func unit(_ x: Double) -> Double { min(max(x, 0), 1) }
        let blink = unit(max(pose.blink, face.blink))
        let happy = unit(face.happy)
        let look = face.gaze * 0.13 + (Self.latch - face.gaze * 0.13) * pose.glance
        func eye(_ side: Double, _ index: Int) -> VisorEye {
            let squint = side > 0 ? 0.42 * face.curious : 0
            let shut = unit(max(blink, face.lids[index], face.sleep))
            let lid = unit(max(shut, VisorDirector.settledLid * face.settle, squint))
            var radii = VisorEye.openRadii * face.scale[index] * (1 + pose.widen)
            if side < 0 { radii *= 1 + 0.1 * face.curious }
            radii.y *= 1 - 0.26 * happy
            radii.y *= 1 - lid
            radii.x *= 1 + (VisorEye.closedStretch - 1) * lid
            var center = SIMD2(side * 0.465, -0.05) + look
            center.y += face.hop + 0.05 * happy
            // Lids close down toward the lower rim, so a shut eye rests a little low.
            center.y += VisorEye.openRadii.y * 0.3 * shut
            if side > 0 { center.y -= 0.03 * face.curious }
            let bow = 0.055 * lid + 0.015 * face.sleep
            let tilt = side > 0 ? -0.08 * face.curious : 0
            return VisorEye(center: center, radii: radii, bow: bow, arc: happy, tilt: tilt, comet: face.loading)
        }
        left = eye(-1, 0)
        right = eye(1, 1)
    }
}

/// The motion primitives every part of the face is built from.
nonisolated enum VisorSpring {
    /// An underdamped spring's step response: quick, with about 8% overshoot at the defaults.
    static func step(_ t: Double, response: Double = 0.26, damping: Double = 0.62) -> Double {
        guard t > 0 else { return 0 }
        let omega = 2 * .pi / response
        let damped = omega * (1 - damping * damping).squareRoot()
        return 1 - exp(-damping * omega * t) * (cos(damped * t) + damping * omega / damped * sin(damped * t))
    }

    static func smooth(_ x: Double) -> Double {
        let x = min(max(x, 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// Up over `rise`, held, down over `fall`.
    static func pulse(_ t: Double, rise: Double, hold: Double, fall: Double) -> Double {
        smooth(t / rise) - smooth((t - rise - hold) / fall)
    }

    /// A blink: shut in 60 ms, a beat closed, open in 110 ms.
    static func blink(_ x: Double) -> Double {
        switch x {
        case ..<0: 0
        case ..<0.06: (x / 0.06) * (x / 0.06)
        case ..<0.085: 1
        case ..<0.195: 1 - smooth((x - 0.085) / 0.11)
        default: 0
        }
    }
}

/// SplitMix64: a seeded stream, so every launch can differ while tests stay reproducible.
nonisolated struct VisorRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// How the eyes wake on a cold launch. Each starts from dark glass on frame 0, so a launch hitch freezes on a calm
/// still, and each ends on a neutral open face for the living loop. Consecutive launches never repeat one.
nonisolated enum VisorWake: String, CaseIterable {
    /// Plump closed lids glow up, an unhurried blink open, a small settle blink.
    case cozy
    /// The left eye opens a beat ahead of the right, a little bigger, before both settle.
    case peek
    /// A crisp phosphor bloom, then a look down-left and across, like checking the room.
    case scan
    /// Eyes pop open with a buoyant hop and an eager widen.
    case bounce

    static let storeKey = "visorLastWake"

    var title: String {
        switch self {
        case .cozy: "Cozy Stretch"
        case .peek: "Asymmetric Peek"
        case .scan: "Curious Scan"
        case .bounce: "Perky Bounce"
        }
    }

    /// When the eyes are open and settled enough for the unlock to steer them.
    var awake: Double {
        switch self {
        case .cozy: 0.75
        case .peek: 0.5
        case .scan: 0.4
        case .bounce: 0.4
        }
    }

    /// When the wake has handed over to the living loop.
    var duration: Double {
        switch self {
        case .cozy: 1.2
        case .peek: 0.95
        case .scan: 1.15
        case .bounce: 0.9
        }
    }

    static func next(after last: VisorWake?, using random: inout some RandomNumberGenerator) -> VisorWake {
        allCases.filter { $0 != last }.randomElement(using: &random) ?? .scan
    }

    func face(at t: Double) -> VisorFace {
        typealias S = VisorSpring
        var face = VisorFace()
        func glow(_ from: Double, over: Double) -> Double { S.smooth((t - from) / over) }
        func shut(until from: Double, over: Double) -> Double { 1 - S.smooth((t - from) / over) }
        switch self {
        case .cozy:
            face.breath = glow(0.05, over: 0.3)
            face.blink = max(shut(until: 0.42, over: 0.3), 0.6 * S.blink(t - 0.92))
        case .peek:
            face.breath = glow(0.04, over: 0.18)
            face.lids = SIMD2(shut(until: 0.26, over: 0.14), shut(until: 0.315, over: 0.14))
            let settle = S.smooth((t - 0.38) / 0.45)
            face.scale = SIMD2(1.08, 0.93) + (SIMD2(1, 1) - SIMD2(1.08, 0.93)) * settle
            face.gaze = SIMD2(-0.3, 0.12) * (1 - settle)
        case .scan:
            face.breath = glow(0.03, over: 0.08)
            face.blink = shut(until: 0.1, over: 0.1)
            let downLeft = SIMD2(-0.7, 0.45), across = SIMD2(0.75, 0.1)
            face.gaze = downLeft * S.step(t - 0.24) + (across - downLeft) * S.step(t - 0.55)
                - across * S.smooth((t - 0.82) / 0.3)
        case .bounce:
            face.breath = glow(0.04, over: 0.1)
            face.blink = shut(until: 0.14, over: 0.1)
            let k = t - 0.18
            let hop = k > 0 ? sin(k * 2 * .pi / 0.4) * exp(-k * 5) : 0
            face.hop = -0.05 * hop * (1 - S.smooth((t - 0.6) / 0.25))
            face.scale = SIMD2(1, 1) * (1 + 0.1 * (1 - S.smooth((t - 0.24) / 0.5)))
        }
        return face
    }
}

/// The living loop while the app gets ready: a small creature content to wait. A seeded director plans a few
/// purposeful looks, each eased onto a target and held (mostly at the user, now and then the clip, a corner or the
/// floor, then back), and an unhurried blink every few seconds, both lids together. After about seven seconds it
/// settles in: lids a little lower, slower blinks and breath, and now and then a content `^ ^`. Variety comes from
/// timing and targets, never from more activity, and nothing about it ever reads as a warning.
nonisolated struct VisorDirector {
    /// A move onto `gaze`, starting at `at` and eased over `travel`, then held until the next one.
    struct Look: Equatable {
        let at: Double
        let gaze: SIMD2<Double>
        let travel: Double
    }

    /// One pass of the rare scan bar.
    struct Sweep: Equatable {
        let at: Double
        let duration: Double
        let gain: Double
    }

    /// What the eyes busy themselves with while they wait: in place of each look around the room.
    enum Task: Equatable {
        /// The progress readout's stage `pip` of `of`, under the eyes.
        case reading(pip: Int, of: Int)
        /// Up and away, working it out.
        case thinking

        /// Where look `index` goes instead of the room.
        func target(_ index: Int) -> SIMD2<Double> {
            switch self {
            case .reading(let pip, let of):
                // The readout's pips sit nine matrix cells (0.3 glass units) apart, 0.52 below the middle.
                SIMD2(Double(pip) - Double(of - 1) / 2, 0.8)
            case .thinking:
                index % 4 < 2 ? SIMD2(-0.55, -0.6) : SIMD2(0.5, -0.55)
            }
        }

        /// The small reading sweep across the pip while the eyes are on it.
        func drift(at t: Double) -> SIMD2<Double> {
            if case .reading = self { return SIMD2(0.12 * sin(2 * .pi * t / 1.5), 0) }
            return .zero
        }
    }

    struct Blink: Equatable {
        let at: Double
        let double: Bool
        /// 1 is the brisk default; a settled blink is slower.
        let pace: Double
    }

    /// Looking at the user.
    static let contact = SIMD2<Double>.zero
    /// The orange clip at 2 o'clock: the free-gaze twin of `VisorEyes.latch`.
    static let latchGaze = VisorEyes.latch / 0.13
    /// Where a look away goes: the clip, the corners, the floor and the sides.
    static let places: [SIMD2<Double>] = [
        latchGaze, [-0.7, -0.45], [0.7, -0.45], [-0.65, 0.5], [0.65, 0.5], [0, 0.62], [-0.8, 0.05], [0.8, 0.05],
    ]
    static let contactHold = 1.5...3.0
    static let awayHold = 1.2...2.5
    static let blinkGap = 3.0...6.0
    /// At most one double blink this often.
    static let doubleGap = 15.0
    /// How low the lids sit once settled in.
    static let settledLid = 0.16

    let looks: [Look]
    let blinks: [Blink]
    /// When a settled, content `^ ^` starts.
    let smiles: [Double]
    /// The scan bar: rare, at jittered gaps with skips, each pass its own speed and brightness, so it never reads as
    /// a loop (Kaush on 1af46c5: a bar every 1.7 s was the "no signal" look).
    let sweeps: [Sweep]

    init(seed: UInt64, span: Double = 120) {
        var random = VisorRandom(seed: seed)
        func roll(_ range: ClosedRange<Double>) -> Double { Double.random(in: range, using: &random) }

        var looks = [Look(at: 0, gaze: Self.contact, travel: 0.001)]
        var smiles: [Double] = []
        var t = roll(Self.contactHold)
        var last: SIMD2<Double>?
        while t < span {
            let slow = 1 + 0.3 * Self.settle(at: t)
            let place = Self.places.filter { $0 != last }.randomElement(using: &random) ?? Self.latchGaze
            last = place
            let out = roll(0.5...0.8) * slow
            looks.append(Look(at: t, gaze: place, travel: out))
            t += out + roll(Self.awayHold) * slow
            let back = roll(0.4...0.6) * slow
            let jitter = SIMD2(roll(-0.05...0.05), roll(-0.04...0.04))
            looks.append(Look(at: t, gaze: Self.contact + jitter, travel: back))
            let hold = roll(Self.contactHold) * slow
            // Settled in and looking at the user: now and then, a content squint.
            if Self.settle(at: t) > 0.5, (smiles.last.map { t - $0 > 7 } ?? true), Bool.random(using: &random) {
                smiles.append(t + back + 0.3)
            }
            t += back + hold
        }

        var blinks: [Blink] = []
        var lastDouble = -Double.infinity
        var b = roll(1.2...2.5)
        while b < span {
            let settle = Self.settle(at: b)
            let double = b - lastDouble >= Self.doubleGap && roll(0...1) < 0.15
            if double { lastDouble = b }
            blinks.append(Blink(at: b, double: double, pace: 1 + 0.6 * settle))
            b += roll(Self.blinkGap) * (1 + 0.25 * settle)
        }
        var sweeps: [Sweep] = []
        var s = roll(2.5...5.5)
        while s < span {
            if roll(0...1) >= 0.3 { sweeps.append(Sweep(at: s, duration: roll(0.7...1.4), gain: roll(0.3...1.0))) }
            s += roll(4.0...11.0)
        }
        self.looks = looks
        self.blinks = blinks
        self.smiles = smiles
        self.sweeps = sweeps
    }

    /// How settled in the eyes are `t` seconds into the wait: 0 until about 6.5 s, 1 by 9 s.
    static func settle(at t: Double) -> Double { VisorSpring.smooth((t - 6.5) / 2.5) }

    /// Where the eyes look `t` seconds into the loop: eased from one target to the next, so never a jump. With a
    /// `task`, each look around the room goes to the task instead, and the looks back keep checking in on the user.
    func gaze(at t: Double, task: Task? = nil) -> SIMD2<Double> {
        guard let index = looks.lastIndex(where: { $0.at <= t }) else { return Self.contact }
        func away(_ i: Int) -> Bool { (looks[i].gaze * looks[i].gaze).sum() > 0.04 }
        func target(_ i: Int) -> SIMD2<Double> {
            guard let task, away(i) else { return looks[i].gaze }
            return task.target(i)
        }
        let look = looks[index]
        let from = index > 0 ? target(index - 1) : target(index)
        let x = min(max((t - look.at) / look.travel, 0), 1)
        let eased = x * x * x * (x * (6 * x - 15) + 10)
        var gaze = from + (target(index) - from) * eased
        if let task {
            let onTask = (away(index) ? eased : 0) + (index > 0 && away(index - 1) ? 1 - eased : 0)
            gaze += task.drift(at: t) * onTask
        }
        return gaze
    }

    /// The scan bar `t` seconds into the loop: how far across, and how bright, or nil between passes.
    func sweep(at t: Double) -> (progress: Double, gain: Double)? {
        guard let pass = sweeps.last(where: { $0.at <= t }), t < pass.at + pass.duration else { return nil }
        let progress = (t - pass.at) / pass.duration
        return (progress, pass.gain * sin(.pi * progress))
    }

    /// The face `t` seconds into the loop.
    func face(at t: Double, task: Task? = nil) -> VisorFace {
        typealias S = VisorSpring
        var face = VisorFace()
        let settle = Self.settle(at: t)
        let phase = 2 * .pi * t / (2.6 + 1.2 * settle)
        face.breath = 1 - 0.05 * (1 - cos(phase)) / 2
        face.hop = 0.006 * sin(phase)
        face.scale = SIMD2(1, 1) * (1 + 0.015 * settle * sin(phase))
        face.settle = settle
        face.gaze = gaze(at: t, task: task)
        if let pass = sweep(at: t) {
            face.sweep = pass.progress
            face.sweepGain = pass.gain
        }
        var lid = 0.0
        for blink in blinks {
            let since = t - blink.at
            if since < 0 { break }
            guard since < 1 else { continue }
            lid = max(lid, S.blink(since / blink.pace))
            if blink.double { lid = max(lid, S.blink((since - 0.24 * blink.pace) / blink.pace)) }
        }
        face.blink = lid
        for start in smiles {
            let since = t - start
            if since < 0 { break }
            face.happy = max(face.happy, 0.75 * S.pulse(since, rise: 0.3, hold: 0.9, fall: 0.45))
        }
        return face
    }
}

/// Eye direction that springs toward the latest touch without a per-frame state write.
nonisolated struct VisorGaze {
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

/// The living face: the director's beats plus a finger on the visor.
nonisolated struct VisorCharacterRig {
    let director: VisorDirector
    private var touch: Touch?

    private struct Touch {
        var gaze: VisorGaze
        var began: Double
        var ended: Double?
    }

    init(seed: UInt64 = 0) {
        director = VisorDirector(seed: seed)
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

    /// The face `t` seconds into the loop, busy with `task` when there is one.
    func face(at t: Double, task: VisorDirector.Task? = nil) -> VisorFace {
        var face = director.face(at: t, task: task)
        guard let touch else { return face }
        let hold = touch.ended.map { 1 - VisorSpring.smooth((t - $0) / 0.35) } ?? 1
        guard hold > 0 else { return face }
        face.gaze += (touch.gaze.value(at: t) - face.gaze) * hold
        let since = t - touch.began
        face.blink = max(face.blink, VisorSpring.blink(since))
        let pulse = since > 0 ? exp(-since / 0.28) * VisorSpring.smooth(since / 0.08) : 0
        face.happy = max(face.happy, 0.45 * pulse)
        face.hop -= 0.03 * pulse
        // The eyes pop at the finger on the app's medal spring, landing as the blink opens.
        face.scale *= 1 + VisorImpulse.medalPop(since - 0.08)
        return face
    }
}

/// The boot: a wake, the living loop while the app gets ready, then the unlock steering out of whatever the eyes are
/// doing. A pure function of time and the ready signal, so the renderer evaluates it per frame and tests can scrub it.
nonisolated struct VisorBootChoreography {
    /// The safety cap: the hatch waits for Today's first screen to settle, but never longer than this.
    static let ceiling = 8.0
    /// The wake crossfades into the living loop over this long.
    static let handoff = 0.15
    /// The live face fades out across the latch glance as the unlock takes the eyes.
    static let steer = 0.24
    /// Option A: data this quick after the first frame is a cached open, and gets the pop instead of the ceremony.
    static let fastWindow = 0.30
    /// Metal took longer than this to build the hatch: a cold shader cache, the first open after an install. The app may
    /// already be ready, but the user has only seen the launch ground, so the hatch wakes before it opens.
    static let coldCompile = 0.30
    /// A cached open still holds the dark visor this long, so the pop reads as a beat and not a flash.
    static let fastHold = 0.12
    /// On the slow path, once everything is in, the eyes look up at the user this long before the clip lets go.
    static let readyLook = 0.22
    /// A readout already showing when a cached open pops fades over this long.
    static let readoutFade = 0.12

    enum Opening: Equatable {
        /// The full living ceremony into the weighted unlock.
        case unlock
        /// Option A: the 0.25 s crisp pop of a cached daily open.
        case snap
        case crossfade

        var script: VisorScript {
            switch self {
            case .unlock: .unlock
            case .snap: .snap
            case .crossfade: .crossfade
            }
        }

        /// How long the live face takes to hand the eyes to the script.
        var steer: Double { self == .snap ? 0.06 : VisorBootChoreography.steer }
    }

    /// Dark glass with the lids down: a cached open holds this until the pop's wake pulse.
    static let dark: VisorFace = {
        var face = VisorFace()
        face.blink = 1
        face.breath = 0
        return face
    }()

    enum Phase: Equatable {
        case waking, waiting, opening, done
    }

    let start: Double
    let wake: VisorWake
    let reduceMotion: Bool
    let hasCeiling: Bool
    /// The hatch took over `coldCompile` to build, so when the data landed against its first frame says nothing about
    /// how fast the launch was.
    let isCold: Bool
    /// The app's data arrived (cached, live or offline).
    private(set) var dataAt: Double?
    /// The data came from the launch cache: a daily open, which pops however long the archive took.
    private(set) var cached = false
    /// The data is in and the app behind the hatch is calm: the door may open.
    private(set) var readyAt: Double?
    /// The launch's real stages, as they came in.
    private(set) var progress = VisorProgress()
    var waitStyle = VisorWaitStyle.standard
    var readoutStyle = VisorReadoutStyle.standard

    init(start: Double, wake: VisorWake = .scan, reduceMotion: Bool = false, dataAt: Double? = nil,
         readyAt: Double? = nil, hasCeiling: Bool = true, isCold: Bool = false) {
        self.start = start
        self.wake = wake
        self.reduceMotion = reduceMotion
        self.hasCeiling = hasCeiling
        self.isCold = isCold
        self.dataAt = dataAt.map { max($0, start) }
        self.readyAt = readyAt.map { max($0, start) }
    }

    /// The app's data arrived, `cached` when from the launch cache. The first signal wins.
    mutating func dataReady(at time: Double, cached: Bool = false) {
        guard dataAt == nil else { return }
        dataAt = max(time, start)
        self.cached = cached
    }

    /// `done` of the launch's `steps` real stages are in, at `time`.
    mutating func progressed(done: Int, steps: Int, at time: Double) {
        progress.update(done: done, steps: steps, at: max(time, start))
    }

    /// The app is ready and calm. The first signal wins.
    mutating func ready(at time: Double) {
        dataReady(at: time)
        if readyAt == nil { readyAt = max(time, start) }
    }

    /// Option A: a cached open, or data in within `fastWindow` of the first frame.
    var isFast: Bool { cached || !isCold && dataAt.map { $0 - start <= Self.fastWindow } ?? false }

    /// The data was in before the first frame: the visor stays dark until the pop wakes it.
    var holdsDark: Bool { !reduceMotion && !isCold && dataAt.map { $0 <= start } ?? false }

    /// When the opening starts, and which one, once it is known. The unlock waits for the wake's eyes to be open.
    var opening: (kind: Opening, at: Double)? {
        let ceiling = hasCeiling ? start + Self.ceiling : nil
        guard let ready = [readyAt, ceiling].compactMap(\.self).min() else { return nil }
        if reduceMotion { return (.crossfade, ready) }
        if isFast { return (.snap, max(ready, start + (isCold ? wake.awake : Self.fastHold))) }
        // Ready, the eyes take the ready look first; the safety cap opens straight away.
        let looked = ready == readyAt ? ready + Self.readyLook : ready
        return (.unlock, max(looked, start + wake.awake))
    }

    /// What the eyes busy themselves with at boot time `t`, by the wait style.
    func task(at t: Double) -> VisorDirector.Task? {
        switch waitStyle {
        case .reading where progress.steps > 0:
            .reading(pip: progress.current(at: t), of: progress.steps)
        case .reading, .stare: nil
        case .thinking: .thinking
        }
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
        if let opening, t >= opening.at { return .opening }
        if holdsDark { return .waiting }
        if !reduceMotion, t - start < wake.duration { return .waking }
        return .waiting
    }

    /// The living loop's own clock at boot time `t`: the rig's face and its touches both run on it.
    func loopTime(at t: Double) -> Double { t - start - wake.duration + Self.handoff }

    /// The wake, crossfading into the living loop.
    func living(at t: Double, rig: VisorCharacterRig) -> VisorFace {
        let local = t - start
        let blend = VisorSpring.smooth((local - wake.duration + Self.handoff) / Self.handoff)
        if blend <= 0 { return wake.face(at: max(local, 0)) }
        var loop = rig.face(at: loopTime(at: t), task: task(at: t))
        // Each stage that lands gets a small eager widen, once the eyes are up.
        for stamp in progress.stamps where stamp > start + wake.awake {
            loop.scale *= 1 + 0.6 * VisorImpulse.chipPop(t - stamp)
        }
        // Everything is in: the eyes come off the task and look up at the user, with a pop, before the clip goes.
        if let readyAt, !isFast {
            let look = VisorSpring.smooth((t - readyAt) / 0.16)
            loop.gaze += (VisorDirector.contact - loop.gaze) * look
            loop.blink *= 1 - look
            loop.settle *= 1 - look
            loop.scale *= 1 + VisorImpulse.chipPop(t - readyAt)
        }
        if blend >= 1 { return loop }
        return VisorFace.mix(wake.face(at: local), loop, blend)
    }

    /// The progress readout at boot time `t`: in once the eyes are up, out as the opening takes the face.
    func readout(at t: Double) -> VisorReadout {
        guard !holdsDark, readoutStyle != .off, progress.steps > 0 else { return VisorReadout() }
        var alpha = VisorSpring.smooth((t - start - wake.awake) / 0.3)
        if isFast, let dataAt {
            // A pop: a readout already up when Today proved its cached screen fades as the pop begins, never cut.
            alpha = VisorSpring.smooth((min(t, dataAt) - start - wake.awake) / 0.3)
                * (1 - VisorSpring.smooth((t - dataAt) / Self.readoutFade))
        } else if let opening {
            alpha *= 1 - VisorSpring.smooth((t - opening.at) / opening.kind.steer)
        }
        guard alpha > 0 else { return VisorReadout() }
        return VisorReadout(style: readoutStyle, steps: progress.steps, lit: progress.lit(at: t), alpha: alpha)
    }

    func frame(at t: Double, rig: VisorCharacterRig) -> VisorFrame {
        if reduceMotion {
            guard let opening, t >= opening.at else { return VisorFrame() }
            return VisorFrame(pose: VisorScript.crossfade.pose(at: t - opening.at))
        }
        let face = holdsDark ? Self.dark : living(at: t, rig: rig)
        let readout = readout(at: t)
        guard let opening, t >= opening.at else { return VisorFrame(face: face, readout: readout) }
        let local = t - opening.at
        return VisorFrame(pose: opening.kind.script.pose(at: local),
                          face: face.scaled(by: 1 - VisorSpring.smooth(local / opening.kind.steer)), readout: readout)
    }
}

/// Animation time. It follows the display, but each drawn frame advances it by at most a thirtieth of a second,
/// so a main-thread stall during launch slows the hatch for a beat instead of skipping the clip, door and zoom.
nonisolated struct VisorClock {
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
///
/// A cached open signals only once Today has laid out its first screen from the launch cache (`PublicLaunchProgress
/// .drawn`). One main-thread beat after that signal proves the pass was committed, so it opens on that beat however
/// long the beat took: the live reads landing later only update cards in place, and must not hold the pop.
nonisolated struct VisorCalmGate {
    static let settle = 0.08
    static let calmFrames = 4
    private(set) var readySince: Double?
    private var calm = 0
    private var cached = false

    /// The data is in, at animation time `time`. The first signal wins; the calm count starts over from here.
    mutating func ready(at time: Double, cached: Bool = false) {
        guard readySince == nil else { return }
        readySince = time
        calm = 0
        self.cached = cached
    }

    /// Records a drawn frame and its real gap on a display refreshing every `interval` seconds. True once the app
    /// is ready and calm. A calm frame lands within half a refresh of its slot, so one dropped frame starts over.
    mutating func frame(gap: Double?, at time: Double, interval: Double) -> Bool {
        if let gap { calm = gap <= interval * 1.5 ? calm + 1 : 0 }
        guard let readySince else { return false }
        if cached { return time > readySince }
        return time - readySince >= Self.settle && calm >= Self.calmFrames
    }
}

/// Whether the Visor Hatch plays over the app's real cold launch.
enum VisorColdLaunch {
    static let enabledKey = "visorColdLaunchEnabled"
    static let finishKey = "visorFinish"
    static let textureKey = "visorTexture"
    static let glareKey = "visorGlare"
    static let hardwareKey = "visorHardware"
    static let waitKey = "visorWait"
    static let readoutKey = "visorReadout"
    /// Labs, fixtures and tests own the screen at launch: the hatch stays out of their way.
    static let bypassArguments: Set<String> = ["-artLab", "-visorHatchLab", "-PublicFixture", "-stationState"]
    /// Plays the hatch anyway, over a fixture: the UI tests that drive the real cold launch.
    static let forceArgument = "-visorColdLaunch"

    static func runs(arguments: [String], environment: [String: String], enabled: Bool) -> Bool {
        if arguments.contains(forceArgument) { return true }
        return enabled
            && !arguments.contains(where: bypassArguments.contains)
            && environment["XCTestConfigurationFilePath"] == nil
    }
}
#endif
