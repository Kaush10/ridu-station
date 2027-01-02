import SwiftUI
import Testing
@testable import StationDesignKit

struct PublicSurfacePerfTests {
    #if os(macOS)
    @Test func oneRasterDoesNotRetainEveryEquivalentColorProvider() throws {
        let cache = PublicSurfaceRasterCache(countLimit: 2)
        let providers = NSHashTable<NSColor>.weakObjects()
        for _ in 0..<32 {
            try autoreleasepool {
                let color = NSColor(name: nil) { _ in .black }
                providers.add(color)
                let surface = PublicSurface(shape: .capsule, paints: [.solid(Color(nsColor: color))])
                _ = try #require(cache.image(for: surface, size: CGSize(width: 16, height: 16), scale: 2,
                                             colorScheme: .dark, contrast: .standard))
            }
        }
        #expect(cache.counts.hits == 31)
        #expect(providers.allObjects.count <= 4)
    }
    #endif

    @Test func todayRailSharesOneGlassRasterAcrossAllEventCovers() throws {
        let cache = PublicSurfaceRasterCache()
        let size = CGSize(width: 268, height: 136)
        let environment = EnvironmentValues()
        func screen() -> CGImage? {
            let glass = CRTGlass(radius: 14, depth: .card)
            return cache.image(for: glass.surface, size: size, scale: 3, environment: environment)
        }
        let first = try #require(screen())
        for _ in 1..<6 { #expect(screen() === first) }
        #expect(cache.counts.misses == 1)
        #expect(cache.counts.hits == 5)
    }

    @Test func coverSlabCastsPapersSevenShadows() {
        let size = CGSize(width: 370, height: 136)
        let cover = PublicSlabBacking(cornerRadius: 28, contact: true).rasterLayers(in: size, scale: 3)
        let seven: [PublicShadow] = [.outer(0, 0, 0, 1, 0x000000FF), .outer(0, 2, 3, 0, 0x000000B3),
                                     .outer(0, 6, 12, 0, 0x00000080), .outer(0, 16, 30, -12, 0x000000CC)]
        #expect(cover.outer.surface.shadows == seven)
        #expect(cover.inner.surface.shadows.count == 3)
        let plain = PublicSlabBacking(cornerRadius: 28).rasterLayers(in: size, scale: 3)
        let five: [PublicShadow] = [.outer(0, 0, 0, 1, 0x000000FF), .outer(0, 16, 30, -12, 0x000000CC)]
        #expect(plain.outer.surface.shadows == five)
    }

    @Test(arguments: [393.0, 402.0])
    func broadcastSlabCachesAtPhoneWidth(phoneWidth: CGFloat) throws {
        let cache = PublicSurfaceRasterCache()
        let backing = PublicSlabBacking(cornerRadius: 28)
        let size = CGSize(width: phoneWidth - 2 * PublicMetric.gutter, height: 400)
        let layers = backing.rasterLayers(in: size, scale: 3)
        let taller = backing.rasterLayers(in: CGSize(width: size.width, height: 500), scale: 3)
        let environment = EnvironmentValues()
        for (layer, resized) in [(layers.outer, taller.outer), (layers.inner, taller.inner)] {
            let image = try #require(cache.image(for: layer.surface, size: layer.size, scale: 3, environment: environment))
            #expect(image.height < 1_200)
            #expect(cache.image(for: resized.surface, size: resized.size, scale: 3, environment: environment) === image)
        }
        #expect(cache.counts.hits == 2)
        #expect(cache.counts.misses == 2)
        #expect(cache.counts.oversizedFallbacks == 0)
    }

    @Test(arguments: [
        PublicShadow.inset(5, -3, 2, 1, 0x00000099),
        .inset(-5, 3, 0, 22, 0x00000099),
        .inset(8, 7, 3, -20, 0x00000099),
    ])
    func evenOddRingMatchesSubtractionInsideTheSurface(shadow: PublicShadow) {
        let rect = CGRect(x: 12, y: 20, width: 50, height: 32)
        let shapes: [PublicShape] = [.corners(5, 9, 3, 7), .continuous(10), .rounded(999)]
        for shape in shapes {
            let outline = shape.path(in: rect)
            let hole = shape.path(in: rect.offsetBy(dx: shadow.x, dy: shadow.y), grow: -shadow.spread)
            let expected = Path(rect.insetBy(dx: -100, dy: -100)).subtracting(hole)
            let ring = PublicDraw.insetShadowRing(in: rect, shape: shape, shadow: shadow)
            for x in stride(from: 12, to: 62, by: 2) {
                for y in stride(from: 20, to: 52, by: 2) {
                    let point = CGPoint(x: Double(x) + 0.31, y: Double(y) + 0.63)
                    guard outline.contains(point) else { continue }
                    let fills = ring.contains(point, eoFill: true)
                    #expect(fills == !hole.contains(point), "\(shape) at \(point)")
                    let aroundPoint = [
                        CGPoint(x: point.x - 0.5, y: point.y), CGPoint(x: point.x + 0.5, y: point.y),
                        CGPoint(x: point.x, y: point.y - 0.5), CGPoint(x: point.x, y: point.y + 0.5),
                    ]
                    // The legacy boolean operation flattens curves near the antialiased boundary.
                    if aroundPoint.allSatisfy({ hole.contains($0) == hole.contains(point) }) {
                        #expect(fills == expected.contains(point), "\(shape) at \(point)")
                    }
                }
            }
        }
    }

    @Test func repeatedRasterReusesTheImageAndKeysBySizeScaleAndResolvedStyle() throws {
        let cache = PublicSurfaceRasterCache()
        let surface = PublicSurface(shape: .rounded(4), paints: [.solid(.primary)],
                                    shadows: [.inset(0, 2, 5, 0, 0x000000BF)])
        let size = CGSize(width: 40, height: 28)
        var light = EnvironmentValues()
        light.colorScheme = .light
        var dark = light
        dark.colorScheme = .dark

        let first = try #require(cache.image(for: surface, size: size, scale: 2, environment: light))
        #expect(first.width == 80)
        #expect(first.height == 56)
        #expect(cache.image(for: surface, size: size, scale: 2, environment: light) === first)
        let higherScale = try #require(cache.image(for: surface, size: size, scale: 3, environment: light))
        let darkStyle = try #require(cache.image(for: surface, size: size, scale: 2, environment: dark))
        #expect(higherScale !== first)
        #expect(darkStyle !== first)
        let wider = CGSize(width: 41, height: 28)
        let resized = try #require(cache.image(for: surface, size: wider, scale: 2, environment: light))
        #expect(resized !== first)
        var square = surface
        square.shape = .rounded(0)
        let squareStyle = try #require(cache.image(for: square, size: size, scale: 2, environment: light))
        #expect(squareStyle !== first)
    }

    @Test func cacheEvictsTheLeastRecentlyUsedAndSkipsOversizedSurfaces() throws {
        let cache = PublicSurfaceRasterCache(countLimit: 2)
        let surface = PublicSurface.well()
        let environment = EnvironmentValues()
        func image(width: CGFloat) -> CGImage? {
            cache.image(for: surface, size: CGSize(width: width, height: 40), scale: 2, environment: environment)
        }

        let first = try #require(image(width: 40))
        let second = try #require(image(width: 50))
        #expect(image(width: 40) === first)
        _ = try #require(image(width: 60))
        #expect(image(width: 40) === first)
        let rebuilt = try #require(image(width: 50))
        #expect(rebuilt !== second)
        #expect(image(width: 100_000) == nil)
        #expect(cache.counts.hits == 2)
        #expect(cache.counts.misses == 4)
        #expect(cache.counts.oversizedFallbacks == 1)
    }

    @Test func rasterLayerClampsZeroNegativeAndNonFiniteScaleAndGeometry() {
        let surface = PublicSurface.slab()
        let baseline = PublicSlabBacking.RasterLayer(surface: surface, size: CGSize(width: 300, height: 200), radius: 24, scale: 1)
        for badScale in [0, -2, CGFloat.nan, CGFloat.infinity, -CGFloat.infinity] as [CGFloat] {
            let layer = PublicSlabBacking.RasterLayer(surface: surface, size: CGSize(width: 300, height: 200),
                                                      radius: 24, scale: badScale)
            #expect(layer.size == baseline.size)
            #expect(layer.caps == baseline.caps)
        }

        let degenerateSizes = [
            CGSize(width: CGFloat.nan, height: CGFloat.nan),
            CGSize(width: CGFloat.infinity, height: CGFloat.infinity),
            CGSize(width: -40, height: -20),
        ]
        for size in degenerateSizes {
            let layer = PublicSlabBacking.RasterLayer(surface: surface, size: size, radius: .nan, scale: 0)
            #expect(layer.size.width.isFinite && layer.size.width >= 0)
            #expect(layer.size.height.isFinite && layer.size.height >= 0)
            #expect(layer.caps.top.isFinite && layer.caps.leading.isFinite)
            #expect(layer.caps.bottom.isFinite && layer.caps.trailing.isFinite)
        }
    }

    @Test func rasterCacheRejectsNonFiniteRequestsAndOverflowingByteCounts() {
        let limit = 4 * 1_024 * 1_024
        #expect(PublicSurfaceRasterCache.validatedByteCount(bytesPerRow: Int.max, height: 2, limit: limit) == nil)
        #expect(PublicSurfaceRasterCache.validatedByteCount(bytesPerRow: -64, height: 10, limit: limit) == nil)
        #expect(PublicSurfaceRasterCache.validatedByteCount(bytesPerRow: 64, height: -10, limit: limit) == nil)
        #expect(PublicSurfaceRasterCache.validatedByteCount(bytesPerRow: 4_096, height: 2_048, limit: limit) == nil)
        #expect(PublicSurfaceRasterCache.validatedByteCount(bytesPerRow: 256, height: 128, limit: limit) == 32_768)

        let cache = PublicSurfaceRasterCache()
        let surface = PublicSurface.well()
        let environment = EnvironmentValues()
        #expect(cache.image(for: surface, size: CGSize(width: CGFloat.infinity, height: 40), scale: 2, environment: environment) == nil)
        #expect(cache.image(for: surface, size: CGSize(width: CGFloat.nan, height: 40), scale: 2, environment: environment) == nil)
        #expect(cache.image(for: surface, size: CGSize(width: 40, height: 40), scale: .infinity, environment: environment) == nil)
        #expect(cache.image(for: surface, size: CGSize(width: 40, height: 40), scale: 0, environment: environment) == nil)
        #expect(cache.image(for: surface, size: CGSize(width: CGFloat.greatestFiniteMagnitude, height: 40), scale: 2,
                            environment: environment) == nil)
        #expect(cache.counts.oversizedFallbacks == 1)
    }

    @Test func pointerKeySeparatesMutatedArraysAndEvictedEntries() throws {
        let cache = PublicSurfaceRasterCache(countLimit: 2)
        let size = CGSize(width: 24, height: 24)
        let environment = EnvironmentValues()
        var surface = PublicSurface(shape: .rounded(6), paints: [.solid(Color(rgba: 0xFF0000FF))],
                                    shadows: [.inset(0, 1, 2, 0, 0x00000080)])
        let first = try #require(cache.image(for: surface, size: size, scale: 2, environment: environment))
        #expect(cache.image(for: surface, size: size, scale: 2, environment: environment) === first)

        var mutated = surface
        mutated.paints[0] = .solid(Color(rgba: 0x00FF00FF))
        let second = try #require(cache.image(for: mutated, size: size, scale: 2, environment: environment))
        #expect(second !== first)
        #expect(cache.image(for: surface, size: size, scale: 2, environment: environment) === first)

        var thirdSurface = surface
        thirdSurface.shadows[0] = .inset(0, 2, 4, 0, 0x000000CC)
        _ = try #require(cache.image(for: thirdSurface, size: size, scale: 2, environment: environment))
        let rebuiltSecond = try #require(cache.image(for: mutated, size: size, scale: 2, environment: environment))
        #expect(rebuiltSecond !== second)

        surface.shape = .rounded(.nan)
        let nanFirst = try #require(cache.image(for: surface, size: size, scale: 2, environment: environment))
        let nanSecond = try #require(cache.image(for: surface, size: size, scale: 2, environment: environment))
        #expect(nanFirst.width == nanSecond.width)
    }

    @Test func directMappedL1CacheIsolatesTraitsAndRespectsEviction() throws {
        let cache = PublicSurfaceRasterCache(countLimit: 2)
        let size = CGSize(width: 20, height: 20)
        let s1 = PublicSurface(shape: .rounded(10), paints: [.solid(.primary)])
        let s2 = PublicSurface.well()
        let s3 = PublicSurface(shape: .rounded(10), paints: [.solid(Color(rgba: 0x336699FF))],
                               shadows: [.inset(0, 1, 2, 0, 0x00000080)])

        let imgDark = try #require(cache.image(for: s1, size: size, scale: 2, colorScheme: .dark, contrast: .standard))
        #expect(cache.image(for: s1, size: size, scale: 2, colorScheme: .dark, contrast: .standard) === imgDark)
        let imgLight = try #require(cache.image(for: s1, size: size, scale: 2, colorScheme: .light, contrast: .standard))
        #expect(imgLight !== imgDark)
        #expect(cache.image(for: s1, size: size, scale: 2, colorScheme: .light, contrast: .standard) === imgLight)
        _ = try #require(cache.image(for: s2, size: size, scale: 2, colorScheme: .dark, contrast: .standard))
        _ = try #require(cache.image(for: s3, size: size, scale: 2, colorScheme: .dark, contrast: .standard))
        let rebuiltDark = try #require(cache.image(for: s1, size: size, scale: 2, colorScheme: .dark, contrast: .standard))
        #expect(rebuiltDark !== imgDark)
    }
}
