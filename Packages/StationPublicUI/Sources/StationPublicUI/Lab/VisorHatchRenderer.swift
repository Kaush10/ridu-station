#if DEBUG || TESTFLIGHT
import Foundation
import Metal
import Observation
import QuartzCore
import StationDesignKit
import Synchronization
#if os(iOS)
import CoreHaptics
import CoreMotion
import SwiftUI
#endif

/// The shader's per-frame inputs. Layout matches `VisorUniforms` in VisorHatch.metal: twelve float4s.
nonisolated struct VisorUniforms {
    var frame: SIMD4<Float>
    var camera: SIMD4<Float>
    var power: SIMD4<Float>
    var light: SIMD4<Float>
    var eyeL0: SIMD4<Float>
    var eyeL1: SIMD4<Float>
    var eyeR0: SIMD4<Float>
    var eyeR1: SIMD4<Float>
    var misc: SIMD4<Float>
    var door: SIMD4<Float>
    var viewport: SIMD4<Float>
    var reserved = SIMD4<Float>.zero

    /// Where the aperture sits on a viewport, in points: its center and the bezel's outer radius.
    static func geometry(for size: CGSize) -> (center: SIMD2<Double>, radius: Double) {
        let width = Double(size.width), height = Double(size.height)
        return (SIMD2(width / 2, height * 0.47), min(width, height * 0.62) * 0.37)
    }

    init(_ frame: VisorFrame, size: CGSize, scale: Double, finish: VisorFinish, texture: VisorTexture = .beadBlasted,
         tilt: SIMD2<Double>, time: Double) {
        let pose = frame.pose
        let (center, radius) = Self.geometry(for: size)
        let arrival = pose.arrival
        let dissolve = VisorSpring.smooth((arrival - 0.3) / 0.62)
        let alpha = pose.fade * (1 - VisorSpring.smooth((arrival - 0.86) / 0.14))
        let eyes = frame.eyes
        func shape(_ eye: VisorEye) -> SIMD4<Float> { SIMD4(Float(eye.bow), Float(eye.arc), Float(eye.tilt), Float(eye.comet)) }
        func place(_ eye: VisorEye) -> SIMD4<Float> {
            SIMD4(Float(eye.center.x), Float(eye.center.y), Float(eye.radii.x), Float(eye.radii.y))
        }
        self.frame = SIMD4(Float(center.x), Float(center.y), Float(radius), Float(scale))
        camera = SIMD4(Float(pose.zoom), Float(pose.swing), Float(pose.pop), finish == .dark ? 0 : 1)
        power = SIMD4(texture == .fineBrushed ? 1 : 0, Float(pose.focus), Float(frame.level), 0)
        light = SIMD4(Float(tilt.x), Float(tilt.y), 0, Float(dissolve))
        eyeL0 = place(eyes.left)
        eyeL1 = shape(eyes.left)
        eyeR0 = place(eyes.right)
        eyeR1 = shape(eyes.right)
        misc = SIMD4(Float(time.truncatingRemainder(dividingBy: 3600)), Float(alpha), Float(frame.face.sweep), 0)
        door = Self.doorBounds(degrees: pose.swing)
        viewport = SIMD4(Float(size.width), Float(size.height), 0, 0)
    }

    /// The door's screen footprint in object space, from its eight box corners through the camera.
    /// The shader traces the door only inside it.
    static func doorBounds(degrees: Double) -> SIMD4<Float> {
        let angle = degrees * .pi / 180
        let glass = 0.865, half = 0.025, eye = 6.0
        let axisX = SIMD3(cos(angle), 0, sin(angle))
        let normal = SIMD3(-sin(angle), 0, cos(angle))
        let center = SIMD3(-glass, 0, -half) + axisX * glass
        var low = SIMD2(Double.infinity, .infinity), high = -low
        let corners = [-1.0, 1].flatMap { x in [-1.0, 1].flatMap { y in [-1.0, 1].map { z in SIMD3(x, y, z) } } }
        for corner in corners {
            let p = center + axisX * (glass * corner.x) + SIMD3(0, glass * corner.y, 0) + normal * (half * corner.z)
            let q = SIMD2(p.x, p.y) * (eye / max(eye - p.z, 0.1))
            low = pointwiseMin(low, q)
            high = pointwiseMax(high, q)
        }
        return SIMD4(Float(low.x - 0.01), Float(low.y - 0.01), Float(high.x + 0.01), Float(high.y + 0.01))
    }
}

