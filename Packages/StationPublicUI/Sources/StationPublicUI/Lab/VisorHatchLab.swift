#if DEBUG || TESTFLIGHT
import Foundation
import QuartzCore
import StationDesignKit
import SwiftUI

/// The hatch's main-thread face: SwiftUI and the lab send commands through it, and it mirrors the host phase.
/// Deliberately not observable: frames never reach SwiftUI, only the two or three host-phase changes per boot.
/// The state itself lives in `engine`, stepped by the render thread.
final class VisorHatchController {
    typealias Playback = VisorStage.Playback
    typealias HostPhase = VisorStage.HostPhase

    let engine: VisorEngine
    let meter = VisorFrameMeter()
    var onHostPhase: ((HostPhase) -> Void)?
    #if os(iOS)
    /// The hatch on screen: it hears each phase change before SwiftUI does.
    weak var view: VisorHatchView?
    #endif
    private(set) var hostPhase: HostPhase
    /// Where the last wake is remembered, so the next launch opens differently.
    var wakeStore = UserDefaults.standard
    /// The wake the latest boot opened with, for the lab HUD.
    private(set) var lastWake: VisorWake?
    /// The finished boot, for the cold-launch UI tests: which opening, and its first frame, unlock and end, in
    /// seconds since 1970. A cached pop is over before a test can find the hatch.
    private(set) var report: String?
    /// The Today sections on screen when the door was allowed to open, for the report.
    private var sections: [String] = []

    init(hostPhase: HostPhase = .closed) {
        engine = VisorEngine(stage: VisorStage(hostPhase: hostPhase))
        self.hostPhase = hostPhase
        engine.connect(phase: { [weak self] in
            Task { @MainActor in self?.syncPhase() }
        }, sample: { [weak meter] sample in
            Task { @MainActor in meter?.publish(sample) }
        })
    }

    var finish: VisorFinish {
        get { engine.stage.withLock { $0.finish } }
        set { engine.stage.withLock { $0.finish = newValue } }
    }

    var texture: VisorTexture {
        get { engine.stage.withLock { $0.texture } }
        set { engine.stage.withLock { $0.texture = newValue } }
    }

    var glare: Double {
        get { engine.stage.withLock { $0.glare } }
        set { engine.stage.withLock { $0.glare = newValue } }
    }

    var hardware: VisorHardware {
        get { engine.stage.withLock { $0.hardware } }
        set { engine.stage.withLock { $0.hardware = newValue } }
    }

    var waitStyle: VisorWaitStyle {
        get { engine.stage.withLock { $0.waitStyle } }
        set { engine.stage.withLock { $0.waitStyle = newValue } }
    }

    var readoutStyle: VisorReadoutStyle {
        get { engine.stage.withLock { $0.readoutStyle } }
        set { engine.stage.withLock { $0.readoutStyle = newValue } }
    }

    var reduceMotion: Bool {
        get { engine.stage.withLock { $0.reduceMotion } }
        set { engine.stage.withLock { $0.reduceMotion = newValue } }
    }

    /// `-visorPerfLog`: every boot frame's animation time, real gap and phase, written when the hatch opens.
    var traceURL: URL? {
        get { engine.traceURL }
        set {
            engine.traceURL = newValue
            engine.stage.withLock { $0.tracing = newValue != nil }
        }
    }

    var playback: Playback { engine.stage.withLock { $0.playback } }
    var isStill: Bool { engine.isStill }
    var expression: VisorExpression { engine.stage.withLock { $0.expression } }
    var lastFrame: VisorFrame { engine.stage.withLock { $0.lastFrame } }

    // MARK: Playback

