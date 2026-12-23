import CoreGraphics
import Foundation
import Testing
@testable import StationPublicUI

struct EndgameShareTests {
    @Test func anExportLoadsArtAtItsOwnSizeAndKeepsThePreviewsWhenThatFails() async throws {
        let boss = try #require(URL(string: "https://images.example.invalid/boss.png"))
        let sticker = try #require(URL(string: "https://images.example.invalid/sticker.png"))
        let preview = [boss: try image(width: 960), sticker: try image(width: 192)]
        let full = try image(width: 1088)

        let art = await EndgameShareSheet.exportArt([boss: 1088, sticker: 256], over: preview) { url, pixels in
            url == boss && pixels == 1088 ? full : nil
        }

        #expect(art[boss]?.width == 1088)
        #expect(art[sticker]?.width == 192)
    }

    private func image(width: Int) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: width, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        return try #require(context.makeImage())
    }
}
