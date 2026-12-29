import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import Testing
@testable import StationDesignKit

@MainActor
struct PublicFramedImageTests {
    #if os(macOS)
    @Test func warmArtworkStaysVisibleOnTheFirstMorphFrame() async throws {
        let url = try writePNG()
        defer { try? FileManager.default.removeItem(at: url) }
        let cache = PublicImageCache.shared
        let canvas = try #require(PublicPixelSize(CGSize(width: 88, height: 88), scale: 3))
        _ = try #require(await cache.image(for: url, maxPixelSize: 320))
        _ = try #require(await cache.framedImage(for: url, canvas: canvas, framing: "tile") { _ in
            CGRect(x: 0, y: 0, width: 264, height: 264)
        })
        func art(side: CGFloat, live: Bool) -> some View {
            let size = CGSize(width: side, height: side)
            return HStack(spacing: 0) {
                PublicRemoteImage(url, knownSize: size) { Color.clear }
                PublicFramedImage(url, framing: "tile", live: live, knownSize: size) { _, frame in
                    CGRect(origin: .zero, size: frame)
                } placeholder: { Color.clear }
            }
            .environment(\.displayScale, 3)
        }
        _ = NSApplication.shared
        let host = NSHostingView(rootView: art(side: 88, live: false))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 176, height: 88),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        func centers() throws -> [NSColor] {
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            return try [bitmap.pixelsWide / 4, bitmap.pixelsWide * 3 / 4].map { x in
                try #require(bitmap.colorAt(x: x, y: bitmap.pixelsHigh / 2))
            }
        }
        let initial = try centers()
        #expect(initial.allSatisfy { $0.alphaComponent == 1 })
        await Task.yield()
        host.rootView = art(side: 84, live: true)
        #expect(try centers() == initial)
    }

    @Test func aCropFromAnotherFrameKeepsItsProportionsWhileTheMorphLoadsItsSource() async throws {
        let url = try writePNG(height: 128, lowerHalf: CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        defer { try? FileManager.default.removeItem(at: url) }
        let cache = PublicImageCache.shared
        let tile = CGSize(width: 40, height: 80)
        let canvas = try #require(PublicPixelSize(tile, scale: 1))
        _ = try #require(await cache.framedImage(for: url, canvas: canvas, framing: "tile") { _ in
            CGRect(origin: .zero, size: tile)
        })
        #expect(cache.cachedImage(for: url, maxPixelSize: 1536) == nil)
        func art(_ size: CGSize, live: Bool) -> some View {
            PublicFramedImage(url, framing: "tile", live: live, knownSize: size) { _, frame in
                CGRect(origin: .zero, size: frame)
            } placeholder: { Color.clear }
                .environment(\.displayScale, 1)
                .frame(width: 40, height: 80, alignment: .top)
        }
        _ = NSApplication.shared
        let host = NSHostingView(rootView: art(tile, live: false))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: tile), styleMask: .borderless, backing: .buffered,
                              defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        /// Whether the art is red, the top half of the file, `y` points below its top.
        func isTopHalf(_ y: CGFloat) throws -> Bool {
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let color = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: Int(y / 80 * CGFloat(bitmap.pixelsHigh))))
            try #require(color.alphaComponent == 1)
            return color.redComponent > color.blueComponent
        }
        #expect(try isTopHalf(30))
        #expect(try !isTopHalf(50))
        await Task.yield()
        // The row's square frame crops the tile. Squeezing the tile into it would bring the blue half up to 20 pt.
        host.rootView = art(CGSize(width: 40, height: 40), live: true)
        #expect(try isTopHalf(30))
    }
    #endif

    @Test func aLiveFrameDrawsASourceAlreadyInMemoryOnItsFirstPass() async throws {
        let url = try writePNG()
        defer { try? FileManager.default.removeItem(at: url) }
        _ = try #require(await PublicImageCache.shared.image(for: url, maxPixelSize: 1536))

        let drawn = try render(PublicFramedImage(url, framing: "live-test", live: true) { _, frame in
            CGRect(origin: .zero, size: frame)
        } placeholder: {
            Color.clear
        })
        #expect(drawn == [230, 40, 30, 255])
    }

    @Test func knownSizeUsesTheSameCropOriginAsMeasuredArt() async throws {
        let url = try writePNG()
        defer { try? FileManager.default.removeItem(at: url) }
        _ = try #require(await PublicImageCache.shared.image(for: url, maxPixelSize: 1536))
        for size in [nil, CGSize(width: 40, height: 40)] {
            let drawn = try render(PublicFramedImage(url, framing: "crop", live: true, knownSize: size) { _, _ in
                CGRect(x: -64, y: 0, width: 96, height: 96)
            } placeholder: {
                Color.clear
            })
            #expect(drawn == [230, 40, 30, 255])
        }
    }

    @Test func aRestingFrameDrawsItsCropAlreadyInMemoryOnItsFirstPass() async throws {
        let url = try writePNG()
        defer { try? FileManager.default.removeItem(at: url) }
        let canvas = try #require(PublicPixelSize(CGSize(width: 40, height: 40), scale: 1))
        _ = try #require(await PublicImageCache.shared.framedImage(for: url, canvas: canvas, framing: "rest-test") {
            CGRect(origin: .zero, size: CGSize(width: 40, height: 40 * $0.height / $0.width))
        })

        let drawn = try render(PublicFramedImage(url, framing: "rest-test") { _, frame in
            CGRect(origin: .zero, size: frame)
        } placeholder: {
            Color.clear
        })
        #expect(drawn == [230, 40, 30, 255])
    }

    @Test func aRestingFrameWithoutItsCropDrawsTheSourceInMemoryRatherThanNothing() async throws {
        let url = try writePNG()
        defer { try? FileManager.default.removeItem(at: url) }
        _ = try #require(await PublicImageCache.shared.image(for: url, maxPixelSize: 1536))

        let drawn = try render(PublicFramedImage(url, framing: "settled-test") { _, frame in
            CGRect(origin: .zero, size: frame)
        } placeholder: {
            Color.clear
        })
        #expect(drawn == [230, 40, 30, 255])
    }

    @Test func endgameFadeMatchesTheOriginalMaskBeforeAndAfterTheCropArrives() async throws {
        let size = CGSize(width: 40, height: 40)
        let canvas = try #require(PublicPixelSize(size, scale: 1))
        let cache = PublicImageCache.shared
        let placement = CGRect(x: -20, y: 0, width: 80, height: 40)
        for fade in [PublicEdgeFade.endgameCard, .endgameCeremony] {
            for cached in [false, true] {
                let url = try writePNG()
                defer { try? FileManager.default.removeItem(at: url) }
                if !cached { _ = try #require(await cache.image(for: url, maxPixelSize: 1536)) }
                for direction in [LayoutDirection.leftToRight, .rightToLeft] {
                    // A first render can populate its crop. Only the settled frames should reuse a key.
                    let framing = cached ? "boss" : "loading-\(direction)"
                    let resolved = fade.resolved(rightToLeft: direction == .rightToLeft)
                    if cached {
                        _ = try #require(await cache.framedImage(for: url, canvas: canvas, framing: framing,
                                                                fade: resolved) { _ in placement })
                        #expect(cache.cachedImage(for: url, maxPixelSize: 1536) == nil)
                    }
                    let art = PublicFramedImage(url, framing: framing, fade: fade, knownSize: size) { _, _ in
                        placement
                    } placeholder: { EmptyView() }
                    // Sample one frame against the intended ramp. A bare gradient's RTL behavior varies by SDK.
                    let row = try renderRow(art.environment(\.layoutDirection, direction))
                    for x in 0..<canvas.width {
                        let u = (Double(x) + 0.5) / Double(canvas.width)
                        let leading = direction == .rightToLeft ? 1 - u : u
                        let ramp = fade == .endgameCard ? leading / 0.38 : min(u, 1 - u) / 0.22
                        let expected = Int((min(1, ramp) * 255).rounded())
                        let actual = Int(row[4 * x + 3])
                        #expect(abs(actual - expected) <= 2, "\(direction) x=\(x), cached=\(cached), \(actual) vs \(expected)")
                    }
                }
            }
        }
    }

    private func render(_ view: some View) throws -> [UInt8] {
        let row = try renderRow(view)
        return Array(row[(20 * 4)..<(21 * 4)])
    }

    private func renderRow(_ view: some View) throws -> [UInt8] {
        let renderer = ImageRenderer(content: view.frame(width: 40, height: 40).environment(\.displayScale, 1))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let context = try #require(CGContext(data: nil, width: image.width, height: 1, bitsPerComponent: 8,
                                             bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: -CGFloat(image.height - 1 - 20), width: CGFloat(image.width),
                                       height: CGFloat(image.height)))
        let row = try #require(context.data)
        return withExtendedLifetime(context) {
            Array(UnsafeBufferPointer(start: row.assumingMemoryBound(to: UInt8.self), count: image.width * 4))
        }
    }

    private func writePNG(height: Int = 64, lowerHalf: CGColor? = nil) throws -> URL {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(data: nil, width: 64, height: height, bitsPerComponent: 8, bytesPerRow: 64 * 4,
                                             space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 230 / 255, green: 40 / 255, blue: 30 / 255, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 64, height: height))
        if let lowerHalf {
            context.setFillColor(lowerHalf)
            context.fill(CGRect(x: 0, y: 0, width: 64, height: height / 2))
        }
        let image = try #require(context.makeImage())
        let data = try #require(PublicImageCache.pngData(from: image))
        let url = FileManager.default.temporaryDirectory.appending(path: "framed-\(UUID()).png")
        try data.write(to: url)
        return url
    }
}
