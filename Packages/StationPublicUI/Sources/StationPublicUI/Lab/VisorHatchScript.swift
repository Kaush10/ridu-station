#if DEBUG || TESTFLIGHT
import Foundation

enum VisorFinish: String, CaseIterable {
    case dark, light

    var title: String { self == .dark ? "Dark Anodized" : "Light Anodized" }
}

enum VisorExpression: Int, CaseIterable {
    case idle, happy, curious, loading, sleep, stalled

    var title: String {
        switch self {
        case .idle: "Idle"
        case .happy: "Happy"
        case .curious: "Curious"
        case .loading: "Loading"
        case .sleep: "Sleep"
        case .stalled: "Stalled"
        }
    }
}

/// One frame of the hatch hardware: every keyframed part the shader reads.
struct VisorPose: Equatable {
    /// Phosphor brightness.
    var level = 1.0
    /// 0 eyes open, 1 shut (full-weight lids, never a sliver).
    var blink = 0.0
    /// 0 free gaze, 1 looking up-right at the clip.
    var glance = 0.0
    /// The eager widen as the eyes notice the clip, 0...1.
    var widen = 0.0
    /// Clip unbuckle: a small negative dip presses it in, 1 is popped (overshoots on the spring).
    var pop = 0.0
    /// Door angle in degrees on its left hinge.
    var swing = 0.0
    /// Camera scale through the aperture.
    var zoom = 1.0
    /// Hatch opacity. Only the reduce-motion crossfade moves it.
    var fade = 1.0

    static let awake = VisorPose()

    /// How far the camera has pushed through, 0 at rest and 1 fully inside the app.
    var arrival: Double { max(min(max((zoom - 1) / (VisorScript.fullZoom - 1), 0), 1), 1 - fade) }
}

enum VisorCurve {
    case linear, glide, launch, settle, recoil, overshoot, door

    func callAsFunction(_ x: Double) -> Double {
        switch self {
        case .linear: x
        case .glide: x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
        case .launch: 1 - pow(1 - x, 3)
        case .settle: x * x * x
        case .recoil: 1 - exp(-7 * x) * cos(11 * x)
        case .overshoot: 1 + 2.4 * pow(x - 1, 3) + 1.4 * pow(x - 1, 2)
        // A heavy door on a damped hinge: leaves from rest, carries about 3 % past, and settles by the key.
        case .door: VisorSpring.step(x, response: 0.55, damping: 0.75)
        }
    }
}

struct VisorKey {
    let at: Double
    let value: Double
    /// The curve into this key from the one before.
    let curve: VisorCurve

    init(_ at: Double, _ value: Double, _ curve: VisorCurve = .glide) {
        self.at = at
        self.value = value
        self.curve = curve
    }
}

struct VisorTrack {
    let part: WritableKeyPath<VisorPose, Double>
    let keys: [VisorKey]

    init(_ part: WritableKeyPath<VisorPose, Double>, _ keys: VisorKey...) {
        self.part = part
        self.keys = keys
    }

    func value(at time: Double) -> Double {
        guard let first = keys.first, time > first.at else { return keys.first?.value ?? 0 }
        for (from, to) in zip(keys, keys.dropFirst()) where time < to.at {
            let x = (time - from.at) / (to.at - from.at)
            return from.value + (to.value - from.value) * to.curve(x)
        }
        return keys.last!.value
    }
}

/// A choreography: tracks over a base pose, plus the moment the clip lets go.
struct VisorScript {
    static let fullZoom = 4.2

    let base: VisorPose
    let duration: Double
    let click: Double?
    let tracks: [VisorTrack]

    func pose(at time: Double) -> VisorPose {
        var pose = base
        for track in tracks { pose[keyPath: track.part] = track.value(at: time) }
        return pose
    }

    /// The first time a part reaches a value, scanning at 1 ms steps.
    func time(where part: KeyPath<VisorPose, Double>, reaches value: Double) -> Double {
        stride(from: 0, through: duration, by: 0.001).first { pose(at: $0)[keyPath: part] >= value } ?? duration
    }

