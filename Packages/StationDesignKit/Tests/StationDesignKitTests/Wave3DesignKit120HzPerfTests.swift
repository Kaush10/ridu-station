import CoreGraphics
import CoreText
import Foundation
import SwiftUI
import Synchronization
import Testing
@testable import StationDesignKit

/// Paired Release microbenchmarks for Wave 3 StationDesignKit hot paths.
/// Run with: `RIDU_BENCH=1 swift test -c release --package-path Packages/StationDesignKit --filter Wave3DesignKit120HzPerfTests`
@Suite(.serialized)
@MainActor
struct Wave3DesignKit120HzPerfTests {
    private static var fullBench: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["RIDU_BENCH"] == "1"
        #else
        true
        #endif
    }

    private struct Stats {
        let samplesMs: [Double]
        var p50: Double { sorted[sorted.count / 2] }
        var p95: Double { sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))] }
        var minVal: Double { sorted.first ?? 0 }
        var maxVal: Double { sorted.last ?? 0 }
        private var sorted: [Double] { samplesMs.sorted() }

        func line(_ name: String, work: String) -> String {
            String(
                format: "BENCH %-34s p50=%7.3f ms  p95=%7.3f ms  range=[%7.3f..%7.3f] ms  n=%d  (%@)",
                (name as NSString).utf8String!, p50, p95, minVal, maxVal, samplesMs.count, work
            )
        }
    }

    private func measure(warmup: Int = 2, runs: Int = 11, _ body: () throws -> Int) rethrows -> (Stats, Int) {
        let effectiveWarmup = Self.fullBench ? warmup : 0
        let effectiveRuns = Self.fullBench ? runs : 1
        var check = 0
        for _ in 0..<effectiveWarmup { check &+= try body() }
        let clock = ContinuousClock()
        var times: [Double] = []
        times.reserveCapacity(effectiveRuns)
        for _ in 0..<effectiveRuns {
            let start = clock.now
            check &+= try body()
            let elapsed = start.duration(to: clock.now)
            let ms = Double(elapsed.components.seconds) * 1_000 + Double(elapsed.components.attoseconds) / 1e15
            times.append(ms)
        }
        return (Stats(samplesMs: times), check)
    }

    @Test func tekturVariableAxisFontCreation() {
        let names = ["MIYABI", "HOSHIMI MIYABI", "ELLEN JOE", "YIXUAN", "SOLDIER 0 - ANBY", "ASTRA YAO"]
        let sizes: [CGFloat] = [32, 38, 46]
        let (stats, check) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<100 {
                for size in sizes {
                    for name in names {
                        if let font = Tektur.font(size: size, characterCount: name.count) {
                            acc &+= Int(CTFontGetSize(font))
                        }
                    }
                }
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("TekturFont_Create_1800x", work: "18 combinations x 100 calls"))
    }

    @Test func publicHeadStretchFootShadowRasterHitRate() throws {
        let footShadow = PublicSurface(shape: PublicSurface.head.shape, paints: [],
                                       shadows: PublicSurface.head.shadows.filter { !$0.inset })
        let outset = footShadow.outset
        // iPhone 16 Pro Max width (440 pt) x fixed 140 pt foot @3x:
        let directSize = CGSize(width: 440 + 2 * outset, height: 140 + 2 * outset)
        let cache = PublicSurfaceRasterCache()
        var env = EnvironmentValues()
        env.colorScheme = .dark
        env.displayScale = 3

        let directImg = cache.image(for: footShadow, size: directSize, scale: 3, environment: env)
        let directFallbacks = cache.counts.oversizedFallbacks
        print("INFO  PublicHead_FootShadow_Direct440x140_3x: cached=\(directImg != nil) oversizedFallbacks=\(directFallbacks)")

        let (directStats, directCheck) = try measure(warmup: 1, runs: 7) {
            var acc = 0
            for _ in 0..<10 {
                let renderer = ImageRenderer(content: footShadow.canvas.frame(width: directSize.width, height: directSize.height))
                renderer.scale = 3
                let img = try #require(renderer.cgImage)
                acc &+= img.width
            }
            return acc
        }
        #expect(directCheck > 0)
        print(directStats.line("PublicHead_FootShadow_Live_x10", work: "440x140 @3x uncached live Canvas x 10"))

        let nineSlice = PublicSlabBacking.RasterLayer.horizontalSlice(
            surface: footShadow, size: CGSize(width: 440, height: 140),
            radius: PublicRadius.head
        )
        let sliceCache = PublicSurfaceRasterCache()
        _ = sliceCache.image(for: nineSlice.surface, size: nineSlice.size, scale: 3, environment: env)
        let (sliceStats, sliceCheck) = try measure(warmup: 1, runs: 9) {
            var acc = 0
            for _ in 0..<10 {
                let img = try #require(sliceCache.image(for: nineSlice.surface, size: nineSlice.size, scale: 3, environment: env))
                acc &+= img.width
            }
            return acc
        }
        #expect(sliceCheck > 0)
        #expect(sliceCache.counts.oversizedFallbacks == 0)
        print(sliceStats.line("PublicHead_FootShadow_9Slice_x10", work: "440x140 @3x 9-slice cache hit x 10"))
    }

    @Test func morphScanlinesStayAlignedWithTheFixedGlass() throws {
        for scale: CGFloat in [1, 2, 3, 2.004] {
            let glass = CRTGlass(radius: 12, depth: .hero, cached: false)
            func render(_ view: some View) throws -> [UInt8] {
                let renderer = ImageRenderer(content: view.frame(width: 280, height: 230).environment(\.displayScale, scale))
                renderer.scale = scale
                let image = try #require(renderer.cgImage)
                let bytes = try Self.rgbaBytes(image)
                return (image.height / 2 ..< image.height * 3 / 4).map { row in
                    bytes[(row * image.width + image.width / 2) * 4 + 3]
                }
            }
            let reference = try render(glass.surface.canvas)
            let moving = try render(glass)
            let delta = zip(reference, moving).map { abs(Int($0) - Int($1)) }.max() ?? 0
            #expect(delta <= 3, "Scanline alpha differed by \(delta) at \(scale)x")
        }
    }

    @Test func shortHeroSheenKeepsTheFixedGlassDirection() throws {
        let glass = CRTGlass(radius: 12, depth: .hero, cached: false)
        func render(_ view: some View, direction: LayoutDirection) throws -> [UInt8] {
            let renderer = ImageRenderer(content: view.frame(width: 353, height: 104)
                .environment(\.displayScale, 3).environment(\.layoutDirection, direction))
            renderer.scale = 3
            return try Self.rgbaBytes(#require(renderer.cgImage))
        }
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
            let fixed = try render(glass.surface.canvas, direction: direction)
            let moving = try render(glass, direction: direction)
            let samples = [30, 175, 323].map { (12 * 3 * 353 * 3 + $0 * 3) * 4 }
            let delta = samples.map { abs(Int(fixed[$0]) - Int(moving[$0])) }.max() ?? 0
            #expect(delta <= 3, "\(direction) sheen differed by \(delta)")
        }
    }

    @Test func heroFramesKeepTheCanvasShadow() throws {
        let samples: [(CGFloat, CGFloat, CGFloat)] = [
            (12, 104, 1), (12, 104, 2), (12, 104, 3), (12, 117, 3), (12, 140, 3), (12, 145, 3), (12, 148, 3),
            (28, 210, 2), (28, 232, 3)
        ]
        for (radius, height, scale) in samples {
            let glass = CRTGlass(radius: radius, depth: .hero, cached: false)
            func pixels(_ view: some View) throws -> [UInt8] {
                let renderer = ImageRenderer(content: view.frame(width: 353, height: height)
                    .environment(\.displayScale, scale))
                renderer.scale = scale
                return try Self.rgbaBytes(#require(renderer.cgImage))
            }
            let fixed = try pixels(glass.surface.canvas)
            let moving = try pixels(glass)
            #expect(fixed.count == moving.count)
            let delta = Self.maxDelta(fixed, moving)
            #expect(delta <= 5, "At height \(height) and \(scale)x, shadow channel delta was \(delta)")
        }
    }

    @Test(arguments: [CGFloat(2), 3])
    func shrinkingDeckGlassReusesShadowsThroughTheLastFrame(scale: CGFloat) throws {
        let cache = PublicSurfaceRasterCache.shared
        let before = cache.counts
        for step in 1..<120 {
            let p = CGFloat(step) / 120
            let glass = CRTGlass(radius: 18 - 8 * p, depth: p < 0.5 ? .tile : .strip, cached: false)
            func image(_ view: some View) throws -> CGImage {
                let renderer = ImageRenderer(content: view.frame(width: (118 - 74 * p).rounded(),
                                                                height: (178 - 134 * p).rounded())
                    .environment(\.displayScale, scale))
                renderer.scale = scale
                return try #require(renderer.cgImage)
            }
            let moving = try image(glass)
            if [2, 58, 62, 112, 118].contains(step) {
                let fixed = try Self.rgbaBytes(image(glass.surface.canvas))
                let delta = try Self.maxDelta(fixed, Self.rgbaBytes(moving))
                #expect(delta <= 5, "Step \(step) differed by \(delta)")
            }
        }
        let misses = cache.counts.misses - before.misses
        let hits = cache.counts.hits - before.hits
        #expect(hits + misses >= 119)
        // One key per display pixel of radius, with both depths present at the midpoint.
        #expect(misses <= 8 * Int(scale) + 2)
    }

    @Test func shortHeroMorphFrames() throws {
        let cache = PublicSurfaceRasterCache.shared
        let initialMisses = cache.counts.misses
        let initialHits = cache.counts.hits
        let (stats, check) = try measure(warmup: 1, runs: 7) {
            var pixels = 0
            for step in 0..<54 {
                let height = 104 + CGFloat(2 * step) / 3
                let view = CRTGlass(radius: 12, depth: .hero, cached: false)
                    .frame(width: 353, height: height).environment(\.displayScale, 3)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 3
                pixels += try Self.rgbaBytes(#require(renderer.cgImage)).count
            }
            return pixels
        }
        #expect(check > 0)
        #expect(cache.counts.misses - initialMisses <= 1)
        #expect(cache.counts.hits - initialHits >= 53)
        print(stats.line("CRT_ShortHero_54Frames", work: "353pt wide at 3x, Kit to Discs"))
    }

    @Test func tallBossCardSlabRendering() throws {
        let size = CGSize(width: 361, height: 340)
        let slab = PublicSurface.slab()
        func render(sliced: Bool) throws -> [UInt8] {
            let view = Group {
                if sliced {
                    SizedPublicSurface(surface: slab, contentSize: size, sheetSurface: .solid)
                } else {
                    slab.canvas.padding(-slab.outset)
                }
            }
            .frame(width: size.width, height: size.height)
            .padding(slab.outset)
            .environment(\.displayScale, 3)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            return try Self.rgbaBytes(#require(renderer.cgImage))
        }
        let reference = try render(sliced: false)
        let cache = PublicSurfaceRasterCache.shared
        let fallbacks = cache.counts.oversizedFallbacks
        let sliced = try render(sliced: true)
        #expect(cache.counts.oversizedFallbacks == fallbacks + 1)
        #expect(reference.count == sliced.count)
        let delta = Self.maxDelta(reference, sliced)
        #expect(delta <= 5, "Tall slab channel delta was \(delta)")
        for useSlices in [false, true] {
            let (stats, check) = try measure(warmup: 1, runs: 5) {
                var pixels = 0
                for _ in 0..<5 { pixels += try render(sliced: useSlices).count }
                return pixels
            }
            #expect(check > 0)
            print(stats.line(useSlices ? "BossSlab_Sliced" : "BossSlab_Live", work: "five 361x340 slabs at 3x"))
        }
    }

    @Test func publicSlabDoubleDropRasterOverflowCheck() throws {
        let slab = PublicSurface.slab()
        let outset = slab.outset
        // Pro Max DoubleDropCard size (398 x 150 pt) @3x:
        let directSize = CGSize(width: 398 + 2 * outset, height: 150 + 2 * outset)
        let cache = PublicSurfaceRasterCache()
        var env = EnvironmentValues()
        env.colorScheme = .dark
        env.displayScale = 3
        let directImg = cache.image(for: slab, size: directSize, scale: 3, environment: env)
        print("INFO  PublicSlab_Direct398x150_3x: cached=\(directImg != nil) oversizedFallbacks=\(cache.counts.oversizedFallbacks)")

        let backing = PublicSlabBacking(cornerRadius: PublicRadius.slab)
        let layers = backing.rasterLayers(in: CGSize(width: 398, height: 150), scale: 3)
        let sliceCache = PublicSurfaceRasterCache()
        let outerImg = try #require(sliceCache.image(for: layers.outer.surface, size: layers.outer.size, scale: 3, environment: env))
        let innerImg = try #require(sliceCache.image(for: layers.inner.surface, size: layers.inner.size, scale: 3, environment: env))
        #expect(outerImg.width > 0 && innerImg.width > 0)
        #expect(sliceCache.counts.oversizedFallbacks == 0)
    }

    @Test func publicHeadSpillRender120Frames() throws {
        let model = PublicHeadModel()
        let geometry = PublicHeadGeometry(mediumHeight: 240, expandedHeight: 480, top: 103, screen: 852)
        let (stats, check) = try measure(warmup: 1, runs: 7) {
            var acc = 0
            for step in 0..<30 {
                model.depth = PublicHeadGeometry.lipRow + CGFloat(step) * 8
                let view = PublicHeadSpill(model: model, geometry: geometry, color: PublicColor.up, reduceMotion: false)
                    .frame(width: 393, height: 140)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 3
                let img = try #require(renderer.cgImage)
                acc &+= img.width
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("PublicHeadSpill_Render_30f", work: "393x140 @3x x 30 drag depths"))
    }

    @Test func tekturFontCacheKeysBySizeAndWidthAndStaysBounded() throws {
        let a = try #require(Tektur.font(size: 46, characterCount: 6))
        let b = try #require(Tektur.font(size: 46, characterCount: 6))
        #expect(CFEqual(a, b))
        let condensed = try #require(Tektur.font(size: 46, characterCount: 20))
        #expect(!CFEqual(a, condensed))
        let smaller = try #require(Tektur.font(size: 32, characterCount: 6))
        #expect(!CFEqual(a, smaller))
        // Exceed the 64-entry bound cleanly without crashing or failing to produce fonts.
        for idx in 0..<80 {
            let font = try #require(Tektur.font(size: 14 + CGFloat(idx) * 0.5, characterCount: 8))
            #expect(CTFontGetSize(font) > 0)
        }
    }

    @Test func publicEdgeFadeLinearCardAndCeremonyMatchExactLinearRamp() throws {
        #expect(PublicEdgeFade.endgameCard.alpha(x: 0, y: 0.5) == 0)
        #expect(abs(PublicEdgeFade.endgameCard.alpha(x: 0.19, y: 0.5) - 0.5) < 0.001)
        #expect(PublicEdgeFade.endgameCard.alpha(x: 0.38, y: 0.5) == 1)
        #expect(PublicEdgeFade.endgameCard.alpha(x: 0.99, y: 0.5) == 1)

        #expect(PublicEdgeFade.endgameCeremony.alpha(x: 0, y: 0.5) == 0)
        #expect(abs(PublicEdgeFade.endgameCeremony.alpha(x: 0.11, y: 0.5) - 0.5) < 0.001)
        #expect(PublicEdgeFade.endgameCeremony.alpha(x: 0.5, y: 0.5) == 1)
        #expect(abs(PublicEdgeFade.endgameCeremony.alpha(x: 0.89, y: 0.5) - 0.5) < 0.001)
        #expect(PublicEdgeFade.endgameCeremony.alpha(x: 1, y: 0.5) == 0)

        #expect(PublicEdgeFade.endgameCard.cacheName != PublicEdgeFade.overhang.cacheName)
        #expect(PublicEdgeFade.endgameCard.cacheName != PublicEdgeFade.endgameCeremony.cacheName)
        let cardMask = try #require(PublicEdgeFade.endgameCard.clipMask(width: 200, height: 100,
                                                                        visible: CGRect(x: 0, y: 0, width: 200, height: 100)))
        #expect(cardMask.width == 200 && cardMask.height == 100)
    }

    @Test func publicHeadFootShadowHorizontalSliceMatchesDirectPixels() throws {
        let footShadow = PublicSurface(shape: PublicSurface.head.shape, paints: [],
                                       shadows: PublicSurface.head.shadows.filter { !$0.inset })
        let boxSize = CGSize(width: 440, height: 140)
        let outset = footShadow.outset
        let layer = PublicSlabBacking.RasterLayer.horizontalSlice(surface: footShadow, size: boxSize,
                                                                  radius: PublicRadius.head)
        let cache = PublicSurfaceRasterCache()
        var env = EnvironmentValues()
        env.colorScheme = .dark
        env.displayScale = 2
        let sliceImage = try #require(cache.image(for: layer.surface, size: layer.size, scale: 2, environment: env))
        #expect(cache.counts.oversizedFallbacks == 0)

        let directView = footShadow.canvas
            .frame(width: boxSize.width + 2 * outset, height: boxSize.height + 2 * outset)
        let slicedView = Image(decorative: sliceImage, scale: 2)
            .resizable(capInsets: layer.caps)
            .frame(width: boxSize.width + 2 * outset, height: boxSize.height + 2 * outset)
        let directRenderer = ImageRenderer(content: directView)
        directRenderer.scale = 2
        let slicedRenderer = ImageRenderer(content: slicedView)
        slicedRenderer.scale = 2
        let directCG = try #require(directRenderer.cgImage)
        let slicedCG = try #require(slicedRenderer.cgImage)
        let a = try Self.rgbaBytes(directCG)
        let b = try Self.rgbaBytes(slicedCG)
        #expect(a.count == b.count)
        let maxDiff = Self.maxDelta(a, b)
        // Hard border pixels match exactly; the radius-20 Gaussian drop shadow uses a coarse blur grid whose phase
        // shifts by up to 4/255 across canvas widths (comparable to the direct render's own 3/255 L/R asymmetry).
        let midAlphaIdx = ((directCG.height / 2) * directCG.width + (directCG.width / 2)) * 4 + 3
        #expect(a[midAlphaIdx] == 255 && b[midAlphaIdx] == 255)
        #expect(maxDiff <= 5, "footShadow 9-slice max channel delta was \(maxDiff)")

        // Narrower boxes that already fit inside sampleWidth must not apply cap insets.
        let narrow = PublicSlabBacking.RasterLayer.horizontalSlice(surface: footShadow,
                                                                   size: CGSize(width: 200, height: 140),
                                                                   radius: PublicRadius.head)
        #expect(narrow.caps == EdgeInsets())
        #expect(narrow.size == CGSize(width: 200 + 2 * outset, height: 140 + 2 * outset))
    }

    @Test func publicHeadModelIsDraggingDoesNotInvalidatePerDragFrame() {
        let model = PublicHeadModel()
        model.mediumHeight = 200
        model.expandedHeight = 420
        model.frame = PublicHeadFrame(viewport: CGRect(x: 0, y: 0, width: 393, height: 852),
                                      safeTop: 59, bottomInset: 34, barBottom: 103)
        // Start drag: flips isDragging false -> true.
        model.hold(PublicHeadGeometry.lipRow + 10, fromCompact: true, reduceMotion: false)
        #expect(model.isDragging)
        let changed = Mutex(false)
        withObservationTracking {
            _ = model.isDragging
        } onChange: {
            changed.withLock { $0 = true }
        }
        // Subsequent drag frames must NOT fire isDragging observation.
        model.hold(PublicHeadGeometry.lipRow + 40, fromCompact: true, reduceMotion: false)
        model.hold(PublicHeadGeometry.lipRow + 90, fromCompact: true, reduceMotion: false)
        #expect(!changed.withLock { $0 })
        // Ending drag flips isDragging true -> false and notifies once.
        model.held = nil
        #expect(!model.isDragging)
        #expect(changed.withLock { $0 })
    }

    private static func maxDelta(_ a: [UInt8], _ b: [UInt8]) -> Int {
        var delta = 0
        for i in 0..<min(a.count, b.count) { delta = max(delta, abs(Int(a[i]) - Int(b[i]))) }
        return delta
    }

    private static func rgbaBytes(_ image: CGImage) throws -> [UInt8] {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try #require(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                         bytesPerRow: image.width * 4, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let data = try #require(ctx.data)
        return withExtendedLifetime(ctx) {
            Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: ctx.bytesPerRow * image.height))
        }
    }
}
