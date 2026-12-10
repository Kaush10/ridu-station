#if DEBUG || TESTFLIGHT
import Foundation
import QuartzCore
import StationDesignKit
import SwiftUI

/// Owns what the hatch shows. Deliberately not observable: the draw loop reads it every frame, and only the
/// two or three host-phase changes per boot reach SwiftUI.
///
/// Everything runs on `VisorClock` animation time, which only moves when a frame is drawn and never by more than
/// a thirtieth of a second, so a launch hitch can't skip the clip, the door or the zoom.
final class VisorHatchController: VisorFrameSource {
    enum Playback {
        /// Awake on the lab bench: the living loop under the picked expression.
        case resting(since: Double)
        /// The boot. The choreography starts on the first drawn frame, so a slow first frame skips nothing.
        case boot(VisorBootChoreography?)
        case script(VisorScript, since: Double)
        case scrub(Double)
        case still(VisorFrame)
    }

    enum HostPhase: Equatable {
        /// The hatch covers the app.
        case closed
        /// The camera is pushing through: the app shows through the aperture.
        case revealing
        /// The hatch is gone; its view is torn down.
        case open
    }

    var finish = VisorFinish.dark
    var reduceMotion = false
    let tilt = VisorTilt()
    let meter = VisorFrameMeter()
    let haptics = VisorHaptics()
    var onHostPhase: ((HostPhase) -> Void)?
    /// The display's refresh interval, from the screen the hatch draws on.
    var frameInterval = 1.0 / 60
    /// `-visorPerfLog`: every boot frame's animation time, real gap and phase, written when the hatch opens.
    var traceURL: URL?
    private(set) var playback = Playback.resting(since: 0)
    private(set) var hostPhase: HostPhase {
        didSet { if hostPhase != oldValue { onHostPhase?(hostPhase) } }
    }
    private var clock = VisorClock()
    private var rig = VisorCharacterRig(seed: .random(in: .min ... .max))
    /// Where the last wake is remembered, so the next launch opens differently.
    var wakeStore = UserDefaults.standard
    /// The wake the latest boot opened with, for the lab HUD.
    private(set) var lastWake: VisorWake?
    private var pendingWake = VisorWake.scan
    private var mood = (from: VisorExpression.idle, to: VisorExpression.idle, since: -Double.infinity)
    private var gate = VisorCalmGate()
    /// Lab boots: the data "arrives" this long after the first frame.
    private var simulatedReady: Double?
    private var hasCeiling = true
    private var lastDraw: Double?
    private var lastFrame = VisorFrame()
    private var trace: [String] = []
    private var tracedReady = false

    init(hostPhase: HostPhase = .closed) {
        self.hostPhase = hostPhase
    }

    var isStill: Bool {
        if case .still = playback { return true }
        return false
    }

    var expression: VisorExpression { mood.to }

    /// Animation time now: the last drawn frame's.
    var now: Double { clock.time }

    // MARK: Playback

    /// Starts a boot. `readyAfter` simulates the data arriving that long after the first frame; nil waits for `ready`.
    /// Each boot gets a fresh character seed and a wake other than the last one, unless a test pins them.
    func boot(readyAfter: Double? = nil, ceiling: Bool = true, seed: UInt64 = .random(in: .min ... .max),
              wake: VisorWake? = nil) {
        var random = VisorRandom(seed: seed)
        let last = wakeStore.string(forKey: VisorWake.storeKey).flatMap(VisorWake.init(rawValue:))
        pendingWake = wake ?? VisorWake.next(after: last, using: &random)
        wakeStore.set(pendingWake.rawValue, forKey: VisorWake.storeKey)
        lastWake = pendingWake
        rig = VisorCharacterRig(seed: random.next())
        gate = VisorCalmGate()
        simulatedReady = readyAfter
        hasCeiling = ceiling
        trace = ["t_anim,gap_ms,phase,event"]
        tracedReady = false
        play(.boot(nil))
        haptics.prepare()
    }

    /// The app's data is ready (or offline-ready). The door opens once the app behind it is calm too.
    func ready() {
        gate.ready(at: clock.time)
    }

