#if DEBUG || TESTFLIGHT
import StationDesignKit
import SwiftUI
#if os(iOS)
import CoreHaptics
import CoreMotion
#endif

/// The Visor Hatch prototype: a photographed-looking faceplate over a live Today, opened by a CRT face and a clip.
struct VisorHatchLab: View {
    var launch = VisorHatchLaunch()
    var onClose: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var stage = VisorHatchStage()
    @State private var navigation = PublicNavigation()
    @State private var tilt = VisorTilt()
    @State private var haptics = VisorHaptics()
    @State private var opened = Date()

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            TimelineView(.animation(paused: stage.isStill)) { context in
                let now = stage.isStill ? opened.addingTimeInterval(2) : context.date
                let pose = stage.pose(at: now)
                ZStack {
                    TodayScreen()
                        .environment(navigation)
                        .scaleEffect(0.9 + 0.1 * pose.arrival)
                        .allowsHitTesting(pose.arrival >= 1)
                    if pose.arrival < 1 {
                        Rectangle()
                            .colorEffect(shader(pose: pose, size: size, now: now))
                            .contentShape(Rectangle())
                            .gesture(gaze(in: size, now: now))
                    }
                }
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .bottom) {
            if !stage.hidesHUD { hud }
        }
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.8).onEnded { _ in stage.hidesHUD = false })
        .onAppear {
            opened = Date()
            stage.apply(launch)
            if launch.phase == nil { tilt.start() }
        }
        .onDisappear { tilt.stop() }
        #if os(iOS)
        .statusBarHidden()
        #endif
    }

    private func shader(pose: VisorPose, size: CGSize, now: Date) -> Shader {
        let center = CGPoint(x: size.width / 2, y: size.height * 0.47)
        let radius = size.width * 0.37
        let life = stage.life(of: pose, at: now)
        let mood = stage.mood(at: now)
        let gaze = stage.gaze.value(at: now)
        let light = stage.isStill ? .zero : tilt.light(at: now)
        return ShaderLibrary.bundle(.module).visorHatch(
            .float4(center.x, center.y, radius, displayScale),
            .float4(pose.zoom, pose.swing, pose.pop, stage.finish == .dark ? 0 : 1),
            .float4(pose.ignite, pose.expand, life.level, life.blink),
            .float4(mood.from, mood.to, mood.blend, mood.time),
            .float4(gaze.x, gaze.y, pose.glance, pose.fade),
            .float4(light.x, light.y, 0, 0)
        )
    }

    private func gaze(in size: CGSize, now: Date) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                let x = (drag.location.x / size.width - 0.5) * 2
                let y = (drag.location.y / size.height - 0.47) * 2.2
                stage.gaze.retarget(to: CGPoint(x: min(max(x, -1), 1), y: min(max(y, -1), 1)), at: Date())
            }
            .onEnded { _ in stage.gaze.retarget(to: .zero, at: Date()) }
    }

    private var hud: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Visor Hatch Lab").publicText(PublicType.sheetTitle)
                Spacer()
                Button(stage.collapsesHUD ? "Show" : "Collapse") { stage.collapsesHUD.toggle() }
                    .buttonStyle(.publicKey(.metal, compact: true))
                Button("Hide HUD") { stage.hidesHUD = true }
                    .buttonStyle(.publicKey(.metal, compact: true))
                if let onClose {
                    Button("Close", action: onClose)
                        .buttonStyle(.publicKey(.metal, compact: true))
                }
            }
            if !stage.collapsesHUD {
                Picker("Finish", selection: $stage.finish) {
                    ForEach(VisorFinish.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                keys([
                    ("Cold Boot", { play(reduceMotion ? .crossfade : .coldBoot) }),
                    ("Fast Pop", { play(reduceMotion ? .crossfade : .fastPop) }),
                    ("Power On", { play(.powerOn) }),
                    ("Unbuckle", { play(.unbuckle) }),
                    ("Reset", { stage.reset() }),
                ])
                Picker("Expression", selection: Binding(get: { stage.expression },
                                                        set: { stage.express($0, at: Date()) })) {
                    ForEach(VisorExpression.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Scrub cold boot \(Int((stage.scrub * 100).rounded()))% · \(Int(stage.scrub * VisorScript.coldBoot.duration * 1000)) ms")
                        .publicText(PublicType.detail)
                    Slider(value: Binding(get: { stage.scrub }, set: { value in
                        if stage.crossesClick(to: value) { haptics.click(after: 0) }
                        stage.scrub(to: value)
                    }), in: 0...1)
                    .tint(PublicColor.liveGreen)
                }
            }
        }
        .padding(16)
        .glassEffect(.regular.tint(PublicColor.ground.opacity(0.55)), in: .rect(cornerRadius: PublicRadius.slab))
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func keys(_ items: [(String, () -> Void)]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3),
                  spacing: 6) {
            ForEach(items.indices, id: \.self) { index in
                Button(items[index].0, action: items[index].1)
                    .buttonStyle(.publicKey(.metal, compact: true, fillsWidth: true))
            }
        }
    }

    private func play(_ script: VisorScript) {
        stage.play(script, at: Date())
        if let click = script.click { haptics.click(after: click) }
    }
}

