import CoreGraphics
import Foundation
import ImageIO
import StationCore
import StationDesignKit
import Testing
import UniformTypeIdentifiers

/// Runs on the iOS Simulator, where ImageIO decodes PNGs premultiplied. Build 11 lost the ticket art to that decode.
struct InterKnotTicketDecodeTests {
    @Test func cutsTheTicketOutOfAPNGThisPlatformDecodesPremultiplied() throws {
        let ticket = try #require(InterKnotTicketCatalog.ticket(forMonth: 12))
        let png = try Self.syntheticOriginal(for: ticket)
        let cutout = try #require(InterKnotTicketCutoutProcessor.process(png, for: ticket))
        let image = try #require(PublicImageCache.downsample(cutout, maxPixelSize: 508))
        #expect(CGSize(width: image.width, height: image.height) == ticket.imageSize)
    }

    /// Streams the real December ticket from the wiki. Set STATION_LIVE_TICKET=1 (TEST_RUNNER_ prefix for xcodebuild).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["STATION_LIVE_TICKET"] == "1"))
    func streamsTheLiveDecemberTicket() async throws {
        let ticket = try #require(InterKnotTicketCatalog.ticket(forMonth: 12))
        let cache = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: cache) }
        let december = try Date("2025-12-10T12:00:00Z", strategy: .iso8601)
        let cutout = try #require(await InterKnotMediaClient(cacheDirectory: cache)
            .cutout(at: december, clock: ServerRegion.america.clock))
        let image = try #require(PublicImageCache.downsample(cutout, maxPixelSize: 508))
        #expect(CGSize(width: image.width, height: image.height) == ticket.imageSize)
    }

    /// A 680 × 472 straight-RGBA original whose body and overhang match the ticket's sidecar.
    private static func syntheticOriginal(for ticket: InterKnotTicketCatalog.Ticket) throws -> Data {
        let width = 680
        let height = 472
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        func paint(_ value: [UInt8], x: Int, y: Int) {
            let start = (y * width + x) * 4
            rgba.replaceSubrange(start..<(start + 4), with: value)
        }
        for y in 100...395 { for x in 75..<570 { paint([80, 110, 150, 255], x: x, y: y) } }
        let cropTop = 100 - Int(ticket.bodyRect.minY)
        paint([24, 23, 23, 64], x: 76, y: cropTop + 2)
        paint([23, 23, 23, 40], x: 90, y: cropTop + 1)
        paint([160, 50, 50, 128], x: 72 + Int(ticket.imageSize.width) - 3, y: cropTop + 18)
        paint([160, 50, 50, 128], x: 74, y: 300)
        paint([160, 50, 50, 128], x: 200, y: cropTop + Int(ticket.imageSize.height) - 3)
        let provider = try #require(CGDataProvider(data: Data(rgba) as CFData))
        let image = try #require(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                         bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                         provider: provider, decode: nil, shouldInterpolate: false,
                                         intent: .defaultIntent))
        let data = NSMutableData()
        let output = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(output, image, nil)
        try #require(CGImageDestinationFinalize(output))
        return data as Data
    }
}