/// The two Metal passes: the faceplate bake (only when the viewport, finish or texture changes) and the per-frame
/// hatch. Built on the main actor, then used only by the render thread.
nonisolated final class VisorRenderCore: @unchecked Sendable {
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let hatch: MTLRenderPipelineState
    private let bake: MTLRenderPipelineState
    private var plate: MTLTexture?
    private var plateKey: PlateKey?

    private struct PlateKey: Equatable {
        let width: Int
        let height: Int
        let finish: Float
        let texture: Float
        let radius: Float
    }

    private init(device: MTLDevice, queue: MTLCommandQueue, hatch: MTLRenderPipelineState, bake: MTLRenderPipelineState) {
        self.device = device
        self.queue = queue
        self.hatch = hatch
        self.bake = bake
    }

    /// Compiles the pipelines on this thread. Tests and lab snapshots only: the live hatch uses `prewarmed()`.
    convenience init?(colorFormat: MTLPixelFormat, device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let setup = Self.setup(colorFormat: colorFormat, device: device),
              let hatch = try? setup.device.makeRenderPipelineState(descriptor: setup.hatch),
              let bake = try? setup.device.makeRenderPipelineState(descriptor: setup.bake) else { return nil }
        self.init(device: setup.device, queue: setup.queue, hatch: hatch, bake: bake)
    }

    /// Starts compiling the live hatch's pipelines, once per process, on Metal's compiler threads. The cold launch
    /// calls this as the app body is built, so no launch frame ever waits on a shader compile.
    static func prewarm() { _ = live }

    /// The live hatch's core, once Metal has built it.
    static func prewarmed() async -> VisorRenderCore? { await live.value }

    private static let live = Task { @MainActor () -> VisorRenderCore? in
        guard let built = await build(colorFormat: .bgra8Unorm_srgb) else { return nil }
        return VisorRenderCore(device: built.device, queue: built.queue, hatch: built.hatch, bake: built.bake)
    }

    /// Loads the library and compiles both pipelines off the main actor.
    nonisolated private static func build(colorFormat: MTLPixelFormat) async
        -> (device: MTLDevice, queue: MTLCommandQueue, hatch: MTLRenderPipelineState, bake: MTLRenderPipelineState)? {
        guard let setup = setup(colorFormat: colorFormat, device: MTLCreateSystemDefaultDevice()),
              let hatch = try? await setup.device.makeRenderPipelineState(descriptor: setup.hatch),
              let bake = try? await setup.device.makeRenderPipelineState(descriptor: setup.bake) else { return nil }
        return (setup.device, setup.queue, hatch, bake)
    }

    nonisolated private static func setup(colorFormat: MTLPixelFormat, device: MTLDevice?)
        -> (device: MTLDevice, queue: MTLCommandQueue, hatch: MTLRenderPipelineDescriptor, bake: MTLRenderPipelineDescriptor)? {
        guard let device, let queue = device.makeCommandQueue(),
              let library = try? device.makeDefaultLibrary(bundle: .module),
              let vertex = library.makeFunction(name: "visorVertex"),
              let fragment = library.makeFunction(name: "visorFragment"),
              let bakeFragment = library.makeFunction(name: "visorBakePlate") else { return nil }
        let hatch = MTLRenderPipelineDescriptor()
        hatch.vertexFunction = vertex
        hatch.fragmentFunction = fragment
        hatch.colorAttachments[0].pixelFormat = colorFormat
        let bake = MTLRenderPipelineDescriptor()
        bake.vertexFunction = vertex
        bake.fragmentFunction = bakeFragment
        bake.colorAttachments[0].pixelFormat = .rgba8Unorm
        return (device, queue, hatch, bake)
    }

    /// Encodes one frame into `pass`, baking the faceplate first when the viewport or finish changed.
    func encode(_ uniforms: VisorUniforms, width: Int, height: Int, into buffer: MTLCommandBuffer,
                pass: MTLRenderPassDescriptor) {
        var uniforms = uniforms
        let key = PlateKey(width: width, height: height, finish: uniforms.camera.w, texture: uniforms.power.x,
                           radius: uniforms.frame.z)
        if key != plateKey || plate == nil {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width,
                                                                      height: height, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .private
            guard let texture = device.makeTexture(descriptor: descriptor) else { return }
            let bakePass = MTLRenderPassDescriptor()
            bakePass.colorAttachments[0].texture = texture
            bakePass.colorAttachments[0].loadAction = .dontCare
            bakePass.colorAttachments[0].storeAction = .store
            guard let encoder = buffer.makeRenderCommandEncoder(descriptor: bakePass) else { return }
            encoder.label = "Visor faceplate bake"
            encoder.setRenderPipelineState(bake)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<VisorUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            plate = texture
            plateKey = key
        }
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.label = "Visor hatch"
        encoder.setRenderPipelineState(hatch)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<VisorUniforms>.stride, index: 0)
        encoder.setFragmentTexture(plate, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    /// Renders one frame offscreen and returns its premultiplied BGRA bytes (sRGB encoded), row by row.
    func snapshot(_ uniforms: VisorUniforms, width: Int, height: Int) -> [UInt8]? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: width,
                                                                  height: height, mipmapped: false)
        descriptor.usage = [.renderTarget]
        descriptor.storageMode = .private
        let bytesPerRow = width * 4
        guard let target = device.makeTexture(descriptor: descriptor),
              let readback = device.makeBuffer(length: bytesPerRow * height, options: .storageModeShared),
              let buffer = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = .store
        encode(uniforms, width: width, height: height, into: buffer, pass: pass)
        guard let blit = buffer.makeBlitCommandEncoder() else { return nil }
        blit.copy(from: target, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: width, height: height, depth: 1), to: readback, destinationOffset: 0,
                  destinationBytesPerRow: bytesPerRow, destinationBytesPerImage: bytesPerRow * height)
        blit.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        guard buffer.status == .completed else { return nil }
        return Array(UnsafeBufferPointer(start: readback.contents().assumingMemoryBound(to: UInt8.self),
                                         count: bytesPerRow * height))
    }
}

