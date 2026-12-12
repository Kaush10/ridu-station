import CoreGraphics
import Foundation
import ImageIO
import StationCore
import StationDesignKit
import Testing
import UniformTypeIdentifiers

struct WEngineDiscTests {
    @Test func loopsAtTheFirstFrameAndStopsOnCancellation() async throws {
        let bytes = try twoFrameGIF()
        let frames = await capture(bytes, animated: true, limit: 3)
        try #require(frames.count == 3)
        #expect(frames[0] != frames[1])
        #expect(frames[0] == frames[2])
        let poster = await capture(bytes, animated: false, limit: 2)
        #expect(poster == [frames[0]])
    }

    @Test func unreadableDataLeavesTheStaticIconInPlace() async {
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
        for id in [14137, 13019, 13101] {
            let engine = try #require(PublicCatalog.bundled.wEngine(id))
            let asset = try await artwork.wEngineArt(for: engine, animated: true)
            #expect(asset.url != engine.icon)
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
