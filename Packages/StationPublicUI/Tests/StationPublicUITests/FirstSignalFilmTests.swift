#if os(iOS)
import AVFoundation
@testable import StationPublicUI
import Testing
import UIKit

@MainActor
struct FirstSignalFilmTests {
    @Test func thePosterFitsTheGlassWithOrWithoutPlayback() throws {
        let poster = try #require(FirstSignalAssets.poster)
        let glass = try #require(FirstSignalAssets.glass)
        #expect(poster.size.width * glass.size.height == poster.size.height * glass.size.width)
    }

    @Test(.enabled { await FirstSignalAssets.movie != nil })
    func theFilmHasNoAudioAndMatchesItsPosterAndGlass() async throws {
        let url = try #require(FirstSignalAssets.movie)
        let film = AVURLAsset(url: url)
        let videos = try await film.loadTracks(withMediaType: .video)
        let audio = try await film.loadTracks(withMediaType: .audio)
        #expect(audio.isEmpty)
        #expect(videos.count == 1)
        let video = try #require(videos.first)
        let size = try await video.load(.naturalSize)
        let poster = try #require(FirstSignalAssets.poster)
        let glass = try #require(FirstSignalAssets.glass)
        #expect(size.width * poster.size.height == size.height * poster.size.width)
        #expect(size.width * glass.size.height == size.height * glass.size.width)
    }

    @Test(.enabled { await FirstSignalAssets.movie != nil })
    func theFilmShowsContentThroughoutThePreview() async throws {
        let url = try #require(FirstSignalAssets.movie)
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.maximumSize = CGSize(width: 160, height: 240)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        for seconds in [2.5, 3.5, 4.5] {
            let frame = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
            let context = try #require(CGContext(data: nil, width: 80, height: 120, bitsPerComponent: 8, bytesPerRow: 80,
                                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.draw(frame, in: CGRect(x: -40, y: -60, width: 160, height: 240))
            let data = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            let highlights = UnsafeBufferPointer(start: data, count: 80 * 120).count { $0 > 150 }
            #expect(highlights > 10)
        }
    }

    @Test func theGlassBlendsIntoTheChassisAndLeavesThePictureVisible() throws {
        let glass = try #require(FirstSignalAssets.glass?.cgImage)
        let width = glass.width
        let height = glass.height
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(glass, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        #expect(bytes[(height / 2 * width + width / 2) * 4 + 3] < 32)
        for x in 0..<width {
            let pixel = bytes.advanced(by: ((height - 1) * width + x) * 4)
            #expect(Array(UnsafeBufferPointer(start: pixel, count: 4)) == [43, 45, 52, 255])
        }
    }
}
#endif
