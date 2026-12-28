#if DEBUG || TESTFLIGHT
import Foundation
import QuartzCore
import Synchronization

/// Everything the hatch shows, advanced one drawn frame at a time. A plain value: `VisorEngine` keeps it behind a
/// mutex, so the render thread steps it while the main thread sends commands, each side holding the lock for
/// microseconds.
///
/// Everything runs on `VisorClock` animation time, which only moves when a frame is drawn and never by more than
/// a thirtieth of a second, so a hitch can't skip the clip, the door or the zoom.
nonisolated struct VisorStage {
    /// How long a ready app waits behind the launch ground for a first frame. A cold shader cache takes about a
    /// second; past this Metal isn't coming, and the app opens without the hatch.
    static let firstFrameLimit = 3.0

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
        /// The door is swinging or the camera is pushing through: the app shows through the aperture.
        case revealing
        /// The hatch is gone; its view and render thread are torn down.
        case open
    }

    /// What one drawn frame asks of the world outside the stage. The engine acts on it outside the lock.
    struct Events: Equatable {
        /// The clip let go: the haptic double-click.
        var click = false
        /// The host phase changed.
        var phase: HostPhase?
        /// The boot's frame trace, once it has opened.
        var trace: [String]?
        /// The boot has opened: the render thread tears down.
        var done = false
    }

    var finish = VisorFinish.dark
    var texture = VisorTexture.beadBlasted
    /// How much studio the dark glass reflects, 0...1.
    var glare = VisorFinish.defaultGlare
    var hardware = VisorHardware.standard
    var waitStyle = VisorWaitStyle.standard
    var readoutStyle = VisorReadoutStyle.standard
    var reduceMotion = false
    /// Record the boot's frame trace (`-visorPerfLog`).
    var tracing = false
    private(set) var playback = Playback.resting(since: 0)
    private(set) var hostPhase: HostPhase
    private(set) var lastFrame = VisorFrame()
    private var clock = VisorClock()
    private var rig = VisorCharacterRig(seed: 0)
    private var pendingWake = VisorWake.scan
    private var mood = (from: VisorExpression.idle, to: VisorExpression.idle, since: -Double.infinity)
    private var gate = VisorCalmGate()
    /// The app said its data is in. The render side stamps it in animation time, the main beat in wall time.
    private var readyRequested = false
    /// The ready signal came from the launch cache: the hatch pops instead of playing the ceremony.
    private var readyCached = false
    /// The launch's real stages so far: how many are in, of how many.
    private var launchProgress = (done: 0, steps: 0)
    private var sweepsLogged = 0
    /// How long Metal took to build the hatch's pipelines on this launch, in seconds.
    var compileTime = 0.0
    /// The launch ground is up behind the hatch: the view clears it from the main thread once the hatch covers the app.
    var isGrounded = false
    /// The main thread's heartbeat has proved the app ready and calm.
    private var settled = false
    /// Settled, and the ground is down: an opening shows the app, never the ground.
    private var calm = false
    private var lastBeat: Double?
    /// The boot's first main-thread beat, in wall time: when the launch ground went up.
    private var firstBeat: Double?
    /// Lab boots: the data "arrives" this long after the first frame.
    private var simulatedReady: Double?
    private var hasCeiling = true
    private var lastDraw: Double?
    /// The wall time of the last frame, so animation times map back onto the display's clock.
    private var lastWall: Double?
    private var trace: [String] = []
    /// When the boot's last frame was drawn, on the display's clock: the moment the hatch stopped covering the app.
    private(set) var doneWall: Double?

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

    // MARK: Commands

    /// `done` of the launch's `steps` real stages are in (`PublicLaunchProgress`): the readout and the eyes follow.
    mutating func progressed(done: Int, steps: Int) {
        launchProgress = (max(done, launchProgress.done), steps)
    }

    mutating func boot(wake: VisorWake, seed: UInt64, readyAfter: Double?, ceiling: Bool) {
        pendingWake = wake
        rig = VisorCharacterRig(seed: seed)
        gate = VisorCalmGate()
        readyRequested = false
        readyCached = false
        launchProgress = (0, 0)
        sweepsLogged = 0
        doneWall = nil
        settled = false
        calm = false
        lastBeat = nil
        firstBeat = nil
        simulatedReady = readyAfter
        hasCeiling = ceiling
        trace = ["t_anim,gap_ms,phase,event,scale,zoom,swing,focus,opacity,wait_ms,encode_ms"]
        play(.boot(nil))
    }

    /// The app's data is ready (or offline-ready), `cached` when Today drew it from the launch cache. The hatch opens
    /// once the main thread is calm too.
    mutating func ready(cached: Bool = false) {
        readyRequested = true
        readyCached = readyCached || cached
    }

    /// One main-thread display-link callback, at wall time `time` on a display refreshing every `interval` seconds.
    /// The render thread keeps its cadence through any main-thread stall, so only these beats can prove the app calm.
    mutating func mainBeat(at time: Double, interval: Double) {
        defer { lastBeat = time }
        if readyRequested { gate.ready(at: time, cached: readyCached) }
        if gate.frame(gap: lastBeat.map { time - $0 }, at: time, interval: interval) { settled = true }
        if settled, !isGrounded { calm = true }
        let since = firstBeat ?? time
        firstBeat = since
        // The safety cap runs on drawn frames, so with none drawn this beat is the only clock left.
        if case .boot(nil) = playback, time - since >= (settled ? Self.firstFrameLimit : VisorBootChoreography.ceiling) {
            hold(VisorFrame(pose: VisorPose(fade: 0)))
        }
    }

    mutating func rest() { play(.resting(since: clock.time)) }

    mutating func reseed(_ seed: UInt64) {
        rig = VisorCharacterRig(seed: seed)
        rest()
    }

    mutating func play(_ script: VisorScript) { play(.script(script, since: clock.time)) }

    mutating func hold(_ frame: VisorFrame) { play(.still(frame)) }

    /// Scrubs the unlock, 0...1. Returns true when the scrub crossed the clip's snick.
    mutating func scrub(to progress: Double) -> Bool {
        let script = VisorScript.unlock
        let mark = (script.click ?? 0) / script.duration
        var crossed = false
        if case .scrub(let previous) = playback { crossed = previous < mark && progress >= mark }
        play(.scrub(progress))
        return crossed
    }

    mutating func express(_ expression: VisorExpression) {
        let now = clock.time
        let blend = VisorSpring.smooth((now - mood.since) / 0.22)
        mood = (from: blend < 0.5 ? mood.from : mood.to, to: expression, since: now)
        if !isResting { rest() }
    }

    /// A finger on the visor, in the living loop's own time so the rig's spring and pulse see a real age.
    mutating func poke(at point: SIMD2<Double>, began: Bool) {
        guard let t = loopTime else { return }
        if began { rig.touchBegan(at: point, time: t) } else { rig.touchMoved(to: point, time: t) }
    }

    mutating func release() {
        guard let t = loopTime else { return }
        rig.touchEnded(time: t)
    }

    /// When the boot's opening started, on the display's clock (`CACurrentMediaTime`): nil until it has started. (A
    /// scheduled opening can still be the safety cap's, until the ready signal moves it earlier.)
    var openingWall: Double? {
        guard case .boot(let choreography?) = playback, let opening = choreography.opening, opening.at <= clock.time,
              let lastWall else { return nil }
        return lastWall + opening.at - clock.time
    }

    /// The boot's first frame on the display's clock, and which opening it chose once one has started.
    var bootWall: (first: Double, kind: VisorBootChoreography.Opening?)? {
        guard case .boot(let choreography?) = playback, let lastWall else { return nil }
        let kind = choreography.opening.flatMap { $0.at <= clock.time ? $0.kind : nil }
        return (lastWall + choreography.start - clock.time, kind)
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

    private mutating func play(_ next: Playback) {
        playback = next
        lastDraw = nil
        if case .still(let frame) = next {
            lastFrame = frame
            hostPhase = Self.phase(of: frame)
        } else {
            hostPhase = .closed
        }
    }

    // MARK: Frames

    /// One frame at wall time `wall`, then what it asks of the outside world.
    mutating func render(at wall: Double) -> (frame: VisorFrame, events: Events) {
        let frame = frame(at: wall)
        return (frame, didDraw(at: wall))
    }

    mutating func frame(at wall: Double) -> VisorFrame {
        let gap = clock.advance(to: wall)
        lastWall = wall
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
            if tracing, trace.count > 1 {
                let pose = frame.pose
                trace[trace.count - 1] += String(format: ",%.4f,%.4f,%.2f,%.4f,%.4f", pose.scale, pose.zoom, pose.swing,
                                                 pose.focus, pose.hatchOpacity)
            }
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

    mutating func didDraw(at wall: Double) -> Events {
        let now = clock.time
        let phase = hostPhase
        var events = Events()
        switch playback {
        case .boot(let choreography?):
            if let click = choreography.click, let lastDraw, lastDraw < click, now >= click { events.click = true }
            let done = choreography.phase(at: now) == .done
            hostPhase = done ? .open : Self.phase(of: lastFrame)
            // Once per boot, on the first frame the host reads open: as the camera arrives the host tears the hatch
            // down, a few frames before the unlock's clip ends, and this thread never draws again.
            if hostPhase == .open, doneWall == nil {
                doneWall = lastWall
                if tracing, trace.count > 1 { events.trace = trace }
            }
            events.done = done
        case .script(let script, let since):
            if let click = script.click, let lastDraw, lastDraw - since < click, now - since >= click { events.click = true }
            if now - since >= script.duration { rest() } else { hostPhase = Self.phase(of: lastFrame) }
        case .scrub, .still:
            hostPhase = Self.phase(of: lastFrame)
        default:
            break
        }
        // Set before returning: a `defer` would write to the copy after it had been handed back.
        lastDraw = now
        if hostPhase != phase { events.phase = hostPhase }
        return events
    }

    /// One boot frame: start the choreography on the first, stamp the data and the calm signal, open once both are in.
    private mutating func advanceBoot(_ choreography: VisorBootChoreography?, gap: Double?, at now: Double)
        -> VisorBootChoreography {
        var running = choreography ?? {
            var fresh = VisorBootChoreography(start: now, wake: pendingWake, reduceMotion: reduceMotion,
                                              hasCeiling: hasCeiling, isCold: compileTime > VisorBootChoreography.coldCompile)
            fresh.waitStyle = waitStyle
            fresh.readoutStyle = readoutStyle
            return fresh
        }()
        var event = choreography == nil ? "first-frame wake=\(running.wake.rawValue) compile=\(String(format: "%.3f", compileTime))" : ""
        if choreography == nil { PublicLaunchTimeline.mark("hatch-first-frame") }
        if let after = simulatedReady, after > 1 {
            // A lab boot's stand-in for the station: cache at once, sync and check-in partway through the wait.
            let local = now - running.start
            launchProgress = (1 + (local >= after * 0.45 ? 1 : 0) + (local >= after * 0.85 ? 1 : 0), 3)
        }
        if let after = simulatedReady, now >= running.start + after {
            readyRequested = true
            simulatedReady = nil
        }
        if launchProgress.steps > 0, launchProgress.done > running.progress.stamps.count {
            running.progressed(done: launchProgress.done, steps: launchProgress.steps, at: now)
            event += " stage=\(launchProgress.done)/\(launchProgress.steps)"
        }
        // Log each scan bar pass as it starts, so a run can prove the gaps never repeat.
        let started = rig.director.sweeps.prefix { $0.at <= running.loopTime(at: now) }
        if started.count > sweepsLogged, let pass = started.last, running.phase(at: now) == .waiting {
            sweepsLogged = started.count
            event += String(format: " sweep=%.2fs/%.2f", pass.duration, pass.gain)
            PublicLaunchTimeline.mark(String(format: "sweep %.2fs gain %.2f", pass.duration, pass.gain))
        }
        if readyRequested, running.dataAt == nil {
            running.dataReady(at: now, cached: readyCached)
            event += running.isFast ? " ready fast" : " ready"
            PublicLaunchTimeline.mark(running.isFast ? "hatch-ready-fast" : "hatch-ready")
        }
        if calm, running.readyAt == nil {
            running.ready(at: now)
            event += " calm-open"
            PublicLaunchTimeline.mark("hatch-opening")
        }
        playback = .boot(running)
        if tracing {
            let line = String(format: "%.4f,%.2f,", now - running.start, (gap ?? 0) * 1000)
            trace.append(line + "\(running.phase(at: now)),\(event.trimmingCharacters(in: .whitespaces))")
        }
        return running
    }

    /// What the last traced frame cost the render thread: the wait for a drawable, then the encode.
    mutating func noteDraw(wait: Double, encode: Double) {
        guard tracing, trace.count > 1, case .boot = playback else { return }
        trace[trace.count - 1] += String(format: ",%.2f,%.2f", wait * 1000, encode * 1000)
    }

    static func phase(of frame: VisorFrame) -> HostPhase {
        let pose = frame.pose
        if pose.arrival >= 1 { return .open }
        return pose.arrival > 0 || pose.swing > 0.5 ? .revealing : .closed
    }
}

/// One published window of the render loop's cadence.
nonisolated struct VisorFrameSample: Equatable {
    var fps: Double
    var frameMilliseconds: Double
    var worstMilliseconds: Double
    var gpuMilliseconds: Double?
}

/// Rolling FPS and frame time from the render thread's own timestamps, one sample every quarter second.
nonisolated struct VisorFrameStats {
    private var last: Double?
    private var windowStart = 0.0
    private var frames = 0
    private var worst = 0.0

    mutating func tick(at now: Double) -> VisorFrameSample? {
        defer { last = now }
        guard let last else {
            windowStart = now
            return nil
        }
        let delta = now - last
        // A gap this long is a pause, not a slow frame.
        guard delta < 0.25 else {
            windowStart = now
            frames = 0
            worst = 0
            return nil
        }
        frames += 1
        worst = max(worst, delta)
        let span = now - windowStart
        guard span >= 0.25 else { return nil }
        defer {
            windowStart = now
            frames = 0
            worst = 0
        }
        return VisorFrameSample(fps: Double(frames) / span, frameMilliseconds: span / Double(frames) * 1000,
                                worstMilliseconds: worst * 1000)
    }
}

/// The hatch's state shared between the main thread (commands, the calm heartbeat) and the render thread (the clock,
/// the springs and the encoding). Side effects a frame asks for run outside the lock.
nonisolated final class VisorEngine: Sendable {
    let stage: Mutex<VisorStage>
    let tilt = VisorTilt()
    let haptics = VisorHaptics()
    let gpu = VisorGPUClock()
    private let stats = Mutex(VisorFrameStats())
    private let outlets = Mutex(Outlets())

    private struct Outlets {
        /// Called on the render thread when the host phase changed; hops to the main actor itself.
        var phase: (@Sendable () -> Void)?
        var sample: (@Sendable (VisorFrameSample) -> Void)?
        var traceURL: URL?
    }

    /// What the render thread draws this frame.
    struct Output {
        var frame: VisorFrame
        var finish: VisorFinish
        var texture: VisorTexture
        var light: SIMD2<Double>
        var glare: Double
        var hardware: VisorHardware
        var isStill: Bool
        /// The boot has opened: tear the render thread down after this frame.
        var done: Bool
    }

    init(stage: VisorStage = VisorStage()) {
        self.stage = Mutex(stage)
    }

    func connect(phase: (@Sendable () -> Void)?, sample: (@Sendable (VisorFrameSample) -> Void)?) {
        outlets.withLock {
            $0.phase = phase
            $0.sample = sample
        }
    }

    var traceURL: URL? {
        get { outlets.withLock { $0.traceURL } }
        set { outlets.withLock { $0.traceURL = newValue } }
    }

    var isStill: Bool { stage.withLock { $0.isStill } }

    /// The stage's own host phase, straight from the render side: hit testing trusts this, not a main-actor mirror.
    var hostPhase: VisorStage.HostPhase { stage.withLock { $0.hostPhase } }

    /// The render thread's frame at wall time `wall`: step the stage under the lock, then act on what it asked for.
    func render(at wall: Double) -> Output {
        let (frame, events, finish, texture, glare, hardware, still) = stage.withLock { stage in
            let (frame, events) = stage.render(at: wall)
            return (frame, events, stage.finish, stage.texture, stage.glare, stage.hardware, stage.isStill)
        }
        if !still, var sample = stats.withLock({ $0.tick(at: wall) }) {
            sample.gpuMilliseconds = gpu.drain()
            outlets.withLock { $0.sample }?(sample)
        }
        handle(events)
        return Output(frame: frame, finish: finish, texture: texture, light: still ? .zero : tilt.light(at: wall),
                      glare: glare, hardware: hardware, isStill: still, done: events.done)
    }

    func noteDraw(wait: Double, encode: Double) {
        stage.withLock { $0.noteDraw(wait: wait, encode: encode) }
    }

    /// The main thread's heartbeat, from its own display link.
    func mainBeat(at time: Double, interval: Double) {
        stage.withLock { $0.mainBeat(at: time, interval: interval) }
    }

    func handle(_ events: VisorStage.Events) {
        if events.click { haptics.click() }
        if events.phase != nil { outlets.withLock { $0.phase }?() }
        if let trace = events.trace, let url = traceURL {
            try? Data(trace.joined(separator: "\n").utf8).write(to: url)
        }
    }
}

/// A dedicated render thread with its own run loop, so the hatch keeps its cadence while the main thread lays out
/// the app. A ticker on that run loop (the display link on device) calls `step` once per frame; the step says
/// whether to keep ticking, pause until `wake()`, or tear the thread down.
nonisolated final class VisorRenderThread: NSObject, @unchecked Sendable {
    enum Next {
        case draw, idle, stop
    }

    enum Ticker {
        #if os(iOS)
        /// A `CADisplayLink` asking for 120 Hz, never below 80.
        case display
        #endif
        /// A plain timer, for tests off device.
        case timer(Double)
    }

    typealias Step = @Sendable (_ time: Double, _ interval: Double) -> Next

    private let ticker: Ticker
    private let step: Step
    private let thread = Mutex<Thread?>(nil)
    private let halted = Atomic(false)
    /// The display link or timer. Touched only on the render thread.
    private var source: AnyObject?

    init(ticker: Ticker, step: @escaping Step) {
        self.ticker = ticker
        self.step = step
    }

    var isRunning: Bool { thread.withLock { $0.map { !$0.isFinished } ?? false } }

    /// Starts the thread once; later calls do nothing.
    func start() {
        thread.withLock { current in
            guard current == nil else { return }
            let thread = Thread { [self] in run() }
            thread.name = "Visor render"
            thread.qualityOfService = .userInteractive
            thread.start()
            current = thread
        }
    }

    /// Tears the thread down: the ticker is invalidated on the render thread and its run loop returns.
    func stop() {
        halted.store(true, ordering: .releasing)
        send(#selector(halt))
    }

    /// Resumes a paused ticker, for a lab still that changed.
    func wake() {
        send(#selector(resume))
    }

    private func send(_ selector: Selector) {
        guard let thread = thread.withLock({ $0 }), !thread.isFinished else { return }
        perform(selector, on: thread, with: nil, waitUntilDone: false, modes: [RunLoop.Mode.common.rawValue])
    }

    private func run() {
        install()
        while !halted.load(ordering: .acquiring) {
            autoreleasepool { _ = RunLoop.current.run(mode: .default, before: .distantFuture) }
        }
        invalidate()
    }

    private func install() {
        switch ticker {
        #if os(iOS)
        case .display:
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            link.add(to: .current, forMode: .common)
            source = link
        #endif
        case .timer(let interval):
            let timer = Timer(timeInterval: interval, repeats: true) { [self] _ in
                fire(CACurrentMediaTime(), interval)
            }
            RunLoop.current.add(timer, forMode: .common)
            source = timer
        }
    }

    private func invalidate() {
        #if os(iOS)
        (source as? CADisplayLink)?.invalidate()
        #endif
        (source as? Timer)?.invalidate()
        source = nil
    }

    private func setPaused(_ paused: Bool) {
        #if os(iOS)
        (source as? CADisplayLink)?.isPaused = paused
        #endif
        (source as? Timer)?.fireDate = paused ? .distantFuture : Date()
    }

    private func fire(_ time: Double, _ interval: Double) {
        guard !halted.load(ordering: .acquiring) else { return invalidate() }
        switch step(time, interval) {
        case .draw: break
        case .idle: setPaused(true)
        case .stop:
            halted.store(true, ordering: .releasing)
            invalidate()
        }
    }

    #if os(iOS)
    @objc private func tick(_ link: CADisplayLink) {
        // Animate to the moment the frame will reach the glass.
        fire(link.targetTimestamp, link.targetTimestamp - link.timestamp)
    }
    #endif

    @objc private func halt() { invalidate() }

    @objc private func resume() { setPaused(false) }
}
#endif
