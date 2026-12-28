#if DEBUG || TESTFLIGHT
import Foundation
import Metal
import MetalPerformanceShaders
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
    var readout = SIMD4<Float>.zero

    /// Where the aperture sits on a viewport, in points: its center and the bezel's outer radius.
    static func geometry(for size: CGSize) -> (center: SIMD2<Double>, radius: Double) {
        let width = Double(size.width), height = Double(size.height)
        return (SIMD2(width / 2, height * 0.47), min(width, height * 0.62) * 0.37)
    }

    init(_ frame: VisorFrame, size: CGSize, scale: Double, finish: VisorFinish, texture: VisorTexture = .beadBlasted,
         glare: Double = VisorFinish.defaultGlare, hardware: VisorHardware = .standard, tilt: SIMD2<Double>,
         time: Double) {
        let pose = frame.pose
        let (center, radius) = Self.geometry(for: size)
        let dissolve = VisorSpring.smooth((pose.arrival - 0.3) / 0.62)
        let eyes = frame.eyes
        func shape(_ eye: VisorEye) -> SIMD4<Float> { SIMD4(Float(eye.bow), Float(eye.arc), Float(eye.tilt), Float(eye.comet)) }
        func place(_ eye: VisorEye) -> SIMD4<Float> {
            SIMD4(Float(eye.center.x), Float(eye.center.y), Float(eye.radii.x), Float(eye.radii.y))
        }
        self.frame = SIMD4(Float(center.x), Float(center.y), Float(radius), Float(scale))
        // The squash rides the camera: the whole hatch scales about the aperture.
        camera = SIMD4(Float(pose.zoom * pose.scale), Float(pose.swing), Float(pose.pop), finish == .dark ? 0 : 1)
        power = SIMD4(texture == .fineBrushed ? 1 : 0, Float(pose.focus), Float(frame.level),
                      finish == .dark ? Float(min(max(glare, 0), 1)) : 1)
        light = SIMD4(Float(tilt.x), Float(tilt.y), 0, Float(dissolve))
        eyeL0 = place(eyes.left)
        eyeL1 = shape(eyes.left)
        eyeR0 = place(eyes.right)
        eyeR1 = shape(eyes.right)
        misc = SIMD4(Float(time.truncatingRemainder(dividingBy: 3600)), Float(pose.hatchOpacity),
                     Float(frame.face.sweep), Float(frame.face.sweepGain))
        door = Self.doorBounds(degrees: pose.swing)
        viewport = SIMD4(Float(size.width), Float(size.height), hardware.index, 0)
        let shown = frame.readout
        readout = SIMD4(shown.style.index, Float(shown.steps), Float(shown.lit), Float(shown.alpha))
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

/// The Metal passes: the faceplate bake (only when the viewport, finish, texture or hardware changes), the per-frame hatch, and
/// for the focus pull a half-resolution blur of the hatch laid back over the screen. Built on the main actor, then
/// used only by the render thread.
nonisolated final class VisorRenderCore: @unchecked Sendable {
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let hatch: MTLRenderPipelineState
    private let bake: MTLRenderPipelineState
    private let composite: MTLRenderPipelineState
    private var plate: MTLTexture?
    private var plateKey: PlateKey?
    private var soft: Soft?
    private var kernels: [Int: MPSImageGaussianBlur] = [:]
    /// How long the live hatch's pipelines and blur took to build, in seconds.
    private(set) var compileTime = 0.0

    /// The focus pull's targets, made with the first frame so no texture is allocated mid-swing: the hatch drawn
    /// sharp offscreen, then scaled to half size and blurred there.
    private struct Soft {
        let sharp: MTLTexture
        let small: MTLTexture
        let blurred: MTLTexture
        let scale: MPSImageBilinearScale
    }

    private struct PlateKey: Equatable {
        let width: Int
        let height: Int
        let finish: Float
        let texture: Float
        let hardware: Float
        let radius: Float
    }

    private init(device: MTLDevice, queue: MTLCommandQueue, pipelines: Pipelines) {
        self.device = device
        self.queue = queue
        hatch = pipelines.hatch
        bake = pipelines.bake
        composite = pipelines.composite
    }

    private struct Pipelines {
        let hatch: MTLRenderPipelineState
        let bake: MTLRenderPipelineState
        let composite: MTLRenderPipelineState
    }

    /// Compiles the pipelines on the main actor. Tests and lab snapshots only: the live hatch uses `prewarmed()`.
    @MainActor convenience init?(colorFormat: MTLPixelFormat, device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let setup = Self.setup(colorFormat: colorFormat, device: device, bundle: .module),
              let hatch = try? setup.device.makeRenderPipelineState(descriptor: setup.hatch),
              let bake = try? setup.device.makeRenderPipelineState(descriptor: setup.bake),
              let composite = try? setup.device.makeRenderPipelineState(descriptor: setup.composite) else { return nil }
        self.init(device: setup.device, queue: setup.queue,
                  pipelines: Pipelines(hatch: hatch, bake: bake, composite: composite))
    }

    /// Starts compiling the live hatch's pipelines, once per process, on Metal's compiler threads. The cold launch
    /// calls this as the app body is built, so no launch frame ever waits on a shader compile.
    @MainActor static func prewarm() { _ = live }

    /// The live hatch's core, once Metal has built it.
    static func prewarmed() async -> VisorRenderCore? { await live.value }

    /// Reads the package bundle on the main actor, where SwiftPM's generated `Bundle.module` lives under the
    /// package's default isolation, and compiles off it at once: a task on the main actor would only start once the
    /// app's first layout let go of it.
    @MainActor private static let live: Task<VisorRenderCore?, Never> = {
        let bundle = Bundle.module
        return Task.detached { await build(colorFormat: .bgra8Unorm_srgb, bundle: bundle) }
    }()

    /// Loads the library and compiles the pipelines off the main actor.
    nonisolated private static func build(colorFormat: MTLPixelFormat, bundle: Bundle) async -> VisorRenderCore? {
        let began = CACurrentMediaTime()
        guard let setup = setup(colorFormat: colorFormat, device: MTLCreateSystemDefaultDevice(), bundle: bundle),
              let hatch = try? await setup.device.makeRenderPipelineState(descriptor: setup.hatch),
              let bake = try? await setup.device.makeRenderPipelineState(descriptor: setup.bake),
              let composite = try? await setup.device.makeRenderPipelineState(descriptor: setup.composite) else {
            return nil
        }
        let core = VisorRenderCore(device: setup.device, queue: setup.queue,
                                   pipelines: Pipelines(hatch: hatch, bake: bake, composite: composite))
        core.warmBlur(format: colorFormat)
        core.compileTime = CACurrentMediaTime() - began
        return core
    }

    nonisolated private static func setup(colorFormat: MTLPixelFormat, device: MTLDevice?, bundle: Bundle)
        -> (device: MTLDevice, queue: MTLCommandQueue, hatch: MTLRenderPipelineDescriptor,
            bake: MTLRenderPipelineDescriptor, composite: MTLRenderPipelineDescriptor)? {
        guard let device, let queue = device.makeCommandQueue(),
              let library = try? device.makeDefaultLibrary(bundle: bundle),
              let vertex = library.makeFunction(name: "visorVertex"),
              let fragment = library.makeFunction(name: "visorFragment"),
              let bakeFragment = library.makeFunction(name: "visorBakePlate"),
              let compositeFragment = library.makeFunction(name: "visorComposite") else { return nil }
        func pipeline(_ fragment: MTLFunction, _ format: MTLPixelFormat) -> MTLRenderPipelineDescriptor {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertex
            descriptor.fragmentFunction = fragment
            descriptor.colorAttachments[0].pixelFormat = format
            return descriptor
        }
        return (device, queue, pipeline(fragment, colorFormat), pipeline(bakeFragment, .rgba8Unorm),
                pipeline(compositeFragment, colorFormat))
    }

    /// Whether this GPU runs the focus pull's blur. Without it the hatch only fades.
    var blurs: Bool { MPSSupportsMTLDevice(device) }

    /// Encodes one frame into `target`, cleared first. With a `blur` (a Gaussian sigma in target pixels) of half a
    /// pixel or more, the hatch draws offscreen, blurs at half size and is laid back over `target`: the hardware going
    /// out of focus as the lens racks onto the app.
    func encode(_ uniforms: VisorUniforms, blur: Double, into buffer: MTLCommandBuffer, target: MTLTexture) {
        let width = target.width, height = target.height
        bakePlate(uniforms, width: width, height: height, into: buffer)
        let soft = softTargets(width: width, height: height, format: target.pixelFormat)
        guard blur >= 0.5, let soft else { return draw(uniforms, into: buffer, target: target) }
        draw(uniforms, into: buffer, target: soft.sharp)
        soft.scale.encode(commandBuffer: buffer, sourceTexture: soft.sharp, destinationTexture: soft.small)
        kernel(sigma: blur / 2).encode(commandBuffer: buffer, sourceTexture: soft.small, destinationTexture: soft.blurred)
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: Self.clearing(target)) else { return }
        encoder.label = "Visor hatch, out of focus"
        encoder.setRenderPipelineState(composite)
        var size = SIMD2<Float>(Float(width), Float(height))
        encoder.setFragmentBytes(&size, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
        encoder.setFragmentTexture(soft.blurred, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private static func clearing(_ target: MTLTexture) -> MTLRenderPassDescriptor {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = .store
        return pass
    }

    private func draw(_ uniforms: VisorUniforms, into buffer: MTLCommandBuffer, target: MTLTexture) {
        var uniforms = uniforms
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: Self.clearing(target)) else { return }
        encoder.label = "Visor hatch"
        encoder.setRenderPipelineState(hatch)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<VisorUniforms>.stride, index: 0)
        encoder.setFragmentTexture(plate, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    /// Runs the focus pull once at every strength, so Metal Performance Shaders compiles its kernels behind the launch
    /// ground. On a cold shader cache those compiles landed mid-opening, at up to 140 ms a frame.
    private func warmBlur(format: MTLPixelFormat) {
        guard let soft = makeSoft(width: 64, height: 64, format: format), let buffer = queue.makeCommandBuffer() else { return }
        soft.scale.encode(commandBuffer: buffer, sourceTexture: soft.sharp, destinationTexture: soft.small)
        // Half the blur's radius on a 3× screen, as `encode` asks for it.
        for sigma in stride(from: 1, through: VisorPose.hatchBlurRadius * 3 / 2, by: 1) {
            kernel(sigma: sigma).encode(commandBuffer: buffer, sourceTexture: soft.small, destinationTexture: soft.blurred)
        }
        buffer.commit()
    }

    private func softTargets(width: Int, height: Int, format: MTLPixelFormat) -> Soft? {
        if let soft, soft.sharp.width == width, soft.sharp.height == height, soft.sharp.pixelFormat == format {
            return soft
        }
        soft = makeSoft(width: width, height: height, format: format)
        return soft
    }

    private func makeSoft(width: Int, height: Int, format: MTLPixelFormat) -> Soft? {
        guard blurs else { return nil }
        func texture(_ format: MTLPixelFormat, _ width: Int, _ height: Int, _ usage: MTLTextureUsage) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height,
                                                                      mipmapped: false)
            descriptor.usage = usage
            descriptor.storageMode = .private
            return device.makeTexture(descriptor: descriptor)
        }
        let halfWidth = max(width / 2, 1), halfHeight = max(height / 2, 1)
        guard let sharp = texture(format, width, height, [.renderTarget, .shaderRead]),
              let small = texture(.rgba16Float, halfWidth, halfHeight, [.shaderRead, .shaderWrite]),
              let blurred = texture(.rgba16Float, halfWidth, halfHeight, [.shaderRead, .shaderWrite]) else { return nil }
        return Soft(sharp: sharp, small: small, blurred: blurred, scale: MPSImageBilinearScale(device: device))
    }

    /// One Gaussian per whole pixel of sigma at half size, made once.
    private func kernel(sigma: Double) -> MPSImageGaussianBlur {
        let step = max(Int(sigma.rounded()), 1)
        if let kernel = kernels[step] { return kernel }
        let kernel = MPSImageGaussianBlur(device: device, sigma: Float(step))
        kernel.edgeMode = .clamp
        kernels[step] = kernel
        return kernel
    }

    /// Bakes the faceplate when the viewport, finish, texture or hardware changed.
    private func bakePlate(_ uniforms: VisorUniforms, width: Int, height: Int, into buffer: MTLCommandBuffer) {
        var uniforms = uniforms
        let key = PlateKey(width: width, height: height, finish: uniforms.camera.w, texture: uniforms.power.x,
                           hardware: uniforms.viewport.z, radius: uniforms.frame.z)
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
    }

    /// Renders one frame offscreen and returns its premultiplied BGRA bytes (sRGB encoded), row by row. `blur` is the
    /// hatch's focus-pull sigma in pixels.
    func snapshot(_ uniforms: VisorUniforms, blur: Double = 0, width: Int, height: Int) -> [UInt8]? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: width,
                                                                  height: height, mipmapped: false)
        descriptor.usage = [.renderTarget]
        descriptor.storageMode = .private
        let bytesPerRow = width * 4
        guard let target = device.makeTexture(descriptor: descriptor),
              let readback = device.makeBuffer(length: bytesPerRow * height, options: .storageModeShared),
              let buffer = queue.makeCommandBuffer() else { return nil }
        encode(uniforms, blur: blur, into: buffer, target: target)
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
    /// Frames drawn so far. Render thread only.
    private var drawn = 0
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
    @MainActor func start() {
        guard loop?.isRunning != true else { return }
        let loop = VisorRenderThread(ticker: .display) { [weak self] time, _ in self?.step(at: time) ?? .stop }
        self.loop = loop
        engine.tilt.start()
        loop.start()
        VisorRenderCore.prewarm()
        Task { @MainActor [weak self] in
            guard let core = await VisorRenderCore.prewarmed(), let self else { return }
            engine.stage.withLock { $0.compileTime = core.compileTime }
            self.core.withLock { $0 = core }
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
        let began = CACurrentMediaTime()
        var waited = 0.0
        let output = target.withLock { target -> VisorEngine.Output? in
            guard target.points.width > 0 else { return nil }
            let drawable = layer.nextDrawable()
            waited = CACurrentMediaTime() - began
            guard let drawable, let buffer = core.queue.makeCommandBuffer() else { return nil }
            // Step the stage only with a drawable in hand, so no beat of the boot plays unseen.
            let output = engine.render(at: time)
            let uniforms = VisorUniforms(output.frame, size: target.points, scale: target.scale, finish: output.finish,
                                         texture: output.texture, glare: output.glare, hardware: output.hardware,
                                         tilt: output.light, time: time)
            let blur = output.frame.pose.hatchBlur * VisorPose.hatchBlurRadius * target.scale
            core.encode(uniforms, blur: blur, into: buffer, target: drawable.texture)
            let gpu = engine.gpu
            buffer.addCompletedHandler { buffer in
                let milliseconds = (buffer.gpuEndTime - buffer.gpuStartTime) * 1000
                if milliseconds > 0 { gpu.record(milliseconds: milliseconds) }
            }
            buffer.present(drawable)
            buffer.commit()
            // A committed frame isn't on the glass yet, and clearing the ground early shows the app for a frame. One
            // drawable more than the layer holds means an earlier one has been shown and handed back.
            drawn += 1
            if output.isStill || drawn == layer.maximumDrawableCount + 1 { onLanded() }
            return output
        }
        guard let output else { return .draw }
        engine.noteDraw(wait: waited, encode: CACurrentMediaTime() - began - waited)
        return output.done ? .stop : output.isStill ? .idle : .draw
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

/// The app out of focus behind the open door: one system blur, its strength scrubbed each main-thread frame from the
/// hatch's own lens, so no SwiftUI blur re-renders the live screen per frame and the app racks sharp in step with the
/// hardware going soft.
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

    /// The app at the lens's `focus`: 0 fully soft, 1 sharp. The blur falls with the square of the remaining
    /// distance, so the app's shapes resolve steadily through the rack instead of all at its end.
    func show(focus: Double) {
        let remaining = 1 - min(max(focus, 0), 1)
        let fraction = remaining * remaining * Self.peak
        if animator == nil {
            isHidden = false
            let animator = UIViewPropertyAnimator(duration: 1, curve: .linear) { [unowned self] in
                effect = Self.frost
            }
            animator.pausesOnCompletion = true
            self.animator = animator
        }
        animator?.fractionComplete = fraction
    }

    func reset() {
        animator?.stopAnimation(true)
        animator = nil
        effect = nil
        isHidden = true
    }
}

/// The hatch over the app: the frosted veil, the Metal surface on top, and the main-thread heartbeat that proves the
/// app calm before the door may open. It takes every touch while the hatch is up (a finger on the visor pokes the
/// eyes) and none once the stage has opened, whatever SwiftUI still has on screen.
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
            Task { @MainActor in
                surface?.backgroundColor = .clear
                controller.engine.stage.withLock { $0.isGrounded = false }
            }
        }
        super.init(frame: .zero)
        backgroundColor = .clear
        // The launch screen's ground until the first hatch frame lands, so nothing behind the hatch shows early.
        surface.backgroundColor = UIColor(PublicColor.ground)
        controller.engine.stage.withLock { $0.isGrounded = true }
        surface.isUserInteractionEnabled = false
        addSubview(veil)
        addSubview(surface)
        isAccessibilityElement = true
        accessibilityIdentifier = "visor.hatch"
        accessibilityLabel = "Visor hatch"
        controller.view = self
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
            apply(phase: controller.hostPhase)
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

    // MARK: Touch

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        controller.engine.hostPhase != .open && super.point(inside: point, with: event)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { poke(touches, began: true) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { poke(touches, began: false) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { controller.release() }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { controller.release() }

    /// A finger anywhere on the hatch: the eyes blink at it, perk up and follow it.
    private func poke(_ touches: Set<UITouch>, began: Bool) {
        guard let location = touches.first?.location(in: self) else { return }
        let (center, radius) = VisorUniforms.geometry(for: bounds.size)
        let offset = (SIMD2(Double(location.x), Double(location.y)) - center) / (radius * 1.1)
        controller.poke(at: pointwiseMin(pointwiseMax(offset, SIMD2(-1, -1)), SIMD2(1, 1)), began: began)
    }

    /// For the cold-launch UI tests: the stage's host phase, when the boot drew its first frame, which opening it
    /// chose, the progress readout on screen (stages lit of stages), and when the opening started, in seconds since
    /// 1970. `unlock` stays last.
    override var accessibilityValue: String? {
        get {
            let (opening, boot, shown) = controller.engine.stage.withLock { ($0.openingWall, $0.bootWall, $0.lastFrame.readout) }
            let readout = shown.alpha > 0.5 ? String(format: "%.0f/%d", shown.lit.rounded(.down), shown.steps) : "-"
            func epoch(_ wall: Double) -> String {
                String(format: "%.3f", Date().timeIntervalSince1970 - (CACurrentMediaTime() - wall))
            }
            let kind = boot?.kind.map { "\($0)" } ?? "-"
            return "\(controller.engine.hostPhase);first=\(boot.map { epoch($0.first) } ?? "-");kind=\(kind)"
                + ";readout=\(readout);unlock=\(opening.map(epoch) ?? "-")"
        }
        set {}
    }

    // MARK: Phase

    /// SwiftUI bumped the revision: a lab still changed. Redraws it and re-applies the current phase.
    func apply(revision: Int) {
        guard revision != self.revision else { return }
        self.revision = revision
        renderer.redraw()
        apply(phase: controller.hostPhase, restill: true)
    }

    /// The stage's host phase changed. The controller calls this straight from the render thread's event, so the
    /// veil arms on the frame the door starts to swing, with no SwiftUI update in between. From there the heartbeat
    /// keeps it on the hatch's lens.
    func apply(phase: VisorStage.HostPhase, restill: Bool = false) {
        let previous = self.phase
        self.phase = phase
        guard phase == .revealing else { return veil.reset() }
        if restill || previous != phase { follow() }
    }

    /// The veil tracks the lens of the frame on screen. The reduce-motion crossfade never frosts the app.
    private func follow() {
        let pose = controller.lastFrame.pose
        if pose.fade < 1 { veil.reset() } else { veil.show(focus: pose.focus) }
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
        if phase == .revealing { follow() }
    }
}

/// Hosts the hatch in SwiftUI. Everything per frame happens on the hatch's own render thread, and every phase change
/// reaches the view straight from the controller.
struct VisorMetalView: UIViewRepresentable {
    let controller: VisorHatchController
    /// Bumped to redraw a still frame after the lab changes it.
    var revision = 0

    func makeUIView(context: Context) -> VisorHatchView { VisorHatchView(controller: controller) }

    func updateUIView(_ view: VisorHatchView, context: Context) {
        view.apply(revision: revision)
    }

    static func dismantleUIView(_ view: VisorHatchView, coordinator: ()) {
        view.teardown()
    }
}
#endif
#endif