/// Who owns what the hatch shows: one playback, one mood, one gaze.
@Observable final class VisorHatchStage {
    enum Playback {
        case resting(VisorPose)
        case playing(VisorScript, since: Date)
        case scrubbing(Double)
    }

    var finish = VisorFinish.dark
    var hidesHUD = false
    var collapsesHUD = false
    var gaze = VisorGaze()
    private(set) var playback = Playback.resting(.awake)
    private(set) var isStill = false
    private var mood = (from: VisorExpression.idle, to: VisorExpression.idle, since: Date.distantPast)
    private let born = Date()

    var expression: VisorExpression { mood.to }

    /// Where the scrub slider last sat on the cold boot, 0...1.
    private(set) var scrub = 0.0

    func apply(_ launch: VisorHatchLaunch) {
        finish = launch.finish
        hidesHUD = launch.hidesHUD
        guard let phase = launch.phase else { return }
        isStill = true
        scrub = phase.time / VisorScript.coldBoot.duration
        playback = phase == .idle ? .resting(.awake) : .scrubbing(scrub)
    }

    func play(_ script: VisorScript, at now: Date) {
        isStill = false
        playback = .playing(script, since: now)
    }

    func scrub(to progress: Double) {
        isStill = false
        scrub = progress
        playback = .scrubbing(progress)
    }

    func crossesClick(to progress: Double) -> Bool {
        guard let click = VisorScript.coldBoot.click else { return false }
        let mark = click / VisorScript.coldBoot.duration
        return scrub < mark && progress >= mark
    }

    func reset() {
        isStill = false
        playback = .resting(.asleep)
    }

    func express(_ expression: VisorExpression, at now: Date) {
        let current = mood(at: now)
        mood = (from: current.blend < 0.5 ? mood.from : mood.to, to: expression, since: now)
        if case .resting(let pose) = playback, pose.level == 0 { playback = .playing(.powerOn, since: now) }
    }

    func pose(at now: Date) -> VisorPose {
        switch playback {
        case .resting(let pose): pose
        case .playing(let script, let since): script.pose(at: now.timeIntervalSince(since))
        case .scrubbing(let progress): VisorScript.coldBoot.pose(at: progress * VisorScript.coldBoot.duration)
        }
    }

    func mood(at now: Date) -> (from: Float, to: Float, blend: Float, time: Float) {
        let blend = min(max(now.timeIntervalSince(mood.since) / 0.22, 0), 1)
        let eased = blend * blend * (3 - 2 * blend)
        let time = Float(now.timeIntervalSince(born).truncatingRemainder(dividingBy: 3600))
        return (Float(mood.from.rawValue), Float(mood.to.rawValue), Float(eased), time)
    }

