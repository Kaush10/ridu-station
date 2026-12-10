#if DEBUG || TESTFLIGHT
import Foundation

/// The character on top of the hardware pose: where it looks, how it feels, and the signal sweep.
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
    /// Drowsy half lids, head tilt and a warm amber tint: the signal is still tuning.
    var stalled = 0.0
    /// Eye bob in glass units, negative is up.
    var hop = 0.0
    /// Phosphor glow, multiplies the pose level: breathing while awake, 0 to 1 as the tube wakes.
    var breath = 1.0
    /// The scanline sweep crossing the display, 0...1, or -1 when none is running.
    var sweep = -1.0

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
        face.lids = a.lids + (b.lids - a.lids) * k
        face.scale = a.scale + (b.scale - a.scale) * k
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
nonisolated struct VisorFrame: Equatable {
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
            let lid = unit(max(shut, 0.5 * face.stalled, squint))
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
            let tilt = side * 0.14 * face.stalled - (side > 0 ? 0.08 * face.curious : 0)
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

/// The living loop: a seeded director that queues an organic beat every 0.4–0.9 s and never the same one twice in a
/// row. Gaze is a sum of spring steps, one per look, so it is continuous by construction; the rest are pulses.
nonisolated struct VisorDirector {
    enum Beat: CaseIterable {
        case look, dart, latch, contact, blink, doubleBlink, huh, crinkle
    }

    struct Cue: Equatable {
        let at: Double
        let beat: Beat
        /// Where the eyes look from this cue on.
        let gaze: SIMD2<Double>
        /// Blink stagger in seconds: positive, the right lid lags; negative, the left.
        let stagger: Double
    }

    static let looks: [SIMD2<Double>] = [
        [-0.85, 0.1], [0.75, -0.15], [0.1, 0.65], [-0.55, -0.55], [0.45, 0.3], [-0.6, 0.5], [0.8, 0.45],
    ]
    /// The orange clip at 2 o'clock: the free-gaze twin of `VisorEyes.latch`.
    static let latchGaze = VisorEyes.latch / 0.13
    static let spacing = 0.4...0.9
    /// Never go longer than this without a blink.
    static let blinkGap = 3.2

    let cues: [Cue]

    init(seed: UInt64, span: Double = 120) {
        var random = VisorRandom(seed: seed)
        var cues: [Cue] = []
        var t = Double.random(in: 0.25...0.5, using: &random)
        var gaze = SIMD2<Double>.zero
        var last: Beat?
        var lastBlink = 0.0
        func jitter(_ amount: Double) -> SIMD2<Double> {
            SIMD2(Double.random(in: -amount...amount, using: &random), Double.random(in: -amount...amount, using: &random))
        }
        while t < span {
            let overdue = t - lastBlink > Self.blinkGap && last != .blink && last != .doubleBlink
            let beat = overdue ? .blink : Self.pick(after: last, at: t, using: &random)
            switch beat {
            case .look:
                let options = Self.looks.filter { (($0 - gaze) * ($0 - gaze)).sum() > 0.16 }
                gaze = (options.randomElement(using: &random) ?? .zero) + jitter(0.08)
            case .dart:
                gaze = pointwiseMin(pointwiseMax(gaze + jitter(0.2), SIMD2(-1, -1)), SIMD2(1, 1))
            case .latch:
                gaze = Self.latchGaze
            case .contact:
                gaze = jitter(0.05)
            case .blink, .doubleBlink:
                lastBlink = t
            case .huh, .crinkle:
                break
            }
            let stagger = Double.random(in: 0.02...0.03, using: &random) * (Bool.random(using: &random) ? 1 : -1)
            cues.append(Cue(at: t, beat: beat, gaze: gaze, stagger: stagger))
            last = beat
            t += Double.random(in: Self.spacing, using: &random)
        }
        self.cues = cues
    }

    private static func pick(after last: Beat?, at t: Double, using random: inout VisorRandom) -> Beat {
        let weights: [(Beat, Double)] = [
            (.look, 3), (.dart, 2), (.blink, 2.5), (.doubleBlink, 0.8), (.latch, 1.1), (.contact, 1.2),
            (.huh, 1.1), (.crinkle, t > 2.5 ? 0.7 : 0),
        ]
        let options = weights.filter { $0.0 != last && $0.1 > 0 }
        var roll = Double.random(in: 0..<options.reduce(0) { $0 + $1.1 }, using: &random)
        for (beat, weight) in options {
            if roll < weight { return beat }
            roll -= weight
        }
        return options[options.count - 1].0
    }

    /// The face `t` seconds into the loop. `stalled` 0...1 turns it drowsy and amber.
    func face(at t: Double, stalled: Double = 0) -> VisorFace {
        typealias S = VisorSpring
        var face = VisorFace()
        let breathPeriod = 2.6 * (1 + 0.5 * stalled)
        face.breath = 1 - 0.05 * (1 - cos(2 * .pi * t / breathPeriod)) / 2
        face.hop = 0.006 * sin(2 * .pi * t / 2.6)
        var gaze = SIMD2<Double>.zero, previous = SIMD2<Double>.zero
        var curious = 0.0, happy = 0.0, widen = 0.0, lids = SIMD2<Double>.zero
        for cue in cues {
            let since = t - cue.at
            if since < 0 { break }
            gaze += (cue.gaze - previous) * S.step(since, response: cue.beat == .dart ? 0.12 : 0.26)
            previous = cue.gaze
            guard since < 2 else { continue }
            switch cue.beat {
            case .blink, .doubleBlink:
                let lag = SIMD2(max(-cue.stagger, 0), max(cue.stagger, 0))
                var lid = SIMD2(S.blink(since - lag.x), S.blink(since - lag.y))
                if cue.beat == .doubleBlink {
                    lid = pointwiseMax(lid, SIMD2(S.blink(since - 0.24 - lag.x), S.blink(since - 0.24 - lag.y)))
                }
                lids = pointwiseMax(lids, lid)
            case .latch:
                curious += 0.45 * S.pulse(since, rise: 0.16, hold: 0.45, fall: 0.25)
            case .huh:
                curious += 0.65 * S.pulse(since, rise: 0.14, hold: 0.5, fall: 0.25)
            case .contact:
                widen += 0.05 * S.pulse(since, rise: 0.12, hold: 0.35, fall: 0.25)
            case .crinkle:
                happy += S.pulse(since, rise: 0.12, hold: 0.45, fall: 0.22)
            case .look, .dart:
                break
            }
        }
        let drowse = SIMD2(-0.25 + 0.15 * sin(t * 0.9), 0.4)
        face.gaze = gaze + (drowse - gaze) * (0.6 * stalled)
        face.lids = lids
        face.scale = SIMD2(1, 1) * (1 + widen)
        face.curious = min(curious, 1) * (1 - stalled)
        face.happy = min(happy, 1) * (1 - stalled)
        face.stalled = stalled
        let sweep = t.truncatingRemainder(dividingBy: 1.7) / 0.95
        face.sweep = t >= 0 && sweep < 1 ? sweep : -1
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

    /// The face `t` seconds into the loop. `stalled` 0...1 turns it drowsy and amber.
    func face(at t: Double, stalled: Double = 0) -> VisorFace {
        var face = director.face(at: t, stalled: stalled)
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
    /// Still waiting here: the face turns drowsy and amber.
    static let stallAfter = 1.5
    /// Never hold anyone longer than this: open onto cached or offline data.
    static let ceiling = 2.2
    /// The wake crossfades into the living loop over this long.
    static let handoff = 0.15
    /// The live face fades out across the latch glance as the unlock takes the eyes.
    static let steer = 0.24
    /// Option A: data this quick after the first frame is a cached open, and gets the snap instead of the ceremony.
    static let fastWindow = 0.30
    /// A cached open still holds the dark visor this long, so the snap reads as a beat and not a flash.
    static let fastHold = 0.12

    enum Opening: Equatable {
        /// The full living ceremony into the weighted unlock.
        case unlock
        /// Option A: the 0.42 s elastic fast-open of a cached launch.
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

    /// Dark glass with the lids down: a cached open holds this until the snap's wake pulse.
    static let dark: VisorFace = {
        var face = VisorFace()
        face.blink = 1
        face.breath = 0
        return face
    }()

    enum Phase: Equatable {
        case waking, waiting, stalled, opening, done
    }

    let start: Double
    let wake: VisorWake
    let reduceMotion: Bool
    let hasCeiling: Bool
    /// The app's data arrived (cached, live or offline).
    private(set) var dataAt: Double?
    /// The data is in and the app behind the hatch is calm: the door may open.
    private(set) var readyAt: Double?

    init(start: Double, wake: VisorWake = .scan, reduceMotion: Bool = false, dataAt: Double? = nil,
         readyAt: Double? = nil, hasCeiling: Bool = true) {
        self.start = start
        self.wake = wake
        self.reduceMotion = reduceMotion
        self.hasCeiling = hasCeiling
        self.dataAt = dataAt.map { max($0, start) }
        self.readyAt = readyAt.map { max($0, start) }
    }

    /// The app's data arrived. The first signal wins.
    mutating func dataReady(at time: Double) {
        if dataAt == nil { dataAt = max(time, start) }
    }

    /// The app is ready and calm. The first signal wins.
    mutating func ready(at time: Double) {
        dataReady(at: time)
        if readyAt == nil { readyAt = max(time, start) }
    }

    /// Option A: the data was in within `fastWindow` of the first frame.
    var isFast: Bool { dataAt.map { $0 - start <= Self.fastWindow } ?? false }

    /// The data was in before the first frame: the visor stays dark until the snap wakes it.
    var holdsDark: Bool { !reduceMotion && dataAt.map { $0 <= start } ?? false }

    /// When the opening starts, and which one, once it is known. The unlock waits for the wake's eyes to be open.
    var opening: (kind: Opening, at: Double)? {
        let ceiling = hasCeiling ? start + Self.ceiling : nil
        guard let ready = [readyAt, ceiling].compactMap(\.self).min() else { return nil }
        if reduceMotion { return (.crossfade, ready) }
        if isFast { return (.snap, max(ready, start + Self.fastHold)) }
        return (.unlock, max(ready, start + wake.awake))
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
        return stalled(at: t) > 0.5 ? .stalled : .waiting
    }

    func stalled(at t: Double) -> Double {
        VisorSpring.smooth((t - start - Self.stallAfter) / 0.35)
    }

    /// The living loop's own clock at boot time `t`: the rig's face and its touches both run on it.
    func loopTime(at t: Double) -> Double { t - start - wake.duration + Self.handoff }

    /// The wake, crossfading into the living loop.
    func living(at t: Double, rig: VisorCharacterRig) -> VisorFace {
        let local = t - start
        let blend = VisorSpring.smooth((local - wake.duration + Self.handoff) / Self.handoff)
        if blend <= 0 { return wake.face(at: max(local, 0)) }
        let loop = rig.face(at: loopTime(at: t), stalled: stalled(at: t))
        if blend >= 1 { return loop }
        return VisorFace.mix(wake.face(at: local), loop, blend)
    }

    func frame(at t: Double, rig: VisorCharacterRig) -> VisorFrame {
        if reduceMotion {
            guard let opening, t >= opening.at else { return VisorFrame() }
            return VisorFrame(pose: VisorScript.crossfade.pose(at: t - opening.at))
        }
        let face = holdsDark ? Self.dark : living(at: t, rig: rig)
        guard let opening, t >= opening.at else { return VisorFrame(face: face) }
        let local = t - opening.at
        return VisorFrame(pose: opening.kind.script.pose(at: local),
                          face: face.scaled(by: 1 - VisorSpring.smooth(local / opening.kind.steer)))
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
nonisolated struct VisorCalmGate {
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
    static let textureKey = "visorTexture"
    /// Labs, fixtures and tests own the screen at launch: the hatch stays out of their way.
    static let bypassArguments: Set<String> = ["-artLab", "-visorHatchLab", "-PublicFixture"]

    static func runs(arguments: [String], environment: [String: String], enabled: Bool) -> Bool {
        enabled
            && !arguments.contains(where: bypassArguments.contains)
            && environment["XCTestConfigurationFilePath"] == nil
    }
}
#endif
