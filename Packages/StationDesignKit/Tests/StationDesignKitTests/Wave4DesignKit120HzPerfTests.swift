import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import SwiftUI
import Synchronization
import Testing
@testable import StationDesignKit

/// Paired Release microbenchmarks and pixel/invalidation checks for Wave 4 StationDesignKit hot paths.
/// Run with: `RIDU_BENCH=1 swift test -c release --package-path Packages/StationDesignKit --filter Wave4DesignKit120HzPerfTests`
@Suite(.serialized)
@MainActor
struct Wave4DesignKit120HzPerfTests {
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
                format: "BENCH %-36s p50=%7.3f ms  p95=%7.3f ms  range=[%7.3f..%7.3f] ms  n=%d  (%@)",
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

    private func measureAsync(warmup: Int = 1, runs: Int = 7, _ body: () async throws -> Int) async rethrows -> (Stats, Int) {
        let effectiveWarmup = Self.fullBench ? warmup : 0
        let effectiveRuns = Self.fullBench ? runs : 1
        var check = 0
        for _ in 0..<effectiveWarmup { check &+= try await body() }
        let clock = ContinuousClock()
        var times: [Double] = []
        times.reserveCapacity(effectiveRuns)
        for _ in 0..<effectiveRuns {
            let start = clock.now
            check &+= try await body()
            let elapsed = start.duration(to: clock.now)
            let ms = Double(elapsed.components.seconds) * 1_000 + Double(elapsed.components.attoseconds) / 1e15
            times.append(ms)
        }
        return (Stats(samplesMs: times), check)
    }

    @Test func publicHeadStretchSlabAndSpillAndSteadyLamp() throws {
        let model = PublicHeadModel()
        model.frame = PublicHeadFrame(viewport: CGRect(x: 0, y: 0, width: 440, height: 956),
                                      safeTop: 62, bottomInset: 34, barBottom: 106)
        model.mediumHeight = 160
        model.expandedHeight = 360
        model.detent = .medium
        model.depth = model.geometry.depth(.medium)

        let (slabStats, slabCheck) = try measure(warmup: 1, runs: 7) {
            var acc = 0
            for _ in 0..<10 {
                let view = PublicHeadStretchSlab(model: model, lip: .green)
                    .frame(width: 440, height: 320)
                    .environment(\.displayScale, 3)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 3
                acc &+= try #require(renderer.cgImage).width
            }
            return acc
        }
        #expect(slabCheck > 0)
        print(slabStats.line("PublicHead_StretchSlab_440_3x_x10", work: "440x320 @3x stretch slab w/ footBevel x 10"))

        let (spillStats, spillCheck) = try measure(warmup: 1, runs: 7) {
            var acc = 0
            for step in 0..<60 {
                model.depth = CGFloat(step) / 59 * model.geometry.depth(.medium)
                let view = PublicHeadSpill(model: model, geometry: model.geometry, color: LipTone.green.spillColor!, reduceMotion: false)
                    .frame(width: 440, height: PublicLampSpill.glint.height)
                    .environment(\.displayScale, 3)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 3
                acc &+= try #require(renderer.cgImage).width
            }
            return acc
        }
        #expect(spillCheck > 0)
        print(spillStats.line("PublicHead_Spill_60frames_3x", work: "440pt @3x spill render x 60 frames"))

        let (lampStats, lampCheck) = try measure(warmup: 1, runs: 7) {
            var acc = 0
            for _ in 0..<60 {
                let view = PublicHeadSteadyLamp(model: model, tone: .green)
                    .environment(\.displayScale, 3)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 3
                acc &+= try #require(renderer.cgImage).width
            }
            return acc
        }
        #expect(lampCheck > 0)
        print(lampStats.line("PublicHead_SteadyLamp_60x_3x", work: "4-layer steady lamp @3x x 60"))
    }

    @Test func glassDrawerSurfaceRasterChurn() throws {
        let sizes: [CGSize] = (0..<16).map { i in
            CGSize(width: 120 + CGFloat(i * 15), height: 44 + CGFloat((i % 4) * 28))
        }
        let surfaces: [PublicSurface] = [.glassGroup(), .glassTile(), .glassWell(), .glassKey(), .glassPill()]
        let beforeCounts = PublicSurfaceRasterCache.shared.counts

        let (stats, check) = try measure(warmup: 1, runs: 7) {
            var acc = 0
            for (idx, size) in sizes.enumerated() {
                let surface = surfaces[idx % surfaces.count]
                let view = Color.clear
                    .frame(width: size.width, height: size.height)
                    .publicSurface(surface)
                    .environment(\.stationSheetSurface, .glass)
                    .environment(\.displayScale, 3)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 3
                acc &+= try #require(renderer.cgImage).width
            }
            return acc
        }
        let afterCounts = PublicSurfaceRasterCache.shared.counts
        let newMisses = afterCounts.misses - beforeCounts.misses
        #expect(check > 0)
        print(stats.line("GlassDrawer_16Surfaces_3x", work: "16 distinct glass surface sizes @3x (cache misses=\(newMisses))"))
    }

