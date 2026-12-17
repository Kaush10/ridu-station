import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import StationCore

struct InterKnotTicketTests {
    private let clock = ServerRegion.america.clock
    private let december = StoreFixtures.time("2026-12-04T12:00:00Z")

    @Test func selectsTheTwelveManifestPicksByGameMonth() {
        let expected = [
            "ticket-01-alt", "ticket-02-alt", "ticket-03-alt", "ticket-04-alt", "ticket-05-alt", "ticket-06-alt",
            "ticket-07-alt2", "ticket-08-alt2", "ticket-09-alt2", "ticket-10-alt2", "ticket-11-alt", "ticket-12-alt",
        ]
        #expect(InterKnotTicketCatalog.tickets.map(\.stem) == expected)
        #expect(InterKnotTicketCatalog.tickets.map(\.month) == Array(1...12))
        #expect(InterKnotTicketCatalog.ticket(forMonth: 0) == nil)
        #expect(InterKnotTicketCatalog.ticket(forMonth: 13) == nil)
        #expect(InterKnotTicketCatalog.ticket(at: StoreFixtures.time("2026-12-01T08:59:00Z"), clock: clock).stem
                == "ticket-11-alt")
        #expect(InterKnotTicketCatalog.ticket(at: StoreFixtures.time("2026-12-01T09:00:00Z"), clock: clock).stem
                == "ticket-12-alt")

        let ticket = InterKnotTicketCatalog.ticket(at: december, clock: clock)
        #expect(ticket.design == .year2025)
        #expect(ticket.rightEdge == .bleeds)
        #expect(ticket.imageSize == CGSize(width: 508, height: 336))
        #expect(ticket.bodyRect == CGRect(x: 3, y: 37, width: 495, height: 296))
        #expect(ticket.overhangPx.top == 35)
        #expect(ticket.overhangPx.right == 8)
        #expect(ticket.fitWidthPt == 334)
        #expect(ticket.fitScale == 0.6747)
        #expect(ticket.fitBodyPt == CGSize(width: 334, height: 199.73))
        #expect(ticket.overhangPtAtFit.top == 23.6)
        #expect(ticket.overhangPtAtFit.right == 5.4)
        #expect(ticket.sourceFile == "Ticket_December_2025.png")
        #expect(ticket.sourceImage.absoluteString
                == "https://static.wikia.nocookie.net/zenless-zone-zero/images/0/0d/Inter-Knot_Membership_Ticket_December_2025.png")
    }

    @Test(arguments: InterKnotTicketCatalog.tickets)
    func matchesHandoffGeometryAndKeepsStraightAlpha(_ ticket: InterKnotTicketCatalog.Ticket) throws {
        let original = try Self.originalPNG(for: ticket)
        let data = try #require(InterKnotTicketCutoutProcessor.process(original, for: ticket))
        // Assert the stored channels before ImageIO premultiplies them on iOS.
        let image = try #require(StraightPNG.decode(data))
        #expect(CGSize(width: image.width, height: image.height) == ticket.imageSize)
        func pixel(x: Int, y: Int) -> [UInt8] {
            let start = (y * image.width + x) * 4
            return Array(image.rgba[start..<(start + 4)])
        }
        #expect(pixel(x: 0, y: 0) == [0, 0, 0, 0])
        #expect(pixel(x: 4, y: 1) == [0, 0, 0, 0])
        #expect(pixel(x: 4, y: 2) == [24, 23, 23, 64])
        #expect(pixel(x: 5, y: 2) == [0, 0, 0, 65])
        #expect(pixel(x: 3, y: Int(ticket.bodyRect.minY)) == [80, 110, 150, 255])
        #expect(pixel(x: image.width - 3, y: 18) == [160, 50, 50, 128])
    }

    /// iOS ImageIO decodes PNGs premultiplied, which cannot tell straight 23 from 24 at alpha 64. The cutout reads the
    /// PNG's own scanlines, so it sees the stored straight bytes on every platform.
    @Test(arguments: InterKnotTicketCatalog.tickets)
    func readsStoredStraightBytesWhateverImageIODecodesTo(_ ticket: InterKnotTicketCatalog.Ticket) throws {
        let straight = try Self.originalImage(for: ticket)
        let pixels = try #require(StraightPNG.decode(try Self.originalPNG(for: ticket)))
        #expect(pixels.width == 680 && pixels.height == 472)
        #expect(pixels.rgba == Array(try #require(straight.dataProvider?.data) as Data))
    }

    @Test func rejectsOtherGeometryAndMalformedInput() throws {
        let ticket = InterKnotTicketCatalog.ticket(at: december, clock: clock)
        let january = try #require(InterKnotTicketCatalog.ticket(forMonth: 1))
        let decemberPNG = try Self.originalPNG(for: ticket)
        #expect(InterKnotTicketCutoutProcessor.process(decemberPNG, for: january) == nil)
        #expect(InterKnotTicketCutoutProcessor.process(Data(decemberPNG.prefix(64)), for: ticket) == nil)
        #expect(InterKnotTicketCutoutProcessor.process(Data("unavailable".utf8), for: ticket) == nil)
    }

    @Test func coalescesDirectDownloadsAndReopensTheCutoutOffline() async throws {
        let folder = TemporaryFolder()
        let ticket = InterKnotTicketCatalog.ticket(at: december, clock: clock)
        let png = try Self.originalPNG(for: ticket)
        let original = try #require(URL(string: ticket.sourceImage.absoluteString + "?format=original"))
        let server = StubServer { request in
            request.url == original ? .json(200, png) : .failure(.resourceUnavailable)
        }
        let client = InterKnotMediaClient(cacheDirectory: folder.url, session: server.session)
        async let first = client.cutout(at: december, clock: clock)
        async let second = client.cutout(at: december, clock: clock)
        let (firstResult, secondResult) = await (first, second)
        let processed = try #require(firstResult)
        #expect(secondResult == processed)
        #expect(processed != png)
        #expect(server.requests.map(\.url) == [original])

        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let reopened = InterKnotMediaClient(cacheDirectory: folder.url, session: offline.session)
        #expect(await reopened.cutout(at: december, clock: clock) == processed)
        #expect(offline.requests.isEmpty)
        #expect(await reopened.cutout(at: StoreFixtures.time("2027-01-04T12:00:00Z"), clock: clock) == nil)
    }

    @Test func corruptDiskCutoutFallsBackOfflineAndIsReplacedOnline() async throws {
        let folder = TemporaryFolder()
        let ticket = InterKnotTicketCatalog.ticket(at: december, clock: clock)
        let cache = folder.url.appending(path: "InterKnotTickets/v1", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try Data("incomplete download".utf8).write(to: cache.appending(path: ticket.stem + ".png"))
        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let offlineClient = InterKnotMediaClient(cacheDirectory: folder.url, session: offline.session)
        #expect(await offlineClient.cutout(at: december, clock: clock) == nil)

        let original = try Self.originalPNG(for: ticket)
        let online = StubServer { _ in .json(200, original) }
        let onlineClient = InterKnotMediaClient(cacheDirectory: folder.url, session: online.session)
        let recovered = try #require(await onlineClient.cutout(at: december, clock: clock))
        #expect(online.requests.map(\.url) == [ticket.sourceImage.appending(queryItems: [.init(name: "format", value: "original")])])
        let reopened = InterKnotMediaClient(cacheDirectory: folder.url, session: offline.session)
        #expect(await reopened.cutout(at: december, clock: clock) == recovered)
    }

    @Test func fallsThroughInvalidOverrideAndDirectSourceToTheExactWikiFile() async throws {
        let folder = TemporaryFolder()
        let ticket = InterKnotTicketCatalog.ticket(at: december, clock: clock)
        let png = try Self.originalPNG(for: ticket)
        let override = URL(string: "https://art.example/cutouts")!
        let original = try #require(URL(string: ticket.sourceImage.absoluteString + "?format=original"))
        let fallback = URL(string: "https://art.example/original.png?format=original")!
        let server = StubServer { request in
            switch request.url {
            case override.appending(path: ticket.stem + ".png"): .json(200, png)
            case original: .json("error", status: 404)
            case fallback: .json(200, png)
            default:
                .json(#"{"query":{"pages":[{"title":"File:Ticket","imageinfo":[{"url":"https://art.example/original.png"}]}]}}"#)
            }
        }
        let client = InterKnotMediaClient(cacheDirectory: folder.url, session: server.session,
                                         preprocessedCutoutBaseURL: override)
        let result = try #require(await client.cutout(at: december, clock: clock))
        #expect(try Self.decode(result).width == 508)
        #expect(server.requests.map(\.url.host) == [
            "art.example", "static.wikia.nocookie.net", "zenless-zone-zero.fandom.com", "art.example",
        ])
        #expect(server.requests.compactMap { $0.query("titles") } == ["File:Inter-Knot Membership Ticket December 2025.png"])
    }

    @Test func acceptsASizedPreprocessedOverrideWithoutFetchingTheWiki() async throws {
        let folder = TemporaryFolder()
        let ticket = InterKnotTicketCatalog.ticket(at: december, clock: clock)
        let original = try Self.originalPNG(for: ticket)
        let cutout = try #require(InterKnotTicketCutoutProcessor.process(original, for: ticket))
        let override = URL(string: "https://art.example/cutouts/")!
        let artURL = URL(string: "https://art.example/cutouts/ticket-12-alt.png")!
        let server = StubServer { request in
            request.url == artURL ? .json(200, cutout) : .failure(.resourceUnavailable)
        }
        let client = InterKnotMediaClient(cacheDirectory: folder.url, session: server.session,
                                         preprocessedCutoutBaseURL: override)
        #expect(await client.cutout(at: december, clock: clock) == cutout)
        #expect(server.requests.map(\.url) == [artURL])

        let cacheDir = folder.url.appending(path: "InterKnotTickets/v1", directoryHint: .isDirectory)
        let cachedFile = cacheDir.appending(path: ticket.stem + ".png")
        #expect(try cacheDir.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(try cachedFile.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(await client.diskUsageBytes() == cutout.count)
    }

    private static func originalPNG(for ticket: InterKnotTicketCatalog.Ticket) throws -> Data {
        let image = try originalImage(for: ticket)
        let result = NSMutableData()
        let output = try #require(CGImageDestinationCreateWithData(result, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(output, image, nil)
        try #require(CGImageDestinationFinalize(output))
        return result as Data
    }

    private static func originalImage(for ticket: InterKnotTicketCatalog.Ticket) throws -> CGImage {
        let width = 680
        let height = 472
        let bodyRow = Array(repeating: [80, 110, 150, 255] as [UInt8], count: 495).flatMap { $0 }
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for y in 100...395 {
            let start = (y * width + 75) * 4
            rgba.replaceSubrange(start..<(start + bodyRow.count), with: bodyRow)
        }
        func paint(_ value: [UInt8], x: Int, y: Int) {
            let start = (y * width + x) * 4
            rgba.replaceSubrange(start..<(start + 4), with: value)
        }
        let cropTop = 100 - Int(ticket.bodyRect.minY)
        paint([23, 23, 23, 64], x: 76, y: cropTop + 1)
        paint([24, 23, 23, 64], x: 76, y: cropTop + 2)
        paint([0, 0, 0, 65], x: 77, y: cropTop + 2)
        paint([160, 50, 50, 128], x: 72 + Int(ticket.imageSize.width) - 3, y: cropTop + 18)
        paint([160, 50, 50, 128], x: 74, y: 300)
        paint([160, 50, 50, 128], x: 200, y: cropTop + Int(ticket.imageSize.height) - 3)
        paint([0, 0, 0, 64], x: 600, y: 420)

        let provider = try #require(CGDataProvider(data: Data(rgba) as CFData))
        return try #require(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                    provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    private static func decode(_ data: Data) throws -> CGImage {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }
}
