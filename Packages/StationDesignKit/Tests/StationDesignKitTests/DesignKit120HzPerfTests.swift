import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import SwiftUI
import Testing
#if os(iOS)
import UIKit
#endif
@testable import StationDesignKit

/// Repeatable micro-benchmark suite for StationDesignKit 120Hz rendering, layout, typography, and image decode paths.
/// Run in release mode: `RIDU_BENCH=1 swift test -c release --package-path Packages/StationDesignKit --filter DesignKit120HzPerfTests`
@Suite(.serialized)
@MainActor
struct DesignKit120HzPerfTests {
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
        var p99: Double { sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.99))] }
        var minVal: Double { sorted.first ?? 0 }
        var maxVal: Double { sorted.last ?? 0 }
        private var sorted: [Double] { samplesMs.sorted() }

        func line(_ name: String, work: String) -> String {
            String(
                format: "BENCH %-34s p50=%7.3f ms  p95=%7.3f ms  p99=%7.3f ms  range=[%7.3f..%7.3f] ms  n=%d  (%@)",
                (name as NSString).utf8String!, p50, p95, p99, minVal, maxVal, samplesMs.count, work
            )
        }
    }

    private func measure(warmup: Int = 2, runs: Int = 9, _ body: () throws -> Int) rethrows -> (Stats, Int) {
        let effectiveWarmup = Self.fullBench ? warmup : 0
        let effectiveRuns = Self.fullBench ? runs : 1
        var check = 0
        for _ in 0..<effectiveWarmup {
            check &+= try body()
        }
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
        for _ in 0..<effectiveWarmup {
            check &+= try await body()
        }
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

    @Test func activityGridDayActionsFormatting() {
        let months = Self.makeSixMonthActivityGrid()
        let grid = ActivityGrid(months: months, style: .calendar, selection: "2026-06-15") { _ in }
        let (stats, check) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<10 {
                let actions = grid.dayActions(width: 340)
                for action in actions {
                    acc &+= action.label.utf8.count
                }
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("ActivityGrid_DayActions_180x10", work: "180 active days x 10 reps"))
    }

    @Test func edgeFadeClipMaskGeneration() throws {
        let tileVisible = CGRect(x: 0, y: 0, width: 354, height: 534)
        let heroVisible = CGRect(x: 0, y: 0, width: 750, height: 696)
        let (tileStats, tileCheck) = try measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<20 {
                let mask = try #require(PublicEdgeFade.overhang.clipMask(width: 354, height: 534, visible: tileVisible))
                acc &+= mask.width &+ mask.height
            }
            return acc
        }
        #expect(tileCheck > 0)
        print(tileStats.line("EdgeFade_ClipMask_Tile_x20", work: "354x534 x 20"))

        let (heroStats, heroCheck) = try measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<10 {
                let mask = try #require(PublicEdgeFade.overhang.clipMask(width: 750, height: 696, visible: heroVisible))
                acc &+= mask.width &+ mask.height
            }
            return acc
        }
        #expect(heroCheck > 0)
        print(heroStats.line("EdgeFade_ClipMask_Hero_x10", work: "750x696 x 10 (cached)"))

        let (uncachedTileStats, uncachedTileCheck) = try measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<20 {
                let mask = try #require(PublicEdgeFade.overhang.renderClipMask(
                    width: 354, height: 534, pixelCount: 354 * 534, area: tileVisible
                ))
                acc &+= mask.width &+ mask.height
            }
            return acc
        }
        #expect(uncachedTileCheck > 0)
        print(uncachedTileStats.line("EdgeFade_Uncached_Tile_x20", work: "354x534 x 20 (uncached fast loop)"))
    }

    @Test func typographyVariableAxesLookup() {
        let typography = SystemTypography()
        let spec = StationFontSpec.text(15, .semibold, axes: StationFontAxes(width: 112, weight: 650), tabular: true)
        let (stats, check) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<500 {
                let font = typography.font(spec)
                acc &+= font.hashValue
            }
            return acc
        }
        #expect(check != 0)
        print(stats.line("Typography_VarAxes_500", work: "500 CTFont variation lookups"))
    }

    @Test func surfaceRasterCacheHitAndMissLatency() throws {
        let env = EnvironmentValues()
        let surfaces: [(String, PublicSurface, CGSize)] = [
            ("slab", .slab(), CGSize(width: 370, height: 140)),
            ("well", .well(), CGSize(width: 340, height: 88)),
            ("lcdReadout", .lcdReadout, CGSize(width: 240, height: 32)),
            ("metalKey", .metalKey(), CGSize(width: 140, height: 40)),
            ("litKey", .litKey(), CGSize(width: 140, height: 40)),
            ("glassGroup", .glassGroup(), CGSize(width: 340, height: 120)),
            ("glassTile", .glassTile(), CGSize(width: 160, height: 80)),
            ("glassWell", .glassWell(), CGSize(width: 320, height: 64)),
            ("crtTile", CRTGlass(radius: PublicRadius.tile, depth: .tile).surface, CGSize(width: 118, height: 178)),
            ("crtStrip", CRTGlass(radius: 10, depth: .strip).surface, CGSize(width: 48, height: 48)),
        ]

        // Cold misses across 10 real screen surfaces.
        let (missStats, missCheck) = try measure(warmup: 1, runs: 7) {
            let cache = PublicSurfaceRasterCache()
            var acc = 0
            for (_, surface, size) in surfaces {
                let img = try #require(cache.image(for: surface, size: size, scale: 3, environment: env))
                acc &+= img.width &+ img.height
            }
            return acc
        }
        #expect(missCheck > 0)
        print(missStats.line("SurfaceCache_10ColdMisses", work: "10 real surfaces @3x"))

        // Warm hits (10,000 lookups).
        let warmCache = PublicSurfaceRasterCache()
        for (_, surface, size) in surfaces {
            _ = try #require(warmCache.image(for: surface, size: size, scale: 3, environment: env))
        }
        let (hitStats, hitCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<1_000 {
                for (_, surface, size) in surfaces {
                    if let img = warmCache.image(for: surface, size: size, scale: 3, environment: env) {
                        acc &+= img.width
                    }
                }
            }
            return acc
        }
        #expect(hitCheck > 0)
        print(hitStats.line("SurfaceCache_10kWarmHits", work: "10,000 cache hits (env)"))

        let (traitStats, traitCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<1_000 {
                for (_, surface, size) in surfaces {
                    if let img = warmCache.image(for: surface, size: size, scale: 3,
                                                 colorScheme: .dark, contrast: .standard) {
                        acc &+= img.width
                    }
                }
            }
            return acc
        }
        #expect(traitCheck > 0)
        print(traitStats.line("SurfaceCache_10kTraitHits", work: "10,000 trait-keyed hits"))
    }

    @Test func crtGlassGridRenderingBeforeVsCached() throws {
        let tileGlass = CRTGlass(radius: PublicRadius.tile, depth: .tile)
        let tileSize = CGSize(width: 118, height: 178)
        let env = EnvironmentValues()

        // Uncached live Canvas path (30 grid tiles rendered individually).
        let (liveStats, liveCheck) = try measure(warmup: 1, runs: 5) {
            var acc = 0
            for _ in 0..<30 {
                let renderer = ImageRenderer(content: tileGlass.surface.canvas.frame(width: tileSize.width, height: tileSize.height))
                renderer.scale = 3
                let img = try #require(renderer.cgImage)
                acc &+= img.width
            }
            return acc
        }
        #expect(liveCheck > 0)
        print(liveStats.line("CRTGlass_30Tiles_LiveCanvas", work: "30 x 118x178 @3x live blur"))

        // Cached raster path (1 miss + 29 hits).
        let (cachedStats, cachedCheck) = try measure(warmup: 1, runs: 7) {
            let cache = PublicSurfaceRasterCache()
            var acc = 0
            for _ in 0..<30 {
                let img = try #require(cache.image(for: tileGlass.surface, size: tileSize, scale: 3, environment: env))
                acc &+= img.width
            }
            return acc
        }
        #expect(cachedCheck > 0)
        print(cachedStats.line("CRTGlass_30Tiles_RasterCache", work: "1 miss + 29 hits @3x"))
    }

    @Test func imageCacheDiskDecodeAndFramedCrop() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "dk-bench-\(UUID())", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let png = try Self.makePNG(width: 512, height: 512)
        let urls = (0..<16).map { URL(string: "https://bench.example.invalid/art-\($0).png")! }

        // Pre-populate disk files using the cache's own disk naming.
        let cache = PublicImageCache(directory: dir, maxMemoryEntries: 128, maxMemoryBytes: 64 * 1024 * 1024,
                                     maxDiskBytes: 64 * 1024 * 1024)
        for url in urls {
            let name = Self.sha256Hex(url.absoluteString)
            try png.write(to: dir.appending(path: name + ".img"))
        }

        let (decodeStats, decodeCheck) = try await measureAsync(warmup: 1, runs: 7) {
            await cache.clearMemory()
            var acc = 0
            for url in urls {
                let img = try #require(await cache.image(for: url, maxPixelSize: 384))
                acc &+= img.width
            }
            return acc
        }
        #expect(decodeCheck > 0)
        print(decodeStats.line("ImageCache_16DiskDecodes", work: "16 x 512->384px from disk"))

        let canvas = try #require(PublicPixelSize(CGSize(width: 118, height: 178), scale: 3))
        let (frameStats, frameCheck) = try await measureAsync(warmup: 1, runs: 7) {
            await cache.clearMemory()
            var acc = 0
            for url in urls {
                let img = try #require(await cache.framedImage(for: url, canvas: canvas, framing: "tile", fade: .overhang) { src in
                    let scale = max(CGFloat(canvas.width) / src.width, CGFloat(canvas.height) / src.height)
                    return CGRect(x: (CGFloat(canvas.width) - src.width * scale) / 2, y: 0,
                                  width: src.width * scale, height: src.height * scale)
                })
                acc &+= img.width
            }
            return acc
        }
        #expect(frameCheck > 0)
        print(frameStats.line("ImageCache_16DiskFramed", work: "16 x 354x534 framed+fade"))
    }

    @Test func gameDrawerScanlineRendering() throws {
        let size = CGSize(width: 393, height: 852)
        let canvas = Canvas { context, size in
            var lines = Path()
            for y in stride(from: 0.0, to: size.height, by: 2) {
                lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.5))
            }
            context.fill(lines, with: .color(PublicColor.white.opacity(0.024)))
        }
        .frame(width: size.width, height: size.height)

        let (canvasStats, canvasCheck) = try measure(warmup: 1, runs: 7) {
            var acc = 0
            for _ in 0..<10 {
                let renderer = ImageRenderer(content: canvas)
                renderer.scale = 3
                let img = try #require(renderer.cgImage)
                acc &+= img.width
            }
            return acc
        }
        #expect(canvasCheck > 0)
        print(canvasStats.line("GameDrawer_Scanlines_10Frames", work: "10 x 393x852 @3x 426-rect Canvas"))

        let tile = try #require(GameDrawerGround.scanlineTile(scale: 3))
        let tiledView = Image(decorative: tile, scale: 3)
            .resizable(resizingMode: .tile)
            .frame(width: size.width, height: size.height)
        let (tiledStats, tiledCheck) = try measure(warmup: 1, runs: 7) {
            var acc = 0
            for _ in 0..<10 {
                let renderer = ImageRenderer(content: tiledView)
                renderer.scale = 3
                let img = try #require(renderer.cgImage)
                acc &+= img.width
            }
            return acc
        }
        #expect(tiledCheck > 0)
        print(tiledStats.line("GameDrawer_TiledImg_10Frames", work: "10 x 393x852 @3x tiled 64x32pt CGImage"))

        // Verify pixel-for-pixel parity between the tiled scanline image and the original 426-rect Canvas.
        let sampleSize = CGSize(width: 20, height: 24)
        let refRenderer = ImageRenderer(content: Canvas { context, size in
            var lines = Path()
            for y in stride(from: 0.0, to: size.height, by: 2) {
                lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.5))
            }
            context.fill(lines, with: .color(PublicColor.white.opacity(0.024)))
        }.frame(width: sampleSize.width, height: sampleSize.height))
        refRenderer.scale = 3
        let tiledRenderer = ImageRenderer(content: Image(decorative: tile, scale: 3)
            .resizable(resizingMode: .tile)
            .frame(width: sampleSize.width, height: sampleSize.height))
        tiledRenderer.scale = 3
        let refBytes = try Self.rgbaBytes(try #require(refRenderer.cgImage))
        let tiledBytes = try Self.rgbaBytes(try #require(tiledRenderer.cgImage))
        #expect(refBytes == tiledBytes)
    }

    @Test func edgeFadeFastMaskMatchesReferencePixelForPixel() throws {
        let fade = PublicEdgeFade.overhang
        let width = 120
        let height = 160
        let visible = CGRect(x: -10, y: 8, width: 140, height: 144)
        let mask = try #require(fade.renderClipMask(width: width, height: height, pixelCount: width * height,
                                                    area: visible.intersection(CGRect(x: 0, y: 0, width: width, height: height))))
        let provider = try #require(mask.dataProvider)
        let cfData = try #require(provider.data)
        let bytes = cfData as Data
        #expect(bytes.count == width * height)

        let area = visible.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        for row in 0..<height {
            let y = (CGFloat(row) + 0.5 - area.minY) / area.height
            for col in 0..<width {
                let x = (CGFloat(col) + 0.5 - area.minX) / area.width
                let expected: UInt8
                if (0...1).contains(x), (0...1).contains(y) {
                    let a = min(1, max(0, fade.alpha(x: x, y: y)))
                    expected = UInt8((a * 255).rounded())
                } else {
                    expected = 0
                }
                #expect(bytes[row * width + col] == expected, "Mismatch at (\(col), \(row))")
            }
        }
    }

    @Test func crtGlassCachesAllStaticDepthsAndOptsOutWhenMorphing() {
        for depth in [CRTDepth.strip, .tile, .card, .hero, .deck] {
            #expect(CRTGlass(radius: 12, depth: depth).cached == true)
            #expect(CRTGlass(radius: 12, depth: depth, cached: false).cached == false)
        }
    }

    @Test func activityGridFastISODateMatchesFoundationAcrossEdgeCases() throws {
        let samples = ["2024-02-29", "2025-12-31", "2026-01-01", "2026-06-15", "2026-02-30", "First day",
                       "1999-01-01", "1500-03-01"]
        let iso = Date.ISO8601FormatStyle().year().month().day()
        let fmt = Date.FormatStyle(date: .complete, time: .omitted, timeZone: .gmt)
        for id in samples {
            let action = ActivityGridDayAction(day: ActivityDay(id: id, level: .full), isSelected: false) {}
            let expectedDate: String
            if let parsed = try? iso.parse(id) {
                expectedDate = parsed.formatted(fmt)
            } else {
                expectedDate = id
            }
            #expect(action.label == "\(expectedDate), Full daily")
        }
    }

    @Test func remoteImageKnownSizeUpgradesResolutionWhenTargetGrows() {
        let urlA = URL(string: "https://bench.example.invalid/wengine-a.png")!
        let urlB = URL(string: "https://bench.example.invalid/wengine-b.png")!

        // Initial load at Ledger bucket (128px) must fetch 128px.
        #expect(PublicRemoteImage<EmptyView>.loadPixelsToFetch(
            url: urlA, targetPixels: 128, hasCached: false, loadedURL: nil, loadedPixelSize: 0
        ) == 128)
        // Once loaded at 128px, steady-state skips fetch.
        #expect(PublicRemoteImage<EmptyView>.loadPixelsToFetch(
            url: urlA, targetPixels: 128, hasCached: false, loadedURL: urlA, loadedPixelSize: 128
        ) == 0)
        // Growing to Gallery bucket (320px) without a 320px cache hit must upgrade instead of staying blurry.
        #expect(PublicRemoteImage<EmptyView>.loadPixelsToFetch(
            url: urlA, targetPixels: 320, hasCached: false, loadedURL: urlA, loadedPixelSize: 128
        ) == 320)
        // Once upgraded to 320px (or served from memory cache), no fetch is needed; shrinking keeps the sharper image.
        #expect(PublicRemoteImage<EmptyView>.loadPixelsToFetch(
            url: urlA, targetPixels: 320, hasCached: false, loadedURL: urlA, loadedPixelSize: 320
        ) == 0)
        #expect(PublicRemoteImage<EmptyView>.loadPixelsToFetch(
            url: urlA, targetPixels: 128, hasCached: false, loadedURL: urlA, loadedPixelSize: 320
        ) == 0)
        #expect(PublicRemoteImage<EmptyView>.loadPixelsToFetch(
            url: urlA, targetPixels: 320, hasCached: true, loadedURL: urlA, loadedPixelSize: 128
        ) == 0)
        // Switching to a new URL requires fetching unless already cached at targetPixels; nil URL fetches nothing.
        #expect(PublicRemoteImage<EmptyView>.loadPixelsToFetch(
            url: urlB, targetPixels: 128, hasCached: false, loadedURL: urlA, loadedPixelSize: 320
        ) == 128)
        #expect(PublicRemoteImage<EmptyView>.loadPixelsToFetch(
            url: urlB, targetPixels: 128, hasCached: true, loadedURL: urlA, loadedPixelSize: 320
        ) == 0)
        #expect(PublicRemoteImage<EmptyView>.loadPixelsToFetch(
            url: nil, targetPixels: 320, hasCached: false, loadedURL: urlA, loadedPixelSize: 320
        ) == 0)
    }

    #if os(iOS)
    @Test func surfaceRasterCacheResolvesHighContrastColorsDistinctly() throws {
        let dynamicColor = Color(uiColor: UIColor { traits in
            traits.accessibilityContrast == .high ? .white : .black
        })
        let surface = PublicSurface(shape: .rounded(0), paints: [.solid(dynamicColor)], shadows: [])
        let cache = PublicSurfaceRasterCache()
        let size = CGSize(width: 12, height: 12)

        let standardImg = try #require(cache.image(for: surface, size: size, scale: 2,
                                                   colorScheme: .dark, contrast: .standard))
        let increasedImg = try #require(cache.image(for: surface, size: size, scale: 2,
                                                    colorScheme: .dark, contrast: .increased))
        let standardBytes = try Self.rgbaBytes(standardImg)
        let increasedBytes = try Self.rgbaBytes(increasedImg)
        #expect(standardBytes != increasedBytes)
        // Center pixel: dark (0,0,0) for standard contrast vs bright (255,255,255) for increased contrast.
        let center = (standardImg.height / 2 * standardImg.width + standardImg.width / 2) * 4
        #expect(standardBytes[center] < 16)
        #expect(increasedBytes[center] > 239)

        // Subsequent warm hits must keep each contrast variant isolated in fastKeys.
        let warmStandard = try #require(cache.image(for: surface, size: size, scale: 2,
                                                    colorScheme: .dark, contrast: .standard))
        let warmIncreased = try #require(cache.image(for: surface, size: size, scale: 2,
                                                     colorScheme: .dark, contrast: .increased))
        #expect(warmStandard === standardImg)
        #expect(warmIncreased === increasedImg)
    }
    #endif

    private static func rgbaBytes(_ image: CGImage) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try #require(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
                                         bytesPerRow: image.width * 4, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }

    private static func makeSixMonthActivityGrid() -> [ActivityMonth] {
        let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun"]
        let daysPerMonth = [31, 28, 31, 30, 31, 30]
        var months: [ActivityMonth] = []
        for (mIdx, count) in daysPerMonth.enumerated() {
            var columns: [[ActivityDay?]] = []
            var col: [ActivityDay?] = []
            for d in 1...count {
                let mStr = mIdx + 1 < 10 ? "0\(mIdx + 1)" : "\(mIdx + 1)"
                let dStr = d < 10 ? "0\(d)" : "\(d)"
                let id = "2026-\(mStr)-\(dStr)"
                let level: ActivityDay.Level = (d % 5 == 0) ? .partial : .full
                col.append(ActivityDay(id: id, level: level, milestone: d == 15, isToday: mIdx == 5 && d == 30))
                if col.count == 7 {
                    columns.append(col)
                    col = []
                }
            }
            if !col.isEmpty {
                while col.count < 7 { col.append(nil) }
                columns.append(col)
            }
            months.append(ActivityMonth(name: monthNames[mIdx], columns: columns))
        }
        return months
    }

    private static func makePNG(width: Int, height: Int) throws -> Data {
        let space = CGColorSpaceCreateDeviceRGB()
        let ctx = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                         bytesPerRow: width * 4, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(srgbRed: 0.25, green: 0.55, blue: 0.85, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let img = try #require(ctx.makeImage())
        return try #require(PublicImageCache.pngData(from: img))
    }

    private static func sha256Hex(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
