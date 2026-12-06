import SwiftUI
import Testing
@testable import StationDesignKit

struct PublicSurfacePerfTests {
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
    }
}