/// GPU time per frame, written from Metal's completion thread and drained by the meter.
nonisolated final class VisorGPUClock: Sendable {
    private let samples = Mutex((sum: 0.0, count: 0))

    func record(milliseconds: Double) {
        samples.withLock { $0.sum += milliseconds; $0.count += 1 }
    }

    func drain() -> Double? {
        samples.withLock { state in
            defer { state = (0, 0) }
            return state.count > 0 ? state.sum / Double(state.count) : nil
        }
    }
}

/// The render loop's cadence for SwiftUI, published four times a second from the render thread's samples.
@Observable final class VisorFrameMeter {
    private(set) var fps = 0.0
    private(set) var frameMilliseconds = 0.0
    private(set) var worstMilliseconds = 0.0
    private(set) var gpuMilliseconds: Double?

    /// Lab `-visorPerfLog`: receives every published sample.
    @ObservationIgnored var onSample: ((VisorFrameSample) -> Void)?

    func publish(_ sample: VisorFrameSample) {
        fps = sample.fps
        frameMilliseconds = sample.frameMilliseconds
        worstMilliseconds = sample.worstMilliseconds
        gpuMilliseconds = sample.gpuMilliseconds ?? gpuMilliseconds
        onSample?(sample)
    }
}

/// The light sweep: device tilt on hardware, read by the render thread itself; a slow studio drift on Simulator.
nonisolated final class VisorTilt: Sendable {
    private let state = Mutex(State())

    private struct State {
        var smoothed = OLEDChromaTilt.rest
        var hasHardware = false
        #if os(iOS)
        let manager = CMMotionManager()
        #endif
    }

    func start() {
        #if os(iOS)
        state.withLock { state in
            guard state.manager.isDeviceMotionAvailable, !state.manager.isDeviceMotionActive else { return }
            state.hasHardware = true
            state.manager.deviceMotionUpdateInterval = 1.0 / 60.0
            // No handler and no queue: the render thread pulls the latest attitude, so motion never touches SwiftUI.
            state.manager.startDeviceMotionUpdates()
        }
        #endif
    }

    func stop() {
        state.withLock { state in
            #if os(iOS)
            state.manager.stopDeviceMotionUpdates()
            #endif
            state.hasHardware = false
        }
    }

    func light(at now: Double) -> SIMD2<Double> {
        state.withLock { state in
            #if os(iOS)
            if state.hasHardware, let attitude = state.manager.deviceMotion?.attitude {
                state.smoothed = state.smoothed.smoothed(toward: .fromRadians(roll: attitude.roll,
                                                                              pitch: attitude.pitch - 0.6))
            }
            #endif
            let source = state.hasHardware ? state.smoothed : .idleDrift(phase: now * 0.05)
            return SIMD2(source.roll, source.pitch) / OLEDChromaTilt.maxAngle * 0.6
        }
    }
}