    /// Starts a boot. `readyAfter` simulates the data arriving that long after the first frame; nil waits for `ready`.
    /// Each boot gets a fresh character seed and a wake other than the last one, unless a test pins them.
    func boot(readyAfter: Double? = nil, ceiling: Bool = true, seed: UInt64 = .random(in: .min ... .max),
              wake: VisorWake? = nil) {
        var random = VisorRandom(seed: seed)
        let last = wakeStore.string(forKey: VisorWake.storeKey).flatMap(VisorWake.init(rawValue:))
        let chosen = wake ?? VisorWake.next(after: last, using: &random)
        wakeStore.set(chosen.rawValue, forKey: VisorWake.storeKey)
        lastWake = chosen
        let rigSeed = random.next()
        command { $0.boot(wake: chosen, seed: rigSeed, readyAfter: readyAfter, ceiling: ceiling) }
        engine.haptics.prepare()
    }

    /// The app's data is ready (or offline-ready). The door opens once the main thread is calm too.
    func ready(cached: Bool = false) { command { $0.ready(cached: cached) } }

    /// The station's launch moved on: its real stages feed the readout and the eyes, and readiness opens the door.
    /// Called synchronously from `PublicStation`, so the hatch hears it the moment it happens, not after Today's
    /// first layout.
    /// The door waits for Today's proof that it drew its first screen (`drawn`), not for readiness alone: readiness
    /// says the data is in, the proof says the screen under the hatch shows it.
    func launch(_ readiness: PublicLaunchReadiness, _ progress: PublicLaunchProgress, sections: [String] = []) {
        if progress.drawn { self.sections = sections }
        command {
            $0.progressed(done: progress.done, steps: progress.steps)
            if readiness.isReady, progress.drawn { $0.ready(cached: readiness == .cachedReady) }
        }
    }

    /// One main-thread display-link callback: the calm gate's heartbeat.
    func mainBeat(at time: Double, interval: Double) {
        engine.mainBeat(at: time, interval: interval)
        syncPhase()
    }

    func rest() { command { $0.rest() } }

    /// A fresh living loop: a new seed, so the lab bench never replays the same beats.
    func reseed() {
        let seed = UInt64.random(in: .min ... .max)
        command { $0.reseed(seed) }
    }

    func play(_ script: VisorScript) { command { $0.play(script) } }

    func hold(_ frame: VisorFrame) { command { $0.hold(frame) } }

    /// Scrubs the unlock, 0...1. Returns true when the scrub crossed the clip's snick.
    @discardableResult
    func scrub(to progress: Double) -> Bool {
        let crossed = engine.stage.withLock { $0.scrub(to: progress) }
        syncPhase()
        if crossed { engine.haptics.click() }
        return crossed
    }

    func express(_ expression: VisorExpression) { command { $0.express(expression) } }

    /// A finger on the visor, in the living loop's own time.
    func poke(at point: SIMD2<Double>, began: Bool) {
        engine.stage.withLock { $0.poke(at: point, began: began) }
    }

    func release() { engine.stage.withLock { $0.release() } }

    // MARK: Frames off the render thread (tests and the lab's dump)

    func frame(at wall: Double) -> VisorFrame { engine.stage.withLock { $0.frame(at: wall) } }

    func didDraw(at wall: Double) {
        let events = engine.stage.withLock { $0.didDraw(at: wall) }
        engine.handle(events)
        syncPhase()
    }

    private func command(_ change: (inout VisorStage) -> Void) {
        engine.stage.withLock { change(&$0) }
        syncPhase()
    }

    /// Mirrors the stage's host phase onto the main actor.
    func syncPhase() {
        let phase = engine.stage.withLock { $0.hostPhase }
        guard phase != hostPhase else { return }
        hostPhase = phase
        if phase == .open {
            PublicLaunchTimeline.mark("today-interactive")
            let (boot, opening, done) = engine.stage.withLock { ($0.bootWall, $0.openingWall, $0.doneWall) }
            func epoch(_ wall: Double) -> String {
                String(format: "%.3f", Date().timeIntervalSince1970 - (CACurrentMediaTime() - wall))
            }
            if let boot {
                report = "kind=\(boot.kind.map { "\($0)" } ?? "-");first=\(epoch(boot.first));unlock="
                    + (opening.map(epoch) ?? "-") + ";gone=\(done.map(epoch) ?? "-");heard=\(epoch(CACurrentMediaTime()))"
                    + ";sections=\(sections.joined(separator: ","))"
            }
        }
        #if os(iOS)
        view?.apply(phase: phase)
        #endif
        onHostPhase?(phase)
    }
}

