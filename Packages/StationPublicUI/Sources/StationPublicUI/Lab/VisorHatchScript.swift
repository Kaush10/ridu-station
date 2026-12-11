#if DEBUG || TESTFLIGHT
import Foundation
import StationDesignKit
import SwiftUI

nonisolated enum VisorFinish: String, CaseIterable {
    case dark, light

    var title: String { self == .dark ? "Dark Anodized" : "Light Anodized" }

    /// How much studio the dark glass reflects by default, on the lab's 0...1 Glare slider: about 14× the chassis
    /// around it, the contrast Kaush picked, over the lighter sidebar-ground plate.
    static let defaultGlare = 0.28
}

/// The machined hardware holding the faceplate on: a part of the plate, drawn in the hatch's own pass, so it lights
/// with the tilt and scales and blurs with the door through the focus pull with no seam.
nonisolated enum VisorHardware: String, CaseIterable {
    /// Two short bolted plates above and below the aperture, each held by a pair of hex nuts. The default: they frame
    /// the visor like a badge and stay inside the screen.
    case plates
    /// Two machined straps across the top and bottom, ending in rounded tips inside the screen, fixed by Torx screws.
    case straps
    /// The bare plate of 1af46c5, kept in the lab to compare against.
    case none

    static let standard = VisorHardware.plates

    var title: String {
        switch self {
        case .plates: "Plates + Hex"
        case .straps: "Straps + Torx"
        case .none: "None"
        }
    }

    /// The shader's switch: matches `hardware` in VisorHatch.metal.
    var index: Float {
        switch self {
        case .none: 0
        case .straps: 1
        case .plates: 2
        }
    }
}

/// The faceplate's machining, baked into the plate texture.
nonisolated enum VisorTexture: String, CaseIterable {
    /// Pixel-fine micro-grain with a whisper of satin: the richer default.
    case beadBlasted
    /// Ultra-fine, low-contrast linear hairlines.
    case fineBrushed

    var title: String { self == .beadBlasted ? "Bead-Blasted" : "Fine Brushed" }
}

nonisolated enum VisorExpression: Int, CaseIterable {
    case idle, happy, curious, loading, sleep, settled

    var title: String {
        switch self {
        case .idle: "Idle"
        case .happy: "Happy"
        case .curious: "Curious"
        case .loading: "Loading"
        case .sleep: "Sleep"
        case .settled: "Settled"
        }
    }
}

/// One frame of the hatch hardware: every keyframed part the shader reads.
nonisolated struct VisorPose: Equatable {
    /// Phosphor brightness.
    var level = 1.0
    /// 0 eyes open, 1 shut (full-weight lids, never a sliver).
    var blink = 0.0
    /// 0 free gaze, 1 looking up-right at the clip.
    var glance = 0.0
    /// Extra eye size, as a fraction: the eager widen and the impulse pops.
    var widen = 0.0
    /// Clip unbuckle: a small negative dip presses it in, 1 is popped (overshoots on the spring).
    var pop = 0.0
    /// Door angle in degrees on its left hinge.
    var swing = 0.0
    /// Camera scale through the aperture.
    var zoom = 1.0
    /// Hatch opacity. Only the reduce-motion crossfade moves it.
    var fade = 1.0
    /// The lens: 0 focused on the hardware with the app soft behind it, 1 racked onto the app with the hardware soft
    /// and gone. One value drives both sides of the crossing focus pull.
    var focus = 0.0
    /// The whole hatch's size: it squashes under the clip's press and springs back past full as the door lets go.
    var scale = 1.0

    static let awake = VisorPose()
    /// How soft the hardware goes at the end of the focus pull, as a blur radius in points.
    static let hatchBlurRadius = 14.0

    /// How far the camera has pushed through, 0 at rest and 1 fully inside the app.
    var arrival: Double { max(min(max((zoom - 1) / (VisorScript.fullZoom - 1), 0), 1), 1 - fade) }

    /// The hardware's own blur as the lens racks off it, 0 sharp to 1 at `hatchBlurRadius`. It leads the fade, so the
    /// hatch visibly goes soft before it goes.
    var hatchBlur: Double { VisorSpring.smooth(focus / 0.75) }

    /// The hardware's opacity: the reduce-motion fade, the focus pull, and a last guard as the camera arrives.
    var hatchOpacity: Double {
        fade * (1 - VisorSpring.smooth((focus - 0.15) / 0.85)) * (1 - VisorSpring.smooth((arrival - 0.86) / 0.14))
    }
}