    func rest() { play(.resting(since: clock.time)) }

    /// A fresh living loop: a new seed, so the lab bench never replays the same beats.
    func reseed() {
        rig = VisorCharacterRig(seed: .random(in: .min ... .max))
        rest()
    }

    func play(_ script: VisorScript) { play(.script(script, since: clock.time)) }

    func hold(_ frame: VisorFrame) { play(.still(frame)) }

    /// Scrubs the unlock, 0...1. Returns true when the scrub crossed the clip's snick.
    @discardableResult
    func scrub(to progress: Double) -> Bool {
        let script = VisorScript.unlock
        let mark = (script.click ?? 0) / script.duration
        var crossed = false
        if case .scrub(let previous) = playback { crossed = previous < mark && progress >= mark }
        play(.scrub(progress))
        if crossed { haptics.click() }
        return crossed
    }

    func express(_ expression: VisorExpression) {
        let now = clock.time
        let blend = VisorSpring.smooth((now - mood.since) / 0.22)
        mood = (from: blend < 0.5 ? mood.from : mood.to, to: expression, since: now)
        if !isResting { rest() }
    }

    /// A finger on the visor, in the living loop's own time so the rig's spring and pulse see a real age.
    func poke(at point: SIMD2<Double>, began: Bool) {
        guard let t = loopTime else { return }
        if began { rig.touchBegan(at: point, time: t) } else { rig.touchMoved(to: point, time: t) }
    }

    func release() {
        guard let t = loopTime else { return }
        rig.touchEnded(time: t)
    }

    /// The living loop's clock, while one is on screen.
    private var loopTime: Double? {
        switch playback {
        case .resting(let since): clock.time - since
        case .boot(let choreography?): choreography.loopTime(at: clock.time)
        default: nil
        }
    }

    private var isResting: Bool {
        if case .resting = playback { return true }
        return false
    }

    private func play(_ next: Playback) {
        playback = next
        lastDraw = nil
        if case .still(let frame) = next {
            tilt.stop()
            lastFrame = frame
            hostPhase = Self.phase(of: frame)
        } else {
            tilt.start()
            hostPhase = .closed
        }
    }

    // MARK: VisorFrameSource

    func frame(at wallTime: Double) -> VisorFrame {
        let gap = clock.advance(to: wallTime)
        let now = clock.time
        let frame: VisorFrame
        switch playback {
        case .resting(let since):
            let blend = VisorSpring.smooth((now - mood.since) / 0.22)
            let weights = VisorFace.mix(.expression(mood.from), .expression(mood.to), blend)
            frame = VisorFrame(face: rig.face(at: now - since).holding(weights))
        case .boot(let choreography):
            let running = advanceBoot(choreography, gap: gap, at: now)
            frame = running.frame(at: now, rig: rig)
        case .script(let script, let since):
            frame = VisorFrame(pose: script.pose(at: now - since))
        case .scrub(let progress):
            frame = VisorFrame(pose: VisorScript.unlock.pose(at: progress * VisorScript.unlock.duration))
        case .still(let still):
            frame = still
        }
        lastFrame = frame
        return frame
    }

    func didDraw(at wallTime: Double) {
        let now = clock.time
        defer { lastDraw = now }
        switch playback {
        case .boot(let choreography?):
            if let click = choreography.click, let lastDraw, lastDraw < click, now >= click { haptics.click() }
            if choreography.phase(at: now) == .done {
                if hostPhase != .open { writeTrace() }
                hostPhase = .open
                tilt.stop()
            } else {
                hostPhase = Self.phase(of: lastFrame)
            }
        case .script(let script, let since) where now - since >= script.duration:
            rest()
        case .scrub, .still:
            hostPhase = Self.phase(of: lastFrame)
        default:
            break
        }
    }

