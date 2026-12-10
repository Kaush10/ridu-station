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
import MetalKit
import SwiftUI
#endif

/// The shader's per-frame inputs. Layout matches `VisorUniforms` in VisorHatch.metal: twelve float4s.
struct VisorUniforms {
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

    init(_ frame: VisorFrame, size: CGSize, scale: Double, finish: VisorFinish, tilt: SIMD2<Double>, time: Double) {
        let pose = frame.pose
        let (center, radius) = Self.geometry(for: size)
        let arrival = pose.arrival
        let dissolve = VisorCharacterRig.smooth((arrival - 0.3) / 0.62)
        let alpha = pose.fade * (1 - VisorCharacterRig.smooth((arrival - 0.86) / 0.14))
        let eyes = frame.eyes
        func shape(_ eye: VisorEye) -> SIMD4<Float> { SIMD4(Float(eye.bow), Float(eye.arc), Float(eye.tilt), Float(eye.comet)) }
        func place(_ eye: VisorEye) -> SIMD4<Float> {
            SIMD4(Float(eye.center.x), Float(eye.center.y), Float(eye.radii.x), Float(eye.radii.y))
        }
        self.frame = SIMD4(Float(center.x), Float(center.y), Float(radius), Float(scale))
        camera = SIMD4(Float(pose.zoom), Float(pose.swing), Float(pose.pop), finish == .dark ? 0 : 1)
        power = SIMD4(Float(pose.ignite), Float(pose.expand), Float(frame.level), Float(pose.perk))
        light = SIMD4(Float(tilt.x), Float(tilt.y), Float(frame.amber), Float(dissolve))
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

/// The two Metal passes: the faceplate bake (only when the viewport or finish changes) and the per-frame hatch.
final class VisorRenderCore {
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
        let key = PlateKey(width: width, height: height, finish: uniforms.camera.w, radius: uniforms.frame.z)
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

/// Rolling FPS and frame time from the draw loop's own timestamps, published to SwiftUI at 4 Hz.
@Observable final class VisorFrameMeter {
    private(set) var fps = 0.0
    private(set) var frameMilliseconds = 0.0
    private(set) var worstMilliseconds = 0.0
    private(set) var gpuMilliseconds: Double?

    @ObservationIgnored let gpu = VisorGPUClock()
    /// Lab `-visorPerfLog`: receives every published sample.
    @ObservationIgnored var onSample: ((_ fps: Double, _ frame: Double, _ worst: Double, _ gpu: Double?) -> Void)?
    @ObservationIgnored private var last: Double?
    @ObservationIgnored private var windowStart = 0.0
    @ObservationIgnored private var frames = 0
    @ObservationIgnored private var worst = 0.0

    func tick(at now: Double) {
        defer { last = now }
        guard let last else {
            windowStart = now
            return
        }
        let delta = now - last
        // A gap this long is a pause, not a slow frame.
        guard delta < 0.25 else {
            windowStart = now
            frames = 0
            worst = 0
            return
        }
        frames += 1
        worst = max(worst, delta)
        let span = now - windowStart
        guard span >= 0.25 else { return }
        fps = Double(frames) / span
        frameMilliseconds = span / Double(frames) * 1000
        worstMilliseconds = worst * 1000
        gpuMilliseconds = gpu.drain() ?? gpuMilliseconds
        onSample?(fps, frameMilliseconds, worstMilliseconds, gpuMilliseconds)
        windowStart = now
        frames = 0
        worst = 0
    }
}

/// The light sweep: device tilt on hardware, read by the draw loop itself; a slow studio drift on Simulator.
final class VisorTilt {
    private var smoothed = OLEDChromaTilt.rest
    private var hasHardware = false
    #if os(iOS)
    private let manager = CMMotionManager()
    #endif

    func start() {
        #if os(iOS)
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        hasHardware = true
        manager.deviceMotionUpdateInterval = 1.0 / 60.0
        // No handler and no queue: the draw loop pulls the latest attitude, so motion never touches SwiftUI.
        manager.startDeviceMotionUpdates()
        #endif
    }

    func stop() {
        #if os(iOS)
        manager.stopDeviceMotionUpdates()
        #endif
        hasHardware = false
    }

    func light(at now: Double) -> SIMD2<Double> {
        #if os(iOS)
        if hasHardware, let attitude = manager.deviceMotion?.attitude {
            smoothed = smoothed.smoothed(toward: .fromRadians(roll: attitude.roll, pitch: attitude.pitch - 0.6))
        }
        #endif
        let source = hasHardware ? smoothed : .idleDrift(phase: now * 0.05)
        return SIMD2(source.roll, source.pitch) / OLEDChromaTilt.maxAngle * 0.6
    }
}

/// The clip's two-stage latch: a detent, the snick, then the spring settling.
final class VisorHaptics {
    #if os(iOS)
    private var engine: CHHapticEngine?

    /// Starts the engine ahead of the snick so the first tap lands on time.
    func prepare() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            if engine == nil {
                let engine = try CHHapticEngine()
                engine.isAutoShutdownEnabled = true
                self.engine = engine
            }
            try engine?.start()
        } catch {
            engine = nil
        }
    }

    func click() {
        prepare()
        guard let engine else { return }
        func tap(_ at: Double, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ], relativeTime: at)
        }
        do {
            let pattern = try CHHapticPattern(events: [tap(0, 0.45, 0.85), tap(0.035, 1, 1), tap(0.09, 0.35, 0.5),
                                                       tap(0.14, 0.15, 0.3)], parameters: [])
            try engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
        } catch {
            self.engine = nil
        }
    }
    #else
    func prepare() {}
    func click() {}
    #endif
}