    @Test func assaultSealPathGeneration() {
        let rect = CGRect(x: 0, y: 0, width: 14, height: 14)
        let seal = AssaultSeal()
        let (stats, check) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<10_000 {
                acc &+= Int(seal.path(in: rect).boundingRect.width)
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("AssaultSeal_Path_x10000", work: "AssaultSeal().path(in: 14x14) x 10,000"))
    }

    private final class CallCounter {
        var count = 0
    }

    private struct CountingDrawerContent: View {
        let counter: CallCounter
        var body: some View {
            let _ = { counter.count += 1 }()
            Text("Detail").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @Observable final class SheetDrag {
        var height: CGFloat = 340
    }

    private struct DragHost<Sheet: View>: View {
        let drag: SheetDrag
        @ViewBuilder let sheet: Sheet
        var body: some View {
            sheet
                .frame(width: 402, height: drag.height)
                .frame(width: 402, height: 820, alignment: .bottom)
        }
    }

    @Test func heroPeekDrawer120FrameDrag() {
        let counter = CallCounter()
        let drag = SheetDrag()
        let renderer = ImageRenderer(content: DragHost(drag: drag) {
            StationDrawer(.heroPeek, layout: .plain, heroHeight: 322) {
                CountingDrawerContent(counter: counter)
            }
        })
        renderer.render { _, _ in }
        counter.count = 0
        let (stats, check) = measure(warmup: 0, runs: 5) {
            for step in 1...120 {
                drag.height = 340 + CGFloat(step) * 3
                renderer.render { _, _ in }
            }
            return 120
        }
        let bodyCalls = counter.count
        #expect(check > 0)
        print(stats.line("StationDrawer_HeroPeek_120f", work: "120 drag frames (content body calls=\(bodyCalls))"))
    }

    private static func makeTinyPNG(width: Int = 32, height: Int = 32) throws -> Data {
        let space = CGColorSpaceCreateDeviceRGB()
        let ctx = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                         bytesPerRow: width * 4, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(red: 0.2, green: 0.6, blue: 0.9, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let img = try #require(ctx.makeImage())
        return try #require(PublicImageCache.pngData(from: img))
    }

    private static func diskFilename(for url: URL) -> String {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        return digest.map { String(format: "%02x", $0) }.joined() + ".img"
    }

    @Test func publicImageCacheColdHitWith400Files() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "wave4-imgcache-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let png = try Self.makeTinyPNG(width: 64, height: 64)
        var targetURLs: [URL] = []
        for i in 0..<400 {
            let url = URL(string: "https://images.example.invalid/item-\(i).png")!
            try png.write(to: dir.appending(path: Self.diskFilename(for: url)))
            if i < 40 { targetURLs.append(url) }
        }
        let firstURL = try #require(targetURLs.first)

        let (coldStats, coldCheck) = try await measureAsync(warmup: 1, runs: 7) {
            let cache = PublicImageCache(directory: dir, session: .shared,
                                         maxMemoryEntries: 64, maxMemoryBytes: 16 * 1024 * 1024,
                                         maxDiskBytes: 64 * 1024 * 1024)
            let img = try #require(await cache.image(for: firstURL, maxPixelSize: 64))
            return img.width
        }
        #expect(coldCheck > 0)
        print(coldStats.line("PublicImageCache_ColdFirst_400f", work: "cold actor first disk hit over 400 .img files"))

        let (batchStats, batchCheck) = await measureAsync(warmup: 1, runs: 5) {
            let cache = PublicImageCache(directory: dir, session: .shared,
                                         maxMemoryEntries: 64, maxMemoryBytes: 16 * 1024 * 1024,
                                         maxDiskBytes: 64 * 1024 * 1024)
            var acc = 0
            for url in targetURLs {
                if let img = await cache.image(for: url, maxPixelSize: 64) {
                    acc &+= img.width
                }
            }
            return acc
        }
        #expect(batchCheck > 0)
        print(batchStats.line("PublicImageCache_40DiskHits_400f", work: "40 sequential cold-mem warm-disk hits"))
    }

    private static func rgbaBytes(_ image: CGImage) throws -> [UInt8] {
        let width = image.width, height = image.height
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                         bytesPerRow: width * 4, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let data = try #require(ctx.data)
        return withExtendedLifetime(ctx) {
            Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: ctx.bytesPerRow * height))
        }
    }