    /// Breathing phosphor and organic micro-blinks while the face is awake and the door is shut.
    func life(of pose: VisorPose, at now: Date) -> (level: Double, blink: Double) {
        guard case .resting = playback, pose.level > 0, !isStill else { return (pose.level, pose.blink) }
        let t = now.timeIntervalSince(born)
        let breath = 0.95 + 0.05 * sin(t * 1.6)
        let cycle = floor(t / 4.1)
        let jitter = (sin(cycle * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1)
        let local = t - cycle * 4.1 - 2.6 - abs(jitter) * 1.2
        let twice = Int(cycle) % 3 == 2
        let blink = max(Self.blink(local), twice ? Self.blink(local - 0.22) : 0)
        return (pose.level * breath, max(pose.blink, blink))
    }

    private static func blink(_ t: Double) -> Double {
        guard t > 0, t < 0.15 else { return 0 }
        return t < 0.05 ? t / 0.05 : 1 - (t - 0.05) / 0.1
    }
}

/// Eye direction that eases toward the latest touch without a per-frame state write.
struct VisorGaze {
    private var from = CGPoint.zero
    private var to = CGPoint.zero
    private var since = Date.distantPast

    func value(at now: Date) -> CGPoint {
        let k = 1 - exp(-now.timeIntervalSince(since) * 9)
        return CGPoint(x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k)
    }

    mutating func retarget(to target: CGPoint, at now: Date) {
        from = value(at: now)
        to = target
        since = now
    }
}

/// The light sweep: device tilt on hardware, a slow studio drift on Simulator.
@Observable final class VisorTilt {
    private var tilt = OLEDChromaTilt.rest
    private var hasHardware = false
    #if os(iOS)
    @ObservationIgnored private let manager = CMMotionManager()
    #endif

    func start() {
        #if os(iOS)
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        hasHardware = true
        manager.deviceMotionUpdateInterval = 1.0 / 60.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let attitude = motion?.attitude else { return }
            tilt = tilt.smoothed(toward: .fromRadians(roll: attitude.roll, pitch: attitude.pitch - 0.6))
        }
        #endif
    }

    func stop() {
        #if os(iOS)
        manager.stopDeviceMotionUpdates()
        #endif
        hasHardware = false
    }

    func light(at now: Date) -> CGPoint {
        let source = hasHardware ? tilt : .idleDrift(phase: now.timeIntervalSinceReferenceDate * 0.05)
        return CGPoint(x: source.roll / OLEDChromaTilt.maxAngle, y: source.pitch / OLEDChromaTilt.maxAngle) * 0.6
    }
}

private extension CGPoint {
    static func * (point: CGPoint, scale: Double) -> CGPoint { CGPoint(x: point.x * scale, y: point.y * scale) }
}

/// The clip's mechanical snick, then the spring settling.
final class VisorHaptics {
    #if os(iOS)
    private var engine: CHHapticEngine?

    func click(after delay: Double) {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            if engine == nil {
                let engine = try CHHapticEngine()
                engine.isAutoShutdownEnabled = true
                self.engine = engine
            }
            guard let engine else { return }
            try engine.start()
            func tap(_ at: Double, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
                CHHapticEvent(eventType: .hapticTransient, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
                ], relativeTime: delay + at)
            }
            let pattern = try CHHapticPattern(events: [tap(0, 1, 0.95), tap(0.055, 0.42, 0.55), tap(0.11, 0.18, 0.3)],
                                              parameters: [])
            try engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
        } catch {
            engine = nil
        }
    }
    #else
    func click(after delay: Double) {}
    #endif
}

public extension View {
    /// Covers the app with the Visor Hatch Lab when launched with `-visorHatchLab`.
    func visorHatchLabLaunch(arguments: [String]) -> some View {
        overlay {
            if let launch = VisorHatchLaunch(arguments: arguments) {
                VisorHatchLab(launch: launch)
            }
        }
    }
}
#endif