/// What the draw loop asks for each frame. The controller answers without touching SwiftUI state.
protocol VisorFrameSource: AnyObject {
    var finish: VisorFinish { get }
    var isStill: Bool { get }
    var tilt: VisorTilt { get }
    var meter: VisorFrameMeter { get }
    var frameInterval: Double { get set }
    func frame(at now: Double) -> VisorFrame
    func didDraw(at now: Double)
}

#if os(iOS)
/// The hatch on its own MTKView at 120 Hz, driven by the view's display link. SwiftUI only hosts it.
struct VisorMetalView: UIViewRepresentable {
    let source: VisorFrameSource
    /// Bumped to redraw a still frame after the lab changes it.
    var revision = 0

    func makeCoordinator() -> VisorMetalCoordinator { VisorMetalCoordinator(source: source) }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = .bgra8Unorm_srgb
        view.framebufferOnly = true
        view.isOpaque = false
        view.layer.isOpaque = false
        // The launch screen's ground until the first hatch frame lands, so nothing behind the hatch shows early.
        view.backgroundColor = UIColor(PublicColor.ground)
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.preferredFramesPerSecond = 120
        view.presentsWithTransaction = false
        view.autoResizeDrawable = true
        view.delegate = context.coordinator
        context.coordinator.apply(to: view)
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.apply(to: view)
    }

    static func dismantleUIView(_ view: MTKView, coordinator: VisorMetalCoordinator) {
        view.isPaused = true
        view.delegate = nil
    }
}

final class VisorMetalCoordinator: NSObject, MTKViewDelegate {
    private(set) var core: VisorRenderCore?
    private let source: VisorFrameSource
    private weak var view: MTKView?
    private var hasLanded = false

    init(source: VisorFrameSource) {
        self.source = source
        super.init()
        VisorRenderCore.prewarm()
        Task { [weak self] in
            let core = await VisorRenderCore.prewarmed()
            self?.core = core
            self?.view?.setNeedsDisplay()
        }
    }

    /// Live frames run on the display link; a still draws once, on demand.
    func apply(to view: MTKView) {
        self.view = view
        view.enableSetNeedsDisplay = source.isStill
        view.isPaused = source.isStill
        if source.isStill { view.setNeedsDisplay() }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        // Until Metal has built the pipelines, the view's ground stands in and the hatch's clock stays put.
        guard let core else { return }
        let now = CACurrentMediaTime()
        if !source.isStill { source.meter.tick(at: now) }
        // 120 Hz on ProMotion, 60 Hz in Low Power Mode, on Simulator and on other screens.
        let refresh = min(view.window?.windowScene?.screen.maximumFramesPerSecond ?? 60, view.preferredFramesPerSecond)
        source.frameInterval = 1 / Double(ProcessInfo.processInfo.isLowPowerModeEnabled ? min(refresh, 60) : refresh)
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let buffer = core.queue.makeCommandBuffer() else { return }
        let uniforms = VisorUniforms(source.frame(at: now), size: view.bounds.size, scale: Double(view.contentScaleFactor),
                                     finish: source.finish, tilt: source.isStill ? .zero : source.tilt.light(at: now),
                                     time: now)
        core.encode(uniforms, width: Int(view.drawableSize.width), height: Int(view.drawableSize.height), into: buffer,
                    pass: pass)
        let gpu = source.meter.gpu
        buffer.addCompletedHandler { buffer in
            let milliseconds = (buffer.gpuEndTime - buffer.gpuStartTime) * 1000
            if milliseconds > 0 { gpu.record(milliseconds: milliseconds) }
        }
        buffer.present(drawable)
        buffer.commit()
        if !hasLanded {
            hasLanded = true
            view.backgroundColor = .clear
        }
        source.didDraw(at: now)
    }
}
#endif
#endif