    @Test(arguments: [CGFloat(1), 2, 3])
    func publicHeadFootBevelBakedSliceMatchesLiveMaskPixels(scale: CGFloat) throws {
        let footBevel = PublicSurface(shape: PublicSurface.head.shape, paints: [],
                                      shadows: PublicSurface.head.shadows.filter(\.inset))
        let width: CGFloat = 440
        let height: CGFloat = 140
        let referenceView = footBevel.canvas
            .frame(width: width, height: height)
            .mask(LinearGradient(colors: [PublicColor.black.opacity(0), PublicColor.black],
                                 startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.5)))
            .environment(\.displayScale, scale)
        let bakedView = PublicHeadFootBevel(surface: footBevel, height: height)
            .frame(width: width, height: height)
            .environment(\.displayScale, scale)

        let refRenderer = ImageRenderer(content: referenceView)
        refRenderer.scale = scale
        let bakedRenderer = ImageRenderer(content: bakedView)
        bakedRenderer.scale = scale

        let refImg = try #require(refRenderer.cgImage)
        let bakedImg = try #require(bakedRenderer.cgImage)
        try #require(refImg.width == bakedImg.width)
        try #require(refImg.height == bakedImg.height)
        let refBytes = try Self.rgbaBytes(refImg)
        let bakedBytes = try Self.rgbaBytes(bakedImg)
        var maxDelta = 0, peak = 0
        for i in refBytes.indices {
            let delta = abs(Int(refBytes[i]) - Int(bakedBytes[i]))
            if delta > maxDelta {
                maxDelta = delta
                peak = i
            }
        }
        let x = peak / 4 % refImg.width, y = peak / 4 / refImg.width
        #expect(maxDelta <= 2, "Bevel at (\(x), \(y)), channel \(peak % 4): live \(refBytes[peak]), baked \(bakedBytes[peak])")
    }

    @Test func zeroBlurGlassSurfacesBypassRasterCacheAndMatchCanvasPixels() throws {
        let beforeMisses = PublicSurfaceRasterCache.shared.counts.misses
        let surfaces: [PublicSurface] = [.glassGroup(), .glassTile(), .glassWell(), .glassKey(), .glassPill()]
        for surface in surfaces {
            #expect(surface.isDirectVector)
            let size = CGSize(width: 180, height: 64)
            let direct = ImageRenderer(content: Color.clear.frame(width: size.width, height: size.height)
                .publicSurface(surface).environment(\.stationSheetSurface, .glass).environment(\.displayScale, 3))
            direct.scale = 3
            let reference = ImageRenderer(content: surface.canvas.frame(width: size.width, height: size.height)
                .environment(\.displayScale, 3))
            reference.scale = 3
            let a = try Self.rgbaBytes(#require(direct.cgImage))
            let b = try Self.rgbaBytes(#require(reference.cgImage))
            let maxDelta = zip(a, b).map { abs(Int($0) - Int($1)) }.max() ?? 0
            #expect(maxDelta <= 1, "Glass vector fast path differed by \(maxDelta)")
        }
        #expect(PublicSurfaceRasterCache.shared.counts.misses == beforeMisses)
    }

    @Test func assaultSealCachedUnitPathMatchesBoundsAcrossSizes() {
        let seal = AssaultSeal()
        for side: CGFloat in [14, 20, 48] {
            let rect = CGRect(x: 0, y: 0, width: side, height: side)
            let path = seal.path(in: rect)
            #expect(!path.isEmpty)
            #expect(path.boundingRect.width > side * 0.8)
            #expect(path.boundingRect.height > side * 0.8)
        }
        for i in 1...24 {
            let side = CGFloat(10 + i)
            let rect = CGRect(x: CGFloat(i), y: CGFloat(i), width: side, height: side)
            let path = seal.path(in: rect)
            #expect(!path.isEmpty)
            #expect(abs(path.boundingRect.midX - rect.midX) < 0.5)
            #expect(abs(path.boundingRect.midY - rect.midY) < 0.5)
        }
    }

    @Test func publicImageCacheHandlesDirectoryPathsWithSpaces() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "Application Support Wave4 \(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let png = try Self.makeTinyPNG(width: 24, height: 24)
        let urlA = URL(string: "https://example.invalid/space-test/a.png")!
        let urlB = URL(string: "https://example.invalid/space-test/b.png")!
        try png.write(to: dir.appending(path: Self.diskFilename(for: urlA)))
        try png.write(to: dir.appending(path: Self.diskFilename(for: urlB)))

        // Small maxDiskBytes forces POSIX opendir/fstatat/unlinkat pruning in a path containing spaces.
        let cache = PublicImageCache(directory: dir, maxMemoryEntries: 8, maxDiskBytes: png.count)
        let hit = await cache.image(for: urlA, maxPixelSize: 24)
        #expect(hit?.width == 24)

        // Wait briefly for the scheduled startup prune and verify directory was actually pruned.
        let deadline = ContinuousClock.now + .seconds(2)
        var remaining = 2
        while ContinuousClock.now < deadline {
            remaining = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "img" }.count
            if remaining <= 1 { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(remaining == 1)
    }
}