#if os(iOS)
/// Puts the hatch over `content`, which lays out underneath at full size and shows through as the camera pushes in.
/// The app itself never animates during the reveal: scaling a glass-heavy screen re-renders every blur each frame
/// and starved the hatch's drawable on device (50–58 ms frames through the zoom). The app's depth of field is one
/// system blur racked by Core Animation, never a per-frame SwiftUI blur. The hatch view takes every touch until the
/// stage opens; then it lets them through and is torn down, costing nothing.
struct VisorHatchHost<Content: View>: View {
    let controller: VisorHatchController
    var revision = 0
    /// Leaves the finished boot's report on screen for the UI tests (`-visorColdLaunch`).
    var reports = false
    @ViewBuilder var content: Content
    @State private var phase: VisorHatchController.HostPhase?

    var body: some View {
        let phase = phase ?? controller.hostPhase
        content
            // Behind the closed hatch the app lands at rest: entrances play only where they can be seen.
            .environment(\.publicLaunchCovered, phase == .closed)
            .overlay {
                if phase != .open {
                    VisorMetalView(controller: controller, revision: revision)
                        .ignoresSafeArea()
                }
            }
            .overlay(alignment: .topLeading) {
                if reports, phase == .open, let report = controller.report {
                    Color.clear
                        .frame(width: 1, height: 1)
                        .accessibilityElement()
                        .accessibilityIdentifier("visor.report")
                        .accessibilityValue(report)
                }
            }
            .onAppear {
                self.phase = controller.hostPhase
                controller.onHostPhase = { self.phase = $0 }
            }
    }
}

/// The real cold launch: the hatch boots over the app and opens as soon as the station is ready.
private struct VisorColdLaunchModifier: ViewModifier {
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var controller: VisorHatchController
    private let runs: Bool
    private let reports: Bool

    init(runs: Bool, traces: Bool, reports: Bool) {
        self.runs = runs
        self.reports = reports
        let controller = VisorHatchController(hostPhase: runs ? .closed : .open)
        if runs { VisorRenderCore.prewarm() }
        if traces {
            controller.traceURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
                .appending(path: "visor-coldlaunch.csv")
        }
        let defaults = UserDefaults.standard
        controller.finish = defaults.string(forKey: VisorColdLaunch.finishKey).flatMap(VisorFinish.init(rawValue:)) ?? .dark
        controller.texture = defaults.string(forKey: VisorColdLaunch.textureKey).flatMap(VisorTexture.init(rawValue:))
            ?? .beadBlasted
        controller.glare = defaults.object(forKey: VisorColdLaunch.glareKey) as? Double ?? VisorFinish.defaultGlare
        controller.hardware = defaults.string(forKey: VisorColdLaunch.hardwareKey).flatMap(VisorHardware.init(rawValue:))
            ?? .standard
        controller.waitStyle = defaults.string(forKey: VisorColdLaunch.waitKey).flatMap(VisorWaitStyle.init(rawValue:))
            ?? .standard
        controller.readoutStyle = defaults.string(forKey: VisorColdLaunch.readoutKey)
            .flatMap(VisorReadoutStyle.init(rawValue:)) ?? .standard
        _controller = State(initialValue: controller)
    }

