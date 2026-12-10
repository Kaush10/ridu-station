#if DEBUG || TESTFLIGHT
import Foundation

enum VisorFinish: String, CaseIterable {
    case dark, light

    var title: String { self == .dark ? "Dark Titanium" : "Light Aluminum" }
}

enum VisorExpression: Int, CaseIterable {
    case idle, happy, curious, loading, sleep

    var title: String {
        switch self {
        case .idle: "Idle"
        case .happy: "Happy"
        case .curious: "Curious"
        case .loading: "Loading"
        case .sleep: "Sleep"
        }
    }
}

/// One frame of the hatch: every moving part the shader and the Today preview read.
struct VisorPose: Equatable {
    /// Horizontal reach of the ignition beam, 0...1.
    var ignite = 1.0
    /// Vertical bloom of the phosphor field, 0 is a line and 1 is the full face.
    var expand = 1.0
    /// Phosphor brightness. Overshoots past 1 while the tube warms.
    var level = 1.0
    /// 0 eyes open, 1 shut.
    var blink = 0.0
    /// 0 free gaze, 1 looking up-right at the clip.
    var glance = 0.0
    /// Clip unbuckle, 0 latched and 1 popped (overshoots on the spring).
    var pop = 0.0
    /// Door angle in degrees on its left hinge.
    var swing = 0.0
    /// Camera scale through the aperture.
    var zoom = 1.0
    /// Hatch opacity. Only the reduce-motion crossfade moves it.
    var fade = 1.0

    static let awake = VisorPose()
    static let asleep = VisorPose(ignite: 0, expand: 0, level: 0)

    /// How far the camera has pushed through, 0 at rest and 1 fully inside Today.
    var arrival: Double { max(min(max((zoom - 1) / (VisorScript.fullZoom - 1), 0), 1), 1 - fade) }
}

enum VisorCurve {
    case linear, glide, launch, settle, recoil

    func callAsFunction(_ x: Double) -> Double {
        switch self {
        case .linear: x
        case .glide: x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
        case .launch: 1 - pow(1 - x, 3)
        case .settle: x * x * x
        case .recoil: 1 - exp(-7 * x) * cos(11 * x)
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

    /// Sleeping glass to inside Today in about 1.2 s.
    static let coldBoot = VisorScript(base: .asleep, duration: 1.2, click: 0.6, tracks: [
        VisorTrack(\.ignite, VisorKey(0.0, 0), VisorKey(0.12, 1, .launch)),
        VisorTrack(\.expand, VisorKey(0.1, 0), VisorKey(0.16, 0.12, .linear), VisorKey(0.32, 1, .recoil)),
        VisorTrack(\.level, VisorKey(0.0, 0), VisorKey(0.06, 0.9, .launch), VisorKey(0.24, 1.45), VisorKey(0.4, 1),
                   VisorKey(0.8, 1), VisorKey(1.0, 0.3)),
        VisorTrack(\.blink, VisorKey(0.4, 0), VisorKey(0.455, 1, .settle), VisorKey(0.52, 0, .launch)),
        VisorTrack(\.glance, VisorKey(0.5, 0), VisorKey(0.58, 1, .launch), VisorKey(0.8, 1), VisorKey(0.92, 0)),
        VisorTrack(\.pop, VisorKey(0.6, 0), VisorKey(0.74, 1, .recoil)),
        VisorTrack(\.swing, VisorKey(0.76, 0), VisorKey(1.06, 105, .glide)),
        VisorTrack(\.zoom, VisorKey(0.84, 1), VisorKey(1.2, fullZoom, .settle)),
    ])

    /// The daily open: blink, pop, swing and zoom in 0.45 s.
    static let fastPop = VisorScript(base: .awake, duration: 0.45, click: 0.05, tracks: [
        VisorTrack(\.blink, VisorKey(0.0, 0), VisorKey(0.035, 1, .settle), VisorKey(0.08, 0, .launch)),
        VisorTrack(\.glance, VisorKey(0.0, 0), VisorKey(0.05, 1, .launch), VisorKey(0.2, 1), VisorKey(0.3, 0)),
        VisorTrack(\.pop, VisorKey(0.05, 0), VisorKey(0.14, 1, .recoil)),
        VisorTrack(\.swing, VisorKey(0.1, 0), VisorKey(0.34, 105, .glide)),
        VisorTrack(\.zoom, VisorKey(0.16, 1), VisorKey(0.45, fullZoom, .settle)),
        VisorTrack(\.level, VisorKey(0.12, 1), VisorKey(0.3, 0.3)),
    ])

    /// The tube warming up from sleep to a settled face, with its first blink.
    static let powerOn: VisorScript = {
        let parts: [WritableKeyPath<VisorPose, Double>] = [\.ignite, \.expand, \.level, \.blink]
        return VisorScript(base: .asleep, duration: 0.55, click: nil, tracks: coldBoot.tracks.filter { parts.contains($0.part) })
    }()

    /// Glance at the clip, then let it go. The door stays shut.
    static let unbuckle = VisorScript(base: .awake, duration: 0.6, click: 0.12, tracks: [
        VisorTrack(\.glance, VisorKey(0.0, 0), VisorKey(0.09, 1, .launch), VisorKey(0.45, 1), VisorKey(0.6, 0)),
        VisorTrack(\.pop, VisorKey(0.12, 0), VisorKey(0.26, 1, .recoil)),
    ])

    /// Reduce Motion: the hatch fades off Today.
    static let crossfade = VisorScript(base: .awake, duration: 0.35, click: nil, tracks: [
        VisorTrack(\.fade, VisorKey(0.0, 1), VisorKey(0.35, 0, .linear)),
    ])
}

/// Deterministic stills for screenshots, reachable from launch arguments.
enum VisorPhase: String, CaseIterable {
    case idle, poweron, unbuckle, midswing, zoom

    /// The cold-boot moment each phase freezes on.
    var time: Double {
        let script = VisorScript.coldBoot
        return switch self {
        case .idle: 0.56
        case .poweron: 0.135
        case .unbuckle: 0.75
        case .midswing: script.time(where: \.swing, reaches: 55)
        case .zoom: script.time(where: \.zoom, reaches: 1.9)
        }
    }
}

/// `-visorHatchLab [-visorMode dark|light] [-visorPhase idle|poweron|unbuckle|midswing|zoom] [-visorHideHUD]`
struct VisorHatchLaunch: Equatable {
    var finish = VisorFinish.dark
    var phase: VisorPhase?
    var hidesHUD = false

    init(finish: VisorFinish = .dark, phase: VisorPhase? = nil, hidesHUD: Bool = false) {
        self.finish = finish
        self.phase = phase
        self.hidesHUD = hidesHUD
    }

    init?(arguments: [String]) {
        guard arguments.contains("-visorHatchLab") else { return nil }
        func value(after flag: String) -> String? {
            arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        finish = value(after: "-visorMode").flatMap(VisorFinish.init(rawValue:)) ?? .dark
        phase = value(after: "-visorPhase").flatMap(VisorPhase.init(rawValue:))
        hidesHUD = arguments.contains("-visorHideHUD")
    }
}
#endif