/// The clip's haptic double-click: the press snick, then the pop landing. Safe from the render thread.
nonisolated final class VisorHaptics: Sendable {
    #if os(iOS)
    private let engine = Mutex<CHHapticEngine?>(nil)

    /// Starts the engine ahead of the snick so the first tap lands on time.
    func prepare() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        engine.withLock { engine in
            do {
                if engine == nil {
                    let made = try CHHapticEngine()
                    made.isAutoShutdownEnabled = true
                    engine = made
                }
                try engine?.start()
            } catch {
                engine = nil
            }
        }
    }

    func click() {
        prepare()
        engine.withLock { engine in
            guard let player = engine else { return }
            func tap(_ at: Double, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
                CHHapticEvent(eventType: .hapticTransient, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
                ], relativeTime: at)
            }
            do {
                let pattern = try CHHapticPattern(events: [tap(0, 0.7, 0.9), tap(0.075, 1, 1)], parameters: [])
                try player.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
            } catch {
                engine = nil
            }
        }
    }
    #else
    func prepare() {}
    func click() {}
    #endif
}

#if os(iOS)
/// Encodes the hatch on the render thread into a `CAMetalLayer`. The main thread only resizes it and starts or stops
/// the thread; it never waits on a frame.
nonisolated final class VisorMetalRenderer: @unchecked Sendable {
    let engine: VisorEngine
    private let layer: CAMetalLayer
    private let target = Mutex(Target())
    private let core = Mutex<VisorRenderCore?>(nil)
    private let stillDirty = Atomic(true)
    private let landed = Atomic(false)
    private let onLanded: @Sendable () -> Void
    /// Main thread only.
    private var loop: VisorRenderThread?

    private struct Target {
        var points = CGSize.zero
        var scale = 1.0
    }

    init(engine: VisorEngine, layer: CAMetalLayer, onLanded: @escaping @Sendable () -> Void) {
        self.engine = engine
        self.layer = layer
        self.onLanded = onLanded
    }

    var isRunning: Bool { loop?.isRunning ?? false }

    /// Starts the render thread. Until Metal has built the pipelines, the view's ground stands in.
    func start() {
        guard loop?.isRunning != true else { return }
        let loop = VisorRenderThread(ticker: .display) { [weak self] time, _ in self?.step(at: time) ?? .stop }
        self.loop = loop
        engine.tilt.start()
        loop.start()
        VisorRenderCore.prewarm()
        Task { @MainActor [weak self] in
            let core = await VisorRenderCore.prewarmed()
            self?.core.withLock { $0 = core }
        }
    }

    func stop() {
        loop?.stop()
        loop = nil
        engine.tilt.stop()
    }

    /// A lab still changed: draw it once more.
    func redraw() {
        stillDirty.store(true, ordering: .releasing)
        loop?.wake()
    }

    func resize(points: CGSize, scale: Double) {
        target.withLock { target in
            target.points = points
            target.scale = scale
            layer.drawableSize = CGSize(width: points.width * scale, height: points.height * scale)
        }
    }

    private func step(at time: Double) -> VisorRenderThread.Next {
        guard let core = core.withLock({ $0 }) else { return .draw }
        if engine.isStill, !stillDirty.exchange(false, ordering: .acquiringAndReleasing) { return .idle }
        let output = engine.render(at: time)
        let next: VisorRenderThread.Next = output.done ? .stop : output.isStill ? .idle : .draw
        let began = CACurrentMediaTime()
        var waited = 0.0
        let drew = target.withLock { target -> Bool in
            guard target.points.width > 0 else { return false }
            let drawable = layer.nextDrawable()
            waited = CACurrentMediaTime() - began
            guard let drawable, let buffer = core.queue.makeCommandBuffer() else { return false }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = drawable.texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            pass.colorAttachments[0].storeAction = .store
            let uniforms = VisorUniforms(output.frame, size: target.points, scale: target.scale, finish: output.finish,
                                         texture: output.texture, tilt: output.light, time: time)
            core.encode(uniforms, width: drawable.texture.width, height: drawable.texture.height, into: buffer,
                        pass: pass)
            let gpu = engine.gpu
            buffer.addCompletedHandler { buffer in
                let milliseconds = (buffer.gpuEndTime - buffer.gpuStartTime) * 1000
                if milliseconds > 0 { gpu.record(milliseconds: milliseconds) }
            }
            buffer.present(drawable)
            buffer.commit()
            return true
        }
        engine.noteDraw(wait: waited, encode: CACurrentMediaTime() - began - waited)
        if drew, !landed.exchange(true, ordering: .acquiringAndReleasing) { onLanded() }
        return next
    }
}