/// The app's own springs (StationDesignKit `PublicMotion`), as analytic damped harmonic oscillators.
nonisolated struct VisorSpringSpec: Equatable {
    let response: Double
    let damping: Double

    /// The clip unbuckling: `PublicMotion.chromeRelease`, the chrome keys' release.
    static let chromeRelease = VisorSpringSpec(PublicMotion.chromeReleaseSpring)
    /// `PublicMotion.passLatchSpring`, the Today pass latching.
    static let passLatch = VisorSpringSpec(PublicMotion.passLatchSpring)
    /// The door: `PublicMotion.hatchSwingSpring`, about 13% past open and back.
    static let hatchSwing = VisorSpringSpec(PublicMotion.hatchSwingSpring)
    /// The camera push: `PublicMotion.hatchPushSpring`, launching from rest and arriving at speed in about 0.4 s.
    static let hatchPush = VisorSpringSpec(PublicMotion.hatchPushSpring)

    init(response: Double, damping: Double) {
        self.response = response
        self.damping = damping
    }

    init(_ spring: Spring) {
        self.init(response: spring.response, damping: spring.dampingRatio)
    }

    /// Step response from 0 toward 1, `t` seconds after release.
    func step(_ t: Double) -> Double { VisorSpring.step(t, response: response, damping: damping) }

    private var damped: Double { 2 * .pi / response * (1 - damping * damping).squareRoot() }

    /// Seconds from release until the spring first reaches its target.
    var arrives: Double { (.pi - atan((1 - damping * damping).squareRoot() / damping)) / damped }

    /// Seconds from release until its overshoot peaks.
    var peaks: Double { .pi / damped }

    /// Seconds from release until the spring first covers `fraction` of its travel, at 1 ms steps.
    func reaches(_ fraction: Double) -> Double {
        stride(from: 0, through: arrives, by: 0.001).first { step($0) >= fraction } ?? arrives
    }
}

/// A one-shot kick that springs back to rest, peaking at exactly `peak`: `PublicImpulse` evaluated per frame.
nonisolated struct VisorImpulse: Equatable {
    let response: Double
    let damping: Double
    let peak: Double

    /// The wake and the touch: `PublicImpulse.medalPop`.
    static let medalPop = VisorImpulse(.medalPop)
    /// The glance at the clip: `PublicImpulse.chipPop`.
    static let chipPop = VisorImpulse(.chipPop)

    init(_ impulse: PublicImpulse) {
        response = impulse.spring.response
        damping = impulse.spring.dampingRatio
        peak = impulse.peak
    }

    func callAsFunction(_ t: Double) -> Double {
        guard t > 0 else { return 0 }
        let natural = 2 * .pi / response
        let decay = damping * natural
        let damped = natural * (1 - damping * damping).squareRoot()
        let crest = atan(damped / decay) / damped
        let velocity = peak * damped / (exp(-decay * crest) * sin(damped * crest))
        return velocity / damped * exp(-decay * t) * sin(damped * t)
    }
}

nonisolated enum VisorCurve: Equatable {
    case linear, glide, launch, settle
    /// `PublicMotion.chromePress`: a quick ease into the press.
    case press
    /// The camera: snappy in, a long smooth glide out.
    case push
    /// A spring released from the previous key. As the last key of a track it rings past its time until it settles.
    case sprung(VisorSpringSpec)

    /// Progress `t` seconds into a segment `span` seconds long.
    func value(_ t: Double, span: Double) -> Double {
        let x = min(max(t / span, 0), 1)
        switch self {
        case .linear: return x
        case .glide: return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
        case .launch: return 1 - pow(1 - x, 3)
        case .settle: return x * x * x
        case .press: return 1 - pow(1 - x, 4)
        case .push: return 1 - pow(1 - x, 3.2)
        case .sprung(let spring): return spring.step(t)
        }
    }
}

