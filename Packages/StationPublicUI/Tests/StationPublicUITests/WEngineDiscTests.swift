import CoreGraphics
import Foundation
import ImageIO
import StationCore
import StationDesignKit
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import StationPublicUI

struct WEngineDiscTests {
    @Test func pagingResetsPlaybackButResolvingTheItemIconDoesNot() throws {
        let engine = try #require(PublicCatalog.bundled.wEngine(14137))
        let other = try #require(PublicCatalog.bundled.wEngine(13019))
        let first = WEngineDiscArt(engine: engine, fallback: nil, name: engine.name)
        let resolved = WEngineDiscArt(engine: engine, fallback: engine.icon, name: engine.name)
        let next = WEngineDiscArt(engine: other, fallback: other.icon, name: other.name)
        #expect(first.source == resolved.source)
        #expect(first.source != next.source)
        #expect(first.itemIcon == engine.icon)
        let iconOnly = WEngineDiscArt(engine: nil, fallback: engine.icon, name: engine.name)
        let otherIcon = WEngineDiscArt(engine: nil, fallback: other.icon, name: other.name)
        #expect(iconOnly.source != first.source)
        #expect(iconOnly.source != otherIcon.source)
    }

    @Test func fallbackRetainsOnlyTheMatchingIconOnRetry() throws {
        let a = try #require(PublicCatalog.bundled.wEngine(14137)?.icon)
        let b = try #require(PublicCatalog.bundled.wEngine(13019)?.icon)
        let source = try #require(CGImageSourceCreateWithData(try twoFrameGIF() as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        var frame = WEngineDiscArt.Frame.icon(a, image)
        frame.received(nil, for: a)
        guard case .icon(_, let retained) = frame.displayed(for: a) else { Issue.record("Lost icon"); return }
        #expect(retained === image)
        guard case .loading = frame.displayed(for: b) else { Issue.record("Stale icon"); return }
        frame.received(nil, for: b)
        guard case .initials = frame.displayed(for: b) else { Issue.record("Expected initials"); return }
    }

    @Test(arguments: [true, false])
    func centersTheRimWithAsymmetricPadding(transparent: Bool) throws {
        let context = try #require(CGContext(data: nil, width: 120, height: 114, bitsPerComponent: 8, bytesPerRow: 0,
                                            space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0.11, green: 0.12, blue: 0.11, alpha: transparent ? 0 : 1)
        context.fill(CGRect(x: 0, y: 0, width: 120, height: 114))
        context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        context.fillEllipse(in: CGRect(x: 15, y: 4, width: 100, height: 100))
        context.fill(CGRect(x: 1, y: 57, width: 1, height: 1))
        let image = try #require(context.makeImage())
        // CGImage crops from the top, whereas the drawing origin is at the bottom.
        #expect(WEngineDiscCrop.rect(image) == CGRect(x: 16, y: 11, width: 98, height: 98))
    }

    @Test func aBlankFrameDoesNotTriggerAZoom() throws {
        let context = try #require(CGContext(data: nil, width: 80, height: 80, bitsPerComponent: 8, bytesPerRow: 0,
                                            space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        #expect(WEngineDiscCrop.rect(image) == nil)
    }

    @Test func theFirstCropStaysFixedAcrossLoops() async throws {
        let bytes = try twoFrameGIF()
        let measurements = Mutex(0)
        let widths = await Task { @MainActor in
            var widths: [Int] = []
            await PublicAnimatedFrames.play(bytes: bytes, maxPixels: 8, animated: true, firstFrameCrop: { _ in
                measurements.withLock { $0 += 1 }
                return CGRect(x: 1, y: 1, width: 6, height: 6)
            }) { image in
                widths.append(image.width)
                if widths.count == 3 { withUnsafeCurrentTask { $0?.cancel() } }
            }
            return widths
        }.value
        #expect(widths == [6, 6, 6])
        #expect(measurements.withLock { $0 } == 1)
    }

    @Test func loopsAtTheFirstFrameAndStopsOnCancellation() async throws {
        let bytes = try twoFrameGIF()
        let frames = await capture(bytes, animated: true, limit: 3)
        try #require(frames.count == 3)
        #expect(frames[0] != frames[1])
        #expect(frames[0] == frames[2])
        let poster = await capture(bytes, animated: false, limit: 2)
        #expect(poster == [frames[0]])
    }

    @Test func unreadableDataYieldsNoFramesForTheFallback() async {
        let frames = await capture(Data("not an image".utf8), animated: true, limit: 1)
        #expect(frames.isEmpty)
    }

    /// Opt in with TEST_RUNNER_STATION_LIVE_WENGINE=1 for the iOS test host.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["STATION_LIVE_WENGINE"] == "1"))
    func decodesLiveHoYoWikiDiscs() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let artwork = CodexArtwork(cacheDirectory: directory)
        // Qingming Birdcage has an English GIF. Cauldron of Clarity has a Japanese WebP.
        for id in [14137, 13019, 13101, 14134, 13005] {
            let engine = try #require(PublicCatalog.bundled.wEngine(id))
            let disc = try await artwork.wEngineDisc(for: engine)
            let asset = try #require(disc)
            #expect(asset.url != engine.icon)
            let source = try #require(CGImageSourceCreateWithData(asset.bytes as CFData, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            let crop = try #require(WEngineDiscCrop.rect(image))
            #expect(crop.width == crop.height)
            if id == 14134 { #expect((0.81...0.85).contains(crop.width / CGFloat(image.width))) }
            if id == 13005 { #expect((0.88...0.93).contains(crop.width / CGFloat(image.width))) }
            let frames = await capture(asset.bytes, animated: true, limit: 12)
            #expect(Set(frames).count > 1)
        }
    }

    private func capture(_ bytes: Data, animated: Bool, limit: Int) async -> [Data] {
        await Task { @MainActor in
            var frames: [Data] = []
            await PublicAnimatedFrames.play(bytes: bytes, maxPixels: 80, animated: animated) { image in
                frames.append(image.dataProvider?.data as Data? ?? Data())
                if frames.count >= limit { withUnsafeCurrentTask { $0?.cancel() } }
            }
            return frames
        }.value
    }

    private func twoFrameGIF() throws -> Data {
        let bytes = NSMutableData()
        let gif = try #require(CGImageDestinationCreateWithData(bytes, UTType.gif.identifier as CFString, 2, nil))
        let context = try #require(CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        for channel in [CGFloat(0), 1] {
            context.setFillColor(red: channel, green: 0, blue: 1 - channel, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
            let frame = try #require(context.makeImage())
            CGImageDestinationAddImage(gif, frame, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.04]] as CFDictionary)
        }
        try #require(CGImageDestinationFinalize(gif))
        return bytes as Data
    }
}