    /// One boot frame: start the choreography on the first, feed the calm gate, and open once it passes.
    private func advanceBoot(_ choreography: VisorBootChoreography?, gap: Double?, at now: Double) -> VisorBootChoreography {
        var running = choreography
            ?? VisorBootChoreography(start: now, wake: pendingWake, reduceMotion: reduceMotion, hasCeiling: hasCeiling)
        var event = choreography == nil ? "first-frame wake=\(running.wake.rawValue)" : ""
        if let after = simulatedReady, now >= running.start + after {
            gate.ready(at: now)
            simulatedReady = nil
        }
        if gate.readySince != nil, !tracedReady {
            tracedReady = true
            event += " ready"
        }
        if gate.frame(gap: gap, at: now, interval: frameInterval), running.readyAt == nil {
            running.ready(at: now)
            event += " calm-open"
        }
        playback = .boot(running)
        if traceURL != nil {
            let line = String(format: "%.4f,%.2f,", now - running.start, (gap ?? 0) * 1000)
            trace.append(line + "\(running.phase(at: now)),\(event.trimmingCharacters(in: .whitespaces))")
        }
        return running
    }

    private func writeTrace() {
        guard let traceURL, trace.count > 1 else { return }
        try? Data(trace.joined(separator: "\n").utf8).write(to: traceURL)
    }

    private static func phase(of frame: VisorFrame) -> HostPhase {
        let arrival = frame.pose.arrival
        return arrival >= 1 ? .open : arrival > 0 ? .revealing : .closed
    }
}

#if os(iOS)
/// Puts the hatch over `content`, which lays out underneath at full size and shows through as the camera pushes in.
/// The app itself never animates during the reveal: scaling a glass-heavy screen re-renders every blur each frame
/// and starved the hatch's drawable on device (50–58 ms frames through the zoom).
/// Once the hatch has opened, its Metal view is torn down and costs nothing.
struct VisorHatchHost<Content: View>: View {
    let controller: VisorHatchController
    var revision = 0
    @ViewBuilder var content: Content
    @State private var phase: VisorHatchController.HostPhase?

    var body: some View {
        let phase = phase ?? controller.hostPhase
        content
            .allowsHitTesting(phase == .open)
            .overlay {
                if phase != .open {
                    GeometryReader { proxy in
                        VisorMetalView(source: controller, revision: revision)
                            .contentShape(Rectangle())
                            .gesture(poke(in: proxy.size))
                    }
                    .ignoresSafeArea()
                }
            }
            .onAppear {
                self.phase = controller.hostPhase
                controller.onHostPhase = { self.phase = $0 }
            }
    }

    /// Tap or drag anywhere on the visor: the eyes blink at the finger, perk up and follow it.
    private func poke(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                let (center, radius) = VisorUniforms.geometry(for: size)
                let offset = (SIMD2(drag.location.x, drag.location.y) - center) / (radius * 1.1)
                let point = pointwiseMin(pointwiseMax(offset, SIMD2(-1, -1)), SIMD2(1, 1))
                controller.poke(at: point, began: drag.translation == .zero)
            }
            .onEnded { _ in controller.release() }
    }
}

/// The real cold launch: the hatch boots over the app and opens as soon as the station is ready.
private struct VisorColdLaunchModifier: ViewModifier {
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var controller: VisorHatchController
    private let runs: Bool

    init(runs: Bool, traces: Bool) {
        self.runs = runs
        let controller = VisorHatchController(hostPhase: runs ? .closed : .open)
        if runs { VisorRenderCore.prewarm() }
        if traces {
            controller.traceURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
                .appending(path: "visor-coldlaunch.csv")
        }
        let finish = UserDefaults.standard.string(forKey: VisorColdLaunch.finishKey).flatMap(VisorFinish.init(rawValue:))
        controller.finish = finish ?? .dark
        _controller = State(initialValue: controller)
    }

    func body(content: Content) -> some View {
        VisorHatchHost(controller: controller) { content }
            .onAppear {
                guard runs else { return }
                controller.reduceMotion = reduceMotion
                controller.boot()
                if station.launchReadiness.isReady { controller.ready() }
            }
            .onChange(of: station.launchReadiness.isReady) { _, ready in
                if runs, ready { controller.ready() }
            }
    }
}