nonisolated struct VisorKey: Equatable {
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

nonisolated struct VisorTrack {
    let part: WritableKeyPath<VisorPose, Double> & Sendable
    let keys: [VisorKey]
    /// An impulse added on top of the part instead of keys.
    let kick: (at: Double, impulse: VisorImpulse)?

    init(_ part: WritableKeyPath<VisorPose, Double> & Sendable, _ keys: VisorKey...) {
        self.init(part, keys: keys)
    }

    init(_ part: WritableKeyPath<VisorPose, Double> & Sendable, keys: [VisorKey]) {
        self.part = part
        self.keys = keys
        kick = nil
    }

    init(_ part: WritableKeyPath<VisorPose, Double> & Sendable, kick impulse: VisorImpulse, at time: Double) {
        self.part = part
        keys = []
        kick = (time, impulse)
    }

    func value(at time: Double) -> Double {
        if let kick { return kick.impulse(time - kick.at) }
        guard let first = keys.first, time > first.at else { return keys.first?.value ?? 0 }
        for (from, to) in zip(keys, keys.dropFirst()) where time < to.at {
            return from.value + (to.value - from.value) * to.curve.value(time - from.at, span: to.at - from.at)
        }
        let last = keys[keys.count - 1]
        if keys.count > 1, case .sprung = last.curve {
            let from = keys[keys.count - 2]
            return from.value + (last.value - from.value) * last.curve.value(time - from.at, span: last.at - from.at)
        }
        return last.value
    }
}

/// A choreography: tracks over a base pose, plus the moment the clip lets go.
nonisolated struct VisorScript {
    static let fullZoom = 4.2

    let base: VisorPose
    let duration: Double
    let click: Double?
    let tracks: [VisorTrack]

    func pose(at time: Double) -> VisorPose {
        var pose = base
        for track in tracks {
            let value = track.value(at: time)
            if track.kick != nil { pose[keyPath: track.part] += value } else { pose[keyPath: track.part] = value }
        }
        return pose
    }

    /// The first time a part reaches a value, scanning at 1 ms steps.
    func time(where part: KeyPath<VisorPose, Double>, reaches value: Double) -> Double {
        stride(from: 0, through: duration, by: 0.001).first { pose(at: $0)[keyPath: part] >= value } ?? duration
    }

    /// The camera starts pushing once the door has swung this share of the way, so the push overlaps the door's
    /// settle and no frame holds still between them.
    static let pushAtDoorTravel = 0.7
    /// The squash under the clip's press.
    static let squash = 0.94

    /// The full ceremony, about 0.8 s. The eyes notice the clip with a little pop, the hatch squashes as the clip
    /// presses in and snicks, then springs back past full as the door swings. At 70% of the door's travel the camera
    /// pushes through on a soft spring while the lens racks: the hardware blurs and fades as the app comes sharp.
    static let unlock = opening(click: 0.265, doorAt: 0.33, lead: [
        VisorTrack(\.glance, VisorKey(0.0, 0), VisorKey(0.24, 1, .launch), VisorKey(0.5, 1), VisorKey(0.64, 0)),
        VisorTrack(\.widen, kick: .chipPop, at: 0.04),
        VisorTrack(\.pop, VisorKey(0.22, 0), VisorKey(0.265, -0.16, .press), VisorKey(0.5, 1, .sprung(.chromeRelease))),
        VisorTrack(\.scale, VisorKey(0.16, 1), VisorKey(0.265, squash, .press), VisorKey(0.6, 1, .sprung(.hatchSwing))),
    ])

    /// Option A, a cached daily open: a crisp 0.25 s pop and no ceremony. The eyes blink on bright, the hatch dips
    /// under a tap, then lifts toward the camera as the lens racks onto the app: the hardware blurs and fades as
    /// Today comes sharp. No clip, no door.
    static let snap = VisorScript(base: .awake, duration: 0.245, click: 0.05, tracks: [
        VisorTrack(\.level, VisorKey(0.0, 1), VisorKey(0.04, 1.3, .launch), VisorKey(0.12, 1)),
        VisorTrack(\.widen, kick: .medalPop, at: 0.0),
        VisorTrack(\.scale, VisorKey(0.0, 1), VisorKey(0.05, 0.96, .press), VisorKey(0.24, 1, .launch)),
        VisorTrack(\.zoom, VisorKey(0.05, 1), VisorKey(0.24, 1.55, .push)),
        VisorTrack(\.focus, VisorKey(0.04, 0), VisorKey(0.23, 1, .linear)),
    ])

    /// The beats every opening shares after its lead: the grow past full as the clip lets go, the door, the push and
    /// the focus pull, all timed off the snick and the door.
    private static func opening(click: Double, doorAt: Double, lead: [VisorTrack]) -> VisorScript {
        let pushAt = doorAt + VisorSpringSpec.hatchSwing.reaches(pushAtDoorTravel)
        let lands = pushAt + VisorSpringSpec.hatchPush.arrives
        let shared = [
            VisorTrack(\.scale, kick: .chipPop, at: click + 0.015),
            VisorTrack(\.swing, VisorKey(doorAt, 0), VisorKey(pushAt, 105, .sprung(.hatchSwing))),
            VisorTrack(\.zoom, VisorKey(pushAt, 1), VisorKey(lands, fullZoom, .sprung(.hatchPush))),
            VisorTrack(\.focus, VisorKey(pushAt, 0), VisorKey(lands, 1, .linear)),
        ]
        let dim = VisorTrack(\.level, VisorKey(pushAt, 1), VisorKey(lands, 0.35))
        // A lead that keys the level (the snap's wake pulse) hands it to the dim; otherwise the dim alone sets it.
        let tracks = lead.map { track in
            guard track.part == \VisorPose.level else { return track }
            return VisorTrack(\.level, keys: track.keys + dim.keys)
        } + shared + (lead.contains { $0.part == \VisorPose.level } ? [] : [dim])
        return VisorScript(base: .awake, duration: lands + 0.005, click: click, tracks: tracks)
    }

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
nonisolated enum VisorPhase: String, CaseIterable {
    case idle, waking, blink, hydrating, living, crinkle, latch, midswing, zoom
    /// The door at its overshoot, the app fully out of focus behind it.
    case overshoot
    /// Halfway through the focus rack.
    case rack
    /// The camera has landed: the hatch is gone and the app is sharp.
    case arrived
    /// The cached-launch snap with the door half open: the frosted depth of field at its strongest.
    case snapswing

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
        case .overshoot:
            let swings = stride(from: 0.0, through: script.duration, by: 0.001).map { script.pose(at: $0).swing }
            let peak = swings.indices.max { swings[$0] < swings[$1] } ?? 0
            return VisorFrame(pose: script.pose(at: Double(peak) * 0.001))
        case .rack:
            return VisorFrame(pose: script.pose(at: script.time(where: \.focus, reaches: 0.5)))
        case .arrived:
            return VisorFrame(pose: script.pose(at: script.duration))
        case .snapswing:
            let snap = VisorScript.snap
            return VisorFrame(pose: snap.pose(at: snap.time(where: \.swing, reaches: 60)))
        }
        return VisorFrame(face: face)
    }
}

/// `-visorHatchLab [-visorMode dark|light] [-visorTexture beadBlasted|fineBrushed] [-visorPhase <VisorPhase>]
/// [-visorHideHUD] [-visorPerfLog]`
struct VisorHatchLaunch: Equatable {
    var finish: VisorFinish?
    var texture: VisorTexture?
    var phase: VisorPhase?
    var hidesHUD = false
    /// Appends the frame meter's samples to `Documents/visor-perf.csv`.
    var logsPerf = false
    /// Renders the live frame offscreen once and writes its pixels and uniforms to `Documents/visor-dump.*`.
    var dumps = false

    init(finish: VisorFinish? = nil, texture: VisorTexture? = nil, phase: VisorPhase? = nil, hidesHUD: Bool = false,
         logsPerf: Bool = false) {
        self.finish = finish
        self.texture = texture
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
        texture = value(after: "-visorTexture").flatMap(VisorTexture.init(rawValue:))
        phase = value(after: "-visorPhase").flatMap(VisorPhase.init(rawValue:))
        hidesHUD = arguments.contains("-visorHideHUD")
        logsPerf = arguments.contains("-visorPerfLog")
        dumps = arguments.contains("-visorDump")
    }
}
#endif
