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
        for fade in [PublicEdgeFade.endgameCard, .endgameCeremony] {
            let mask = LinearGradient(stops: fade == .endgameCard
                ? [.init(color: .clear, location: 0), .init(color: .black, location: 0.38)]
                : [.init(color: .clear, location: 0), .init(color: .black, location: 0.22),
                   .init(color: .black, location: 0.78), .init(color: .clear, location: 1)],
                startPoint: .leading, endPoint: .trailing)
            for cached in [false, true] {
                let url = try writePNG()
                defer { try? FileManager.default.removeItem(at: url) }
                let cache = PublicImageCache.shared
                let art = PublicFramedImage(url, framing: "boss", fade: fade, knownSize: size) { _, _ in
                    CGRect(x: -20, y: 0, width: 80, height: 40)
                } placeholder: { EmptyView() }
                if !cached { _ = try #require(await cache.image(for: url, maxPixelSize: 1536)) }
                for direction in [LayoutDirection.leftToRight, .rightToLeft] {
                    if cached {
                        let resolved = fade.resolved(rightToLeft: direction == .rightToLeft)
                        _ = try #require(await cache.framedImage(for: url, canvas: canvas, framing: "boss", fade: resolved) { _ in
                            CGRect(x: -20, y: 0, width: 80, height: 40)
                        })
                        #expect(cache.cachedImage(for: url, maxPixelSize: 1536) == nil)
                    }
                    for x: CGFloat in [4, 35] {
                        let reference = try render(mask.environment(\.layoutDirection, direction), x: x)[3]
                        let actual = try render(art.environment(\.layoutDirection, direction), x: x)[3]
                        #expect(abs(Int(actual) - Int(reference)) <= 2, "\(direction) x=\(x), cached=\(cached), \(actual) vs \(reference)")
                    }
                }
            }
        }
    }

    private func render(_ view: some View, x: CGFloat = 20) throws -> [UInt8] {
        let renderer = ImageRenderer(content: view.frame(width: 40, height: 40).environment(\.displayScale, 1))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let context = try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: -x, y: -CGFloat(image.height - 1 - 20), width: CGFloat(image.width),
                                       height: CGFloat(image.height)))
        let pixel = try #require(context.data)
        return withExtendedLifetime(context) {
            Array(UnsafeBufferPointer(start: pixel.assumingMemoryBound(to: UInt8.self), count: 4))
        }
    }

    private func writePNG() throws -> URL {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 64 * 4,
                                             space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 230 / 255, green: 40 / 255, blue: 30 / 255, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let image = try #require(context.makeImage())
        let data = try #require(PublicImageCache.pngData(from: image))
        let url = FileManager.default.temporaryDirectory.appending(path: "framed-\(UUID()).png")
        try data.write(to: url)
        return url
    }
}