/// The Visor Hatch Lab: the hatch over a live, properly hosted Today, with boot simulations and telemetry.
struct VisorHatchLab: View {
    var launch = VisorHatchLaunch()
    var onClose: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var controller = VisorHatchController()
    @State private var navigation = PublicNavigation()
    @State private var stage = PublicStage()
    @State private var finish = VisorFinish.dark
    @State private var expression = VisorExpression.idle
    @State private var scrub = 0.0
    @State private var hidesHUD = false
    @State private var collapsesHUD = false
    @State private var revision = 0
    @State private var wakeTitle: String?
    @AppStorage(VisorColdLaunch.enabledKey) private var coldLaunch = true
    @AppStorage(VisorColdLaunch.finishKey) private var savedFinish = VisorFinish.dark.rawValue

    var body: some View {
        VisorHatchHost(controller: controller, revision: revision) {
            NavigationStack {
                PublicRootView(root: .today)
                    .navigationTitle(PublicRoot.today.title)
                    .navigationBarTitleDisplayMode(.inline)
            }
            .environment(navigation)
            .environment(\.publicStage, stage)
            .overlay { PublicStageHost(stage: stage) }
        }
        .overlay(alignment: .bottom) {
            if !hidesHUD { hud }
        }
        .overlay(alignment: .top) {
            if !hidesHUD { VisorFramePill(meter: controller.meter) }
        }
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.8).onEnded { _ in hidesHUD = false })
        .onAppear(perform: start)
        .onDisappear { controller.tilt.stop() }
    }

    private func start() {
        finish = launch.finish ?? VisorFinish(rawValue: savedFinish) ?? .dark
        controller.finish = finish
        controller.reduceMotion = reduceMotion
        hidesHUD = launch.hidesHUD
        if launch.logsPerf { logPerf() }
        if launch.dumps {
            // Kaush's Build 20 case: a finger on the visor, lifted, then the idle loop. Dumped after it settles.
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                controller.poke(at: [0.6, -0.4], began: true)
                try? await Task.sleep(for: .seconds(0.4))
                controller.release()
                try? await Task.sleep(for: .seconds(1))
                dump()
            }
        }
        if let phase = launch.phase {
            controller.hold(phase.frame)
        } else {
            controller.rest()
        }
    }

    /// Every lab boot rolls a fresh seed and a new wake, so tapping again shows the variety.
    private func boot(readyAfter: Double? = nil, ceiling: Bool = true) {
        controller.boot(readyAfter: readyAfter, ceiling: ceiling)
        wakeTitle = controller.lastWake?.title
    }

    private func logPerf() {
        guard let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = folder.appending(path: "visor-perf.csv")
        try? Data("fps,frame_ms,worst_ms,gpu_ms\n".utf8).write(to: url)
        guard let file = try? FileHandle(forWritingTo: url) else { return }
        _ = try? file.seekToEnd()
        controller.meter.onSample = { fps, frame, worst, gpu in
            let line = String(format: "%.1f,%.2f,%.2f,%.3f\n", fps, frame, worst, gpu ?? -1)
            try? file.write(contentsOf: Data(line.utf8))
        }
    }

    /// Lab `-visorDump`: the live frame, rendered on this device's GPU, plus the uniforms that drew it.
    private func dump() {
        guard let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              let core = VisorRenderCore(colorFormat: .bgra8Unorm_srgb),
              let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        let size = scene.screen.bounds.size, scale = Double(scene.screen.scale)
        let now = CACurrentMediaTime()
        let uniforms = VisorUniforms(controller.frame(at: now), size: size, scale: scale, finish: controller.finish,
                                     tilt: controller.tilt.light(at: now), time: now)
        let width = Int(Double(size.width) * scale), height = Int(Double(size.height) * scale)
        if let pixels = core.snapshot(uniforms, width: width, height: height) {
            try? Data(pixels).write(to: folder.appending(path: "visor-dump.bgra"))
        }
        let fields = Mirror(reflecting: uniforms).children.map { "\($0.label ?? "?") \($0.value)" }
        let text = (["size \(width)x\(height)", "stride \(MemoryLayout<VisorUniforms>.stride)"] + fields)
            .joined(separator: "\n")
        try? Data(text.utf8).write(to: folder.appending(path: "visor-dump.txt"))
    }

    private var hud: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Visor Hatch Lab").publicText(PublicType.sheetTitle)
                Spacer()
                Button(collapsesHUD ? "Show" : "Collapse") { collapsesHUD.toggle() }
                    .buttonStyle(.publicKey(.metal, compact: true))
                Button("Hide HUD") { hidesHUD = true }
                    .buttonStyle(.publicKey(.metal, compact: true))
                if let onClose {
                    Button("Close", action: onClose)
                        .buttonStyle(.publicKey(.metal, compact: true))
                }
            }
            if !collapsesHUD {
                Picker("Finish", selection: $finish) {
                    ForEach(VisorFinish.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: finish) { _, finish in
                    controller.finish = finish
                    savedFinish = finish.rawValue
                    revision += 1
                }
                keys([
                    ("Cached Fast", { boot(readyAfter: 0.05) }),
                    ("Slow Net", { boot(readyAfter: 2.5) }),
                    ("Offline Stall", { boot() }),
                    ("Random Wake", { boot(ceiling: false) }),
                    ("Blink Check", { controller.play(.blinkCheck) }),
                    ("Reset", { controller.reseed() }),
                ])
                if let wakeTitle {
                    Text("Wake · \(wakeTitle)").publicText(PublicType.detail)
                }
                Picker("Expression", selection: $expression) {
                    ForEach(VisorExpression.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: expression) { _, expression in controller.express(expression) }
                VStack(alignment: .leading, spacing: 4) {
                    let script = VisorScript.unlock
                    Text("Scrub unlock \(Int((scrub * 100).rounded()))% · \(Int(scrub * script.duration * 1000)) ms")
                        .publicText(PublicType.detail)
                    Slider(value: Binding(get: { scrub }, set: { value in
                        scrub = value
                        controller.scrub(to: value)
                    }), in: 0...1)
                    .tint(PublicColor.liveGreen)
                }
                Toggle("Cold Launch on App Open", isOn: $coldLaunch)
                    .publicText(PublicType.rowTitle)
                    .tint(PublicColor.actionGreen)
            }
        }
        .padding(16)
        .glassEffect(.regular.tint(PublicColor.ground.opacity(0.55)), in: .rect(cornerRadius: PublicRadius.slab))
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func keys(_ items: [(String, () -> Void)]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 2), spacing: 6) {
            ForEach(items.indices, id: \.self) { index in
                Button(items[index].0, action: items[index].1)
                    .buttonStyle(.publicKey(.metal, compact: true, fillsWidth: true))
            }
        }
    }
}