/// The view whose layer is the hatch's `CAMetalLayer`.
final class VisorMetalSurface: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    var metalLayer: CAMetalLayer {
        guard let layer = layer as? CAMetalLayer else { preconditionFailure("layerClass is CAMetalLayer") }
        return layer
    }
}

/// The app out of focus behind the open door: the system blur at full strength, racked to sharp by Core Animation as
/// the camera lands, so no SwiftUI blur re-renders the live screen per frame.
final class VisorVeil: UIVisualEffectView {
    /// The plain dark blur, not a material: a material's grey tint lifts the app's blacks into a milky sheet, where an
    /// out-of-focus lens keeps them dark.
    private static let frost = UIBlurEffect(style: .dark)
    /// How far into the blur the veil goes at its strongest: deep out of focus, the app's shapes still faintly there.
    static let peak = 0.8
    private var animator: UIViewPropertyAnimator?

    init() {
        super.init(effect: nil)
        isUserInteractionEnabled = false
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    var isShowing: Bool { !isHidden }

    /// A still frame: the veil at `blur`, 0 clear to 1 at its peak.
    func hold(blur: Double) {
        prepare(fraction: min(max(blur, 0), 1) * Self.peak, duration: 1)
    }

    /// Live: at its peak now, racking to sharp after `delay` over `duration`, fast first then settling, like a lens.
    func clear(after delay: Double, over duration: Double) {
        prepare(fraction: Self.peak, duration: duration / Self.peak)
        let animator = animator
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, let animator, self.animator === animator else { return }
            animator.isReversed = true
            animator.continueAnimation(withTimingParameters: nil, durationFactor: 1)
        }
    }