    /// The unlock, about a second, steering out of whatever the live eyes are doing (the boot fades the face over
    /// the first beat): the eyes notice the clip and widen, it presses in and pops with the snick, the door swings
    /// on its hinge, and the camera pushes through over the second half of the swing.
    static let unlock = VisorScript(base: .awake, duration: 0.98, click: 0.26, tracks: [
        VisorTrack(\.glance, VisorKey(0.0, 0), VisorKey(0.24, 1, .launch), VisorKey(0.66, 1), VisorKey(0.8, 0)),
        VisorTrack(\.widen, VisorKey(0.0, 0), VisorKey(0.2, 1, .launch), VisorKey(0.5, 0)),
        VisorTrack(\.pop, VisorKey(0.22, 0), VisorKey(0.26, -0.16), VisorKey(0.44, 1, .recoil)),
        VisorTrack(\.swing, VisorKey(0.4, 0), VisorKey(0.8, 105, .door)),
        VisorTrack(\.zoom, VisorKey(0.6, 1), VisorKey(0.98, fullZoom)),
        VisorTrack(\.level, VisorKey(0.7, 1), VisorKey(0.98, 0.35)),
    ])

    /// Lab: a slow blink that holds shut, to inspect the closed lids.
    static let blinkCheck = VisorScript(base: .awake, duration: 1.6, click: nil, tracks: [
        VisorTrack(\.blink, VisorKey(0.0, 0), VisorKey(0.4, 1, .glide), VisorKey(1.2, 1), VisorKey(1.6, 0, .glide)),
    ])

    /// Reduce Motion: the hatch fades off the app.
    static let crossfade = VisorScript(base: .awake, duration: 0.35, click: nil, tracks: [
        VisorTrack(\.fade, VisorKey(0.0, 1), VisorKey(0.35, 0, .linear)),
    ])
}

/// Deterministic stills for screenshots, reachable from launch arguments.
enum VisorPhase: String, CaseIterable {
    case idle, waking, blink, hydrating, living, crinkle, latch, midswing, zoom

    var frame: VisorFrame {
        let script = VisorScript.unlock
        var face = VisorFace()
        switch self {
        case .idle:
            return VisorFrame()
        case .waking:
            return VisorFrame(face: VisorWake.cozy.face(at: 0.3))
        case .blink:
            return VisorFrame(pose: VisorPose(blink: 1))
        case .hydrating:
            face.gaze = SIMD2(-0.75, 0.35)
            face.curious = 0.55
            face.sweep = 0.42
        case .living:
            // The "huh?": one eye wider and higher, the other narrowed, glancing off to the side.
            face.gaze = SIMD2(0.55, -0.3)
            face.curious = 0.6
            face.scale = SIMD2(1.04, 0.97)
            face.hop = -0.01
        case .crinkle:
            // Halfway into `^ ^`: the ring trims cleanly from the bottom up.
            face.happy = 0.5
        case .latch:
            return VisorFrame(pose: script.pose(at: 0.24))
        case .midswing:
            return VisorFrame(pose: script.pose(at: script.time(where: \.swing, reaches: 55)))
        case .zoom:
            return VisorFrame(pose: script.pose(at: script.time(where: \.zoom, reaches: 1.9)))
        }
        return VisorFrame(face: face)
    }
}

/// `-visorHatchLab [-visorMode dark|light] [-visorPhase <VisorPhase>] [-visorHideHUD]
/// [-visorPerfLog]`
struct VisorHatchLaunch: Equatable {
    var finish: VisorFinish?
    var phase: VisorPhase?
    var hidesHUD = false
    /// Appends the frame meter's samples to `Documents/visor-perf.csv`.
    var logsPerf = false
    /// Renders the live frame offscreen once and writes its pixels and uniforms to `Documents/visor-dump.*`.
    var dumps = false

    init(finish: VisorFinish? = nil, phase: VisorPhase? = nil, hidesHUD: Bool = false, logsPerf: Bool = false) {
        self.finish = finish
        self.phase = phase
        self.hidesHUD = hidesHUD
        self.logsPerf = logsPerf
    }

    init?(arguments: [String]) {
        guard arguments.contains("-visorHatchLab") else { return nil }
        func value(after flag: String) -> String? {
            arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        finish = value(after: "-visorMode").flatMap(VisorFinish.init(rawValue:))
        phase = value(after: "-visorPhase").flatMap(VisorPhase.init(rawValue:))
        hidesHUD = arguments.contains("-visorHideHUD")
        logsPerf = arguments.contains("-visorPerfLog")
        dumps = arguments.contains("-visorDump")
    }
}
#endif