/// `118 FPS · 8.4 ms`: the draw loop's own cadence, refreshed four times a second.
private struct VisorFramePill: View {
    let meter: VisorFrameMeter

    var body: some View {
        let gpu = meter.gpuMilliseconds.map { String(format: " · GPU %.1f ms", $0) } ?? ""
        Text(String(format: "%.0f FPS · %.1f ms · worst %.1f", meter.fps, meter.frameMilliseconds,
                    meter.worstMilliseconds) + gpu)
            .publicText(PublicType.detail)
            .monospacedDigit()
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .glassEffect(.regular.tint(PublicColor.ground.opacity(0.55)), in: .capsule)
            .environment(\.colorScheme, .dark)
            .allowsHitTesting(false)
    }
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

    /// Plays the Visor Hatch over the app's real cold launch, unless a lab, fixture or test owns the launch or the
    /// Ceremony Lab switched it off. Expects a `PublicStation` in the environment.
    func visorColdLaunch(arguments: [String], environment: [String: String]) -> some View {
        let enabled = UserDefaults.standard.object(forKey: VisorColdLaunch.enabledKey) as? Bool ?? true
        let runs = VisorColdLaunch.runs(arguments: arguments, environment: environment, enabled: enabled)
        return modifier(VisorColdLaunchModifier(runs: runs, traces: arguments.contains("-visorPerfLog")))
    }
}
#endif
#endif