    func body(content: Content) -> some View {
        VisorHatchHost(controller: controller, reports: reports) { content }
            .onAppear {
                guard runs else { return }
                controller.reduceMotion = reduceMotion
                controller.boot()
                let controller = controller
                let station = station
                station.onLaunchChange = { controller.launch($0, $1, sections: station.launchSections) }
                controller.launch(station.launchReadiness, station.launchProgress, sections: station.launchSections)
            }
            .onChange(of: station.welcomeState, initial: true) { _, state in
                if runs, state == .welcome { controller.ready(cached: true) }
            }
            .onDisappear { station.onLaunchChange = nil }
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
    @State private var texture = VisorTexture.beadBlasted
    @State private var expression = VisorExpression.idle
    @State private var scrub = 0.0
    @State private var hidesHUD = false
    @State private var collapsesHUD = false
    @State private var revision = 0
    @State private var wakeTitle: String?
    @AppStorage(VisorColdLaunch.enabledKey) private var coldLaunch = true
    @AppStorage(VisorColdLaunch.finishKey) private var savedFinish = VisorFinish.dark.rawValue
    @AppStorage(VisorColdLaunch.textureKey) private var savedTexture = VisorTexture.beadBlasted.rawValue
    @AppStorage(VisorColdLaunch.glareKey) private var glare = VisorFinish.defaultGlare
    @AppStorage(VisorColdLaunch.hardwareKey) private var hardware = VisorHardware.standard
    @AppStorage(VisorColdLaunch.waitKey) private var wait = VisorWaitStyle.standard
    @AppStorage(VisorColdLaunch.readoutKey) private var readout = VisorReadoutStyle.standard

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
    }

    private func start() {
        finish = launch.finish ?? VisorFinish(rawValue: savedFinish) ?? .dark
        texture = launch.texture ?? VisorTexture(rawValue: savedTexture) ?? .beadBlasted
        controller.finish = finish
        controller.texture = texture
        controller.glare = glare
        controller.hardware = hardware
        controller.waitStyle = wait
        controller.readoutStyle = readout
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
                saveFrame()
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
        controller.meter.onSample = { sample in
            let line = String(format: "%.1f,%.2f,%.2f,%.3f\n", sample.fps, sample.frameMilliseconds,
                              sample.worstMilliseconds, sample.gpuMilliseconds ?? -1)
            try? file.write(contentsOf: Data(line.utf8))
        }
    }

    /// Lab `-visorDump`: the live frame, rendered on this device's GPU, plus the uniforms that drew it.
    private func saveFrame() {
        guard let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              let core = VisorRenderCore(colorFormat: .bgra8Unorm_srgb),
              let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        let size = scene.screen.bounds.size, scale = Double(scene.screen.scale)
        let now = CACurrentMediaTime()
        let uniforms = VisorUniforms(controller.frame(at: now), size: size, scale: scale, finish: controller.finish,
                                     texture: controller.texture, glare: controller.glare, hardware: controller.hardware, tilt: controller.engine.tilt.light(at: now), time: now)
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
                Picker("Texture", selection: $texture) {
                    ForEach(VisorTexture.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: texture) { _, texture in
                    controller.texture = texture
                    savedTexture = texture.rawValue
                    revision += 1
                }
                VisorGlareSlider(glare: $glare)
                    .onChange(of: glare) { _, glare in
                        controller.glare = glare
                        revision += 1
                    }
                VisorHardwarePicker(hardware: $hardware)
                    .onChange(of: hardware) { _, hardware in
                        controller.hardware = hardware
                        revision += 1
                    }
                // Each takes hold on the next boot.
                VisorWaitPicker(wait: $wait)
                    .onChange(of: wait) { _, wait in controller.waitStyle = wait }
                VisorReadoutPicker(readout: $readout)
                    .onChange(of: readout) { _, readout in controller.readoutStyle = readout }
                keys([
                    ("Cached Fast", { boot(readyAfter: 0.05) }),
                    ("Slow Net", { boot(readyAfter: 20, ceiling: false) }),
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
        return modifier(VisorColdLaunchModifier(runs: runs, traces: arguments.contains("-visorPerfLog"),
                                                reports: arguments.contains(VisorColdLaunch.forceArgument)))
    }
}
#endif
#endif