    func reset() {
        animator?.stopAnimation(true)
        animator = nil
        effect = nil
        isHidden = true
    }

    private func prepare(fraction: Double, duration: Double) {
        reset()
        isHidden = false
        let animator = UIViewPropertyAnimator(duration: duration, curve: .easeIn) { [unowned self] in
            effect = Self.frost
        }
        animator.pausesOnCompletion = true
        animator.fractionComplete = fraction
        self.animator = animator
    }
}

/// The hatch over the app: the frosted veil, the Metal surface on top, and the main-thread heartbeat that proves the
/// app calm before the door may open.
final class VisorHatchView: UIView {
    let surface = VisorMetalSurface()
    let veil = VisorVeil()
    let renderer: VisorMetalRenderer
    private let controller: VisorHatchController
    private var heartbeat: CADisplayLink?
    private var phase = VisorStage.HostPhase.closed
    private var revision = -1

    init(controller: VisorHatchController) {
        self.controller = controller
        let layer = surface.metalLayer
        layer.device = MTLCreateSystemDefaultDevice()
        layer.pixelFormat = .bgra8Unorm_srgb
        layer.framebufferOnly = true
        layer.isOpaque = false
        layer.presentsWithTransaction = false
        layer.maximumDrawableCount = 3
        // Never block the render thread for good: a missing drawable skips one frame.
        layer.allowsNextDrawableTimeout = true
        renderer = VisorMetalRenderer(engine: controller.engine, layer: layer) { [weak surface] in
            Task { @MainActor in surface?.backgroundColor = .clear }
        }
        super.init(frame: .zero)
        backgroundColor = .clear
        // The launch screen's ground until the first hatch frame lands, so nothing behind the hatch shows early.
        surface.backgroundColor = UIColor(PublicColor.ground)
        addSubview(veil)
        addSubview(surface)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        veil.frame = bounds
        surface.frame = bounds
        renderer.resize(points: bounds.size, scale: Double(window?.screen.scale ?? traitCollection.displayScale))
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            renderer.start()
            startHeartbeat()
        } else {
            teardown()
        }
    }

    /// Stops the render thread and the heartbeat: the hatch costs nothing once it is gone.
    func teardown() {
        renderer.stop()
        heartbeat?.invalidate()
        heartbeat = nil
        veil.reset()
    }

    func apply(phase: VisorStage.HostPhase, revision: Int) {
        defer {
            self.phase = phase
            self.revision = revision
        }
        if revision != self.revision { renderer.redraw() }
        guard phase == .revealing else { return veil.reset() }
        if controller.isStill {
            veil.hold(blur: 1 - controller.lastFrame.pose.focus)
        } else if self.phase != .revealing || !veil.isShowing {
            if let plan = controller.veilPlan {
                veil.clear(after: plan.delay, over: plan.duration)
            } else {
                veil.hold(blur: 1 - controller.lastFrame.pose.focus)
            }
        }
    }

    private func startHeartbeat() {
        guard heartbeat == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(beat(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        heartbeat = link
    }

    @objc private func beat(_ link: CADisplayLink) {
        controller.mainBeat(at: link.timestamp, interval: link.targetTimestamp - link.timestamp)
    }
}

/// Hosts the hatch in SwiftUI. Everything per frame happens on the hatch's own render thread.
struct VisorMetalView: UIViewRepresentable {
    let controller: VisorHatchController
    var phase = VisorStage.HostPhase.closed
    /// Bumped to redraw a still frame after the lab changes it.
    var revision = 0

    func makeUIView(context: Context) -> VisorHatchView { VisorHatchView(controller: controller) }

    func updateUIView(_ view: VisorHatchView, context: Context) {
        view.apply(phase: phase, revision: revision)
    }

    static func dismantleUIView(_ view: VisorHatchView, coordinator: ()) {
        view.teardown()
    }
}
#endif
#endif
