import Compression
import CoreGraphics
import Foundation
import ImageIO
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import StationCore

struct InterKnotTicketTests {
    private let clock = ServerRegion.america.clock
    private let december = StoreFixtures.time("2026-12-03T12:00:00Z")

    @Test func opensEachMonthWithItsManifestPick() {
        #expect((1...12).compactMap { InterKnotTicketCatalog.ticket(forMonth: $0)?.stem } == [
            "ticket-01-alt", "ticket-02-alt", "ticket-03-alt", "ticket-04-alt", "ticket-05-alt", "ticket-06-alt",
            "ticket-07-alt2", "ticket-08-alt2", "ticket-09-alt2", "ticket-10-alt2", "ticket-11-alt", "ticket-12-alt",
        ])
        #expect(InterKnotTicketCatalog.ticket(forMonth: 0) == nil)
        #expect(InterKnotTicketCatalog.ticket(forMonth: 13) == nil)
    }

    @Test func holdsEveryTicketTheWikiHosts() {
        let tickets = InterKnotTicketCatalog.tickets
        #expect((1...12).map { InterKnotTicketCatalog.tickets(forMonth: $0).count }
                == [2, 3, 2, 2, 2, 2, 3, 3, 3, 3, 2, 2])
        #expect(Set(tickets.map(\.stem)).count == 29)
        #expect(Set(tickets.map(\.sourceImage)).count == 29)
        #expect(InterKnotTicketCatalog.tickets(forMonth: 2).map(\.sourceFile) == [
            "Ticket_February_2026.png", "Ticket_February.png", "Festival_Edition_Ticket_2026.png",
        ])
    }

    @Test func eachDayShowsADifferentTicketAndEveryTicketGetsATurn() throws {
        let start = try #require(GameDay(year: 2026, month: 1, day: 1))
        let days = (0..<1461).map { start.adding(days: $0) }
        let shown = days.map { InterKnotTicketCatalog.ticket(for: $0) }
        #expect(zip(shown, shown.dropFirst()).allSatisfy { $0 != $1 })
        #expect(zip(days, shown).allSatisfy { $0.month == $1.month })
        #expect(zip(days, shown).allSatisfy { $0.day != 1 || $1 == InterKnotTicketCatalog.ticket(forMonth: $0.month) })
        #expect(Set(shown) == Set(InterKnotTicketCatalog.tickets))
    }

    @Test func theDailyResetBringsTheNextTicket() {
        func stem(_ time: String) -> String {
            InterKnotTicketCatalog.ticket(at: StoreFixtures.time(time), clock: clock).stem
        }
        #expect(stem("2026-12-01T08:59:00Z") == "ticket-11")
        #expect(stem("2026-12-01T09:00:00Z") == "ticket-12-alt")
        #expect(stem("2026-12-02T08:59:00Z") == "ticket-12-alt")
        #expect(stem("2026-12-02T09:00:00Z") == "ticket-12")
    }

    @Test func framesTheDecemberTicketAsTheHandoffDoes() {
        let ticket = InterKnotTicketCatalog.ticket(at: december, clock: clock)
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
        let original = try Self.originalPNG(for: ticket.geometry)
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
        let straight = try Self.originalImage(for: ticket.geometry)
        let pixels = try #require(StraightPNG.decode(try Self.originalPNG(for: ticket.geometry)))
        #expect(pixels.width == 680 && pixels.height == 472)
        #expect(pixels.rgba == Array(try #require(straight.dataProvider?.data) as Data))
    }

    /// The festival ticket's seal hangs over the body's right and bottom edges, and its art over the top.
    @Test func measuresABodyWhoseEdgesArtCovers() throws {
        let ticket = try #require(InterKnotTicketCatalog.tickets.first { $0.stem == "ticket-02-festival" })
        let png = try Self.originalPNG(for: ticket.geometry, art: [
            CGRect(x: 480, y: 310, width: 133, height: 114), CGRect(x: 160, y: 33, width: 300, height: 200),
        ])
        let cutout = try #require(InterKnotTicketCutoutProcessor.cutout(from: png))
        #expect(cutout.geometry == ticket.geometry)
        #expect(cutout.geometry.bodyRect == CGRect(x: 3, y: 69, width: 495, height: 296))
        #expect(cutout.geometry.overhangPx.bottom == 28)
        #expect(cutout.geometry.overhangPx.right == 43)
    }

    @Test func keepsTheMarginWhenArtRunsOffTheOriginal() throws {
        let png = try Self.originalPNG(for: Self.geometry(top: 40), art: [CGRect(x: 500, y: 150, width: 180, height: 60)])
        let cutout = try #require(InterKnotTicketCutoutProcessor.cutout(from: png))
        #expect(cutout.geometry.overhangPx.right == 110)
        let image = try #require(StraightPNG.decode(cutout.png))
        #expect(CGSize(width: image.width, height: image.height) == cutout.geometry.imageSize)
        let row = (Int(cutout.geometry.bodyRect.minY) + 60) * image.width
        #expect(image.rgba[(row + image.width - 3) * 4 + 3] == 255)
        #expect(image.rgba[(row + image.width - 2) * 4 + 3] == 0)
    }

    @Test func refusesAPictureThatIsNotATicket() throws {
        let photo = try Self.originalPNG(for: Self.geometry(), art: [CGRect(x: 0, y: 0, width: 680, height: 472)])
        #expect(InterKnotTicketCutoutProcessor.cutout(from: photo) == nil)
    }

    /// Cuts every real ticket out of the file the wiki hosts today. Set STATION_LIVE_TICKET=1.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["STATION_LIVE_TICKET"] == "1"),
          arguments: InterKnotTicketCatalog.tickets)
    func measuresTheLiveOriginal(_ ticket: InterKnotTicketCatalog.Ticket) async throws {
        let url = ticket.sourceImage.appending(queryItems: [.init(name: "format", value: "original")])
        let (png, _) = try await URLSession.shared.data(from: url)
        #expect(InterKnotTicketCutoutProcessor.cutout(from: png)?.geometry == ticket.geometry)
    }

    @Test func rejectsOtherGeometryAndMalformedInput() throws {
        let ticket = InterKnotTicketCatalog.ticket(at: december, clock: clock)
        let january = try #require(InterKnotTicketCatalog.ticket(forMonth: 1))
        let decemberPNG = try Self.originalPNG(for: ticket.geometry)
        #expect(InterKnotTicketCutoutProcessor.process(decemberPNG, for: january) == nil)
        #expect(InterKnotTicketCutoutProcessor.process(Data(decemberPNG.prefix(64)), for: ticket) == nil)
        #expect(InterKnotTicketCutoutProcessor.process(Data("unavailable".utf8), for: ticket) == nil)
    }

    @Test func coalescesDirectDownloadsAndReopensTheCutoutOffline() async throws {
        let folder = TemporaryFolder()
        let ticket = InterKnotTicketCatalog.ticket(at: december, clock: clock)
        let png = try Self.originalPNG(for: ticket.geometry)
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

    @Test(arguments: ["ticket-04-alt", "ticket-02-festival"])
    func anyTicketLoadsByNameAndSharesTheDaysSavedCutout(stem: String) async throws {
        let folder = TemporaryFolder()
        let ticket = try #require(InterKnotTicketCatalog.tickets.first { $0.stem == stem })
        let png = try Self.originalPNG(for: ticket.geometry)
        let server = StubServer { request in
            request.url.path() == ticket.sourceImage.path() ? .json(200, png) : .failure(.resourceUnavailable)
        }
        let client = InterKnotMediaClient(cacheDirectory: folder.url, session: server.session)
        let cutout = try #require(await client.cutout(for: ticket))
        #expect(cutout.ticket == ticket)
        #expect(cutout.png == InterKnotTicketCutoutProcessor.process(png, for: ticket))
        #expect(server.requests.count == 1)

        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let reopened = InterKnotMediaClient(cacheDirectory: folder.url, session: offline.session)
        let turn = try #require(InterKnotTicketCatalog.tickets(forMonth: ticket.month).firstIndex(of: ticket))
        let day = try #require(GameDay(year: 2027, month: ticket.month, day: turn + 1))
        #expect(await reopened.cutout(on: day) == cutout)
        #expect(offline.requests.isEmpty)
    }

    @Test func diskKeepsOnlyTheCutoutsThatFit() async throws {
        let folder = TemporaryFolder()
        let days = try (1...3).map { try #require(GameDay(year: 2026, month: 7, day: $0)) }
        var originals: [String: Data] = [:]
        var sizes: [Int] = []
        for ticket in InterKnotTicketCatalog.tickets(forMonth: 7) {
            let original = try Self.originalPNG(for: ticket.geometry)
            originals[ticket.sourceImage.path()] = original
            sizes.append(try #require(InterKnotTicketCutoutProcessor.process(original, for: ticket)).count)
        }
        let server = StubServer { [originals] request in
            guard let original = originals[request.url.path()] else { return .failure(.resourceUnavailable) }
            return .json(200, original)
        }
        let time = Mutex(december)
        let budget = sizes.prefix(3).sorted().suffix(2).reduce(0, +)
        func makeClient() -> InterKnotMediaClient {
            InterKnotMediaClient(
                cacheDirectory: folder.url, session: server.session, apiURL: MediaWikiClient.apiURL,
                preprocessedCutoutBaseURL: nil, retryPolicy: .none, maxDiskBytes: budget, negativeCacheTTL: 90,
                maxConcurrentLoads: 4, now: { time.withLock { $0 } }
            )
        }
        let client = makeClient(), other = makeClient()
        for (index, day) in days.enumerated() {
            time.withLock { $0 += 10 }
            let writer = index == 1 ? other : client
            #expect(await writer.cutout(on: day) != nil)
        }
        #expect(await client.diskUsageBytes() == sizes[1] + sizes[2])
        #expect(await client.cutout(on: days[2]) != nil)
        #expect(server.requests.count == 3)
        #expect(await client.cutout(on: days[0]) != nil)
        #expect(server.requests.count == 4)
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

        let original = try Self.originalPNG(for: ticket.geometry)
        let online = StubServer { _ in .json(200, original) }
        let onlineClient = InterKnotMediaClient(cacheDirectory: folder.url, session: online.session)
        let recovered = try #require(await onlineClient.cutout(at: december, clock: clock))
        #expect(online.requests.map(\.url) == [ticket.sourceImage.appending(queryItems: [.init(name: "format", value: "original")])])
        let reopened = InterKnotMediaClient(cacheDirectory: folder.url, session: offline.session)
        #expect(await reopened.cutout(at: december, clock: clock) == recovered)
    }

    @Test(arguments: [(StubReply.failure(.notConnectedToInternet), true), (.json("busy", status: 503), true),
                      (.json("slow down", status: 429), false), (.json("no", status: 403), false),
                      (.json("missing", status: 404), false)])
    func aTicketCanStillLoadUnlessTheWikiRefusedIt(reply: StubReply, canStillLoad: Bool) async {
        let folder = TemporaryFolder()
        let server = StubServer { _ in reply }
        let client = InterKnotMediaClient(cacheDirectory: folder.url, session: server.session)
        let day = clock.day(containing: december)
        #expect(await client.cutout(on: day) == nil)
        #expect(await client.canStillLoad(on: day) == canStillLoad)
    }

    @Test func cancellingTheWikiFallbackDoesNotCacheAMissingTicket() async {
        let folder = TemporaryFolder()
        let server = StubServer { request in
            request.query("prop") == "imageinfo" ? .failure(.cancelled) : .json("missing", status: 404)
        }
        let client = InterKnotMediaClient(cacheDirectory: folder.url, session: server.session)
        let day = clock.day(containing: december)
        #expect(await client.cutout(on: day) == nil)
        #expect(await client.canStillLoad(on: day))
    }

    @Test(arguments: [URLError.Code.unsupportedURL, .cannotDecodeContentData, .resourceUnavailable,
                      .httpTooManyRedirects, .redirectToNonExistentLocation])
    func aPermanentTicketErrorStopsRecovery(code: URLError.Code) async {
        let folder = TemporaryFolder()
        let server = StubServer { _ in .failure(code) }
        let client = InterKnotMediaClient(cacheDirectory: folder.url, session: server.session)
        let day = clock.day(containing: december)
        #expect(await client.cutout(on: day) == nil)
        #expect(await !client.canStillLoad(on: day))
        #expect(await client.cutout(on: day) == nil)
        #expect(server.requests.count == 2)
    }

    @Test func ticketLookupRejectsWikiMetadataRedirectedToHTTP() async throws {
        let folder = TemporaryFolder()
        let server = StubServer { request in
            request.url.scheme == "https" ? .redirect(to: "http://wiki.example.test/final")
                : .json(#"{"query":{"pages":[{"title":"File:Ticket","imageinfo":[{"url":"https://art.example/ticket.png"}]}]}}"#)
        }
        let client = InterKnotMediaClient(cacheDirectory: folder.url, session: server.session)
        await #expect(throws: CatalogError.transport(.unsupportedURL)) { try await client.ticket(at: december) }
        #expect(server.requests.count == 1)
        #expect(await client.diskUsageBytes() == 0)
    }

    @Test func ticketLookupPreservesAStatusWithoutARedirectTarget() async throws {
        let folder = TemporaryFolder()
        let server = StubServer { _ in .json("", status: 304) }
        let client = InterKnotMediaClient(cacheDirectory: folder.url, session: server.session)
        await #expect(throws: CatalogError.httpStatus(304)) { try await client.ticket(at: december) }
    }

    @Test(arguments: [404, 429, 503])
    func aWikiFallbackToTheSameOriginalDoesNotRestartTheRetryBudget(status: Int) async {
        let folder = TemporaryFolder()
        let day = clock.day(containing: december)
        let source = InterKnotTicketCatalog.ticket(for: day).sourceImage
        let server = StubServer { request in
            if request.query("prop") == "imageinfo" {
                return .json(#"{"query":{"pages":[{"title":"File:Ticket","imageinfo":[{"url":"\#(source.absoluteString)"}]}]}}"#)
            }
            return .json("unavailable", status: status)
        }
        let client = InterKnotMediaClient(cacheDirectory: folder.url, session: server.session, apiURL: MediaWikiClient.apiURL,
                                         preprocessedCutoutBaseURL: nil, retryPolicy: .none, maxDiskBytes: 0,
                                         negativeCacheTTL: 90, maxConcurrentLoads: 1, now: { Date() })
        #expect(await client.cutout(on: day) == nil)
        #expect(server.requests.count == 2)
        #expect(await client.canStillLoad(on: day) == (status == 503))
    }

    @Test func fallsThroughInvalidOverrideAndDirectSourceToTheExactWikiFile() async throws {
        let folder = TemporaryFolder()
        let ticket = InterKnotTicketCatalog.ticket(at: december, clock: clock)
        let png = try Self.originalPNG(for: ticket.geometry)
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
        let original = try Self.originalPNG(for: ticket.geometry)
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

    @Test func straightPNGRejectsInvalidChunkOrderDuplicateIHDRAndResourceCaps() throws {
        // Valid 2x2 straight-alpha PNG split across two IDAT chunks (including low-alpha bytes).
        let rgba: [UInt8] = [
            23, 24, 25, 1, 10, 20, 30, 64,
            200, 150, 100, 128, 255, 0, 128, 255,
        ]
        var filtered: [UInt8] = []
        filtered.append(0)
        filtered.append(contentsOf: rgba[0..<8])
        filtered.append(0)
        filtered.append(contentsOf: rgba[8..<16])
        let zlib = try Self.makeZlib(filtered)
        let splitIndex = zlib.count / 2
        let validSplit = Self.makePNG([
            Self.makeChunk("IHDR", Self.makeIHDR(width: 2, height: 2)),
            Self.makeChunk("IDAT", Array(zlib[..<splitIndex])),
            Self.makeChunk("IDAT", Array(zlib[splitIndex...])),
            Self.makeChunk("IEND", []),
        ])
        let decoded = try #require(StraightPNG.decode(validSplit))
        #expect(decoded == StraightPNG.Pixels(width: 2, height: 2, rgba: rgba))

        // IDAT before IHDR is rejected.
        let idatFirst = Self.makePNG([
            Self.makeChunk("IDAT", zlib),
            Self.makeChunk("IHDR", Self.makeIHDR(width: 2, height: 2)),
            Self.makeChunk("IEND", []),
        ])
        #expect(StraightPNG.decode(idatFirst) == nil)

        // Ancillary chunk before IHDR is rejected.
        let textFirst = Self.makePNG([
            Self.makeChunk("tEXt", Array("note".utf8)),
            Self.makeChunk("IHDR", Self.makeIHDR(width: 2, height: 2)),
            Self.makeChunk("IDAT", zlib),
            Self.makeChunk("IEND", []),
        ])
        #expect(StraightPNG.decode(textFirst) == nil)

        // Duplicate IHDR is rejected (both mismatched and identical dimensions).
        let duplicateIHDR = Self.makePNG([
            Self.makeChunk("IHDR", Self.makeIHDR(width: 2, height: 2)),
            Self.makeChunk("IHDR", Self.makeIHDR(width: 1, height: 1)),
            Self.makeChunk("IDAT", zlib),
            Self.makeChunk("IEND", []),
        ])
        #expect(StraightPNG.decode(duplicateIHDR) == nil)

        let sameDuplicateIHDR = Self.makePNG([
            Self.makeChunk("IHDR", Self.makeIHDR(width: 2, height: 2)),
            Self.makeChunk("IHDR", Self.makeIHDR(width: 2, height: 2)),
            Self.makeChunk("IDAT", zlib),
            Self.makeChunk("IEND", []),
        ])
        #expect(StraightPNG.decode(sameDuplicateIHDR) == nil)

        // Pixel count cap rejects 8192x8192 and 8192x2049 before allocating scanlines.
        let huge8192 = Self.makePNG([
            Self.makeChunk("IHDR", Self.makeIHDR(width: 8192, height: 8192)),
            Self.makeChunk("IDAT", zlib),
            Self.makeChunk("IEND", []),
        ])
        #expect(StraightPNG.decode(huge8192) == nil)

        let justOverPixelCap = Self.makePNG([
            Self.makeChunk("IHDR", Self.makeIHDR(width: 8192, height: 2049)),
            Self.makeChunk("IDAT", zlib),
            Self.makeChunk("IEND", []),
        ])
        #expect(StraightPNG.decode(justOverPixelCap) == nil)

        // Compressed IDAT budget cap rejects oversized IDAT streams.
        let oversizedIDAT = Self.makePNG([
            Self.makeChunk("IHDR", Self.makeIHDR(width: 1, height: 1)),
            Self.makeChunk("IDAT", [UInt8](repeating: 0, count: StraightPNG.maxCompressedBytes + 1)),
            Self.makeChunk("IEND", []),
        ])
        #expect(StraightPNG.decode(oversizedIDAT) == nil)

        // Non-empty IEND and missing IEND are rejected.
        let nonEmptyIEND = Self.makePNG([
            Self.makeChunk("IHDR", Self.makeIHDR(width: 2, height: 2)),
            Self.makeChunk("IDAT", zlib),
            Self.makeChunk("IEND", [0]),
        ])
        #expect(StraightPNG.decode(nonEmptyIEND) == nil)

        let missingIEND = Self.makePNG([
            Self.makeChunk("IHDR", Self.makeIHDR(width: 2, height: 2)),
            Self.makeChunk("IDAT", zlib),
        ])
        #expect(StraightPNG.decode(missingIEND) == nil)
    }

    @Test func straightPNGValidatesRFC1950ZlibHeaderAndAdler32Checksum() throws {
        let pixel: [UInt8] = [24, 23, 23, 64]
        let filtered: [UInt8] = [0] + pixel
        let validZlib = try Self.makeZlib(filtered)
        let validPNG = Self.makePNG([
            Self.makeChunk("IHDR", Self.makeIHDR(width: 1, height: 1)),
            Self.makeChunk("IDAT", validZlib),
            Self.makeChunk("IEND", []),
        ])
        #expect(StraightPNG.decode(validPNG) == StraightPNG.Pixels(width: 1, height: 1, rgba: pixel))

        // Invalid FCHECK ((cmf << 8 | flg) % 31 != 0).
        let badFCheck = try Self.makeZlib(filtered, cmf: 0x78, flg: 0x9D)
        #expect(StraightPNG.decode(Self.makePNG([
            Self.makeChunk("IHDR", Self.makeIHDR(width: 1, height: 1)),
            Self.makeChunk("IDAT", badFCheck),
            Self.makeChunk("IEND", []),
        ])) == nil)

        // FDICT flag set (0x78 0xBB passes % 31 == 0 but sets bit 5).
        let fdictSet = try Self.makeZlib(filtered, cmf: 0x78, flg: 0xBB)
        #expect(StraightPNG.decode(Self.makePNG([
            Self.makeChunk("IHDR", Self.makeIHDR(width: 1, height: 1)),
            Self.makeChunk("IDAT", fdictSet),
            Self.makeChunk("IEND", []),
        ])) == nil)

        // Invalid CINFO > 7 (0x88 0x9E passes % 31 == 0 but CINFO is 8).
        let badCInfo = try Self.makeZlib(filtered, cmf: 0x88, flg: 0x9E)
        #expect(StraightPNG.decode(Self.makePNG([
            Self.makeChunk("IHDR", Self.makeIHDR(width: 1, height: 1)),
            Self.makeChunk("IDAT", badCInfo),
            Self.makeChunk("IEND", []),
        ])) == nil)

        // Corrupted trailing Adler-32 checksum.
        let badAdler = try Self.makeZlib(filtered, adlerOverride: Self.adler32(filtered) ^ 1)
        #expect(StraightPNG.decode(Self.makePNG([
            Self.makeChunk("IHDR", Self.makeIHDR(width: 1, height: 1)),
            Self.makeChunk("IDAT", badAdler),
            Self.makeChunk("IEND", []),
        ])) == nil)

        // Oversized decompressed stream (extra byte beyond expected scanline length).
        let oversizedStream = try Self.makeZlib(filtered + [0])
        #expect(StraightPNG.decode(Self.makePNG([
            Self.makeChunk("IHDR", Self.makeIHDR(width: 1, height: 1)),
            Self.makeChunk("IDAT", oversizedStream),
            Self.makeChunk("IEND", []),
        ])) == nil)
    }

    @Test func cutoutProcessorRejectsDuplicateIHDRPolyglotAndWrongDimensions() throws {
        let ticket = InterKnotTicketCatalog.ticket(at: december, clock: clock)
        let original = try Self.originalPNG(for: ticket.geometry)
        // Insert a second valid-CRC IHDR right after the first IHDR (offset 8 + 25 = 33).
        let secondIHDR = Self.makeChunk("IHDR", Self.makeIHDR(width: 1, height: 1))
        var polyglot = Data(original.prefix(33))
        polyglot.append(contentsOf: secondIHDR)
        polyglot.append(original.dropFirst(33))
        #expect(InterKnotTicketCutoutProcessor.process(polyglot, for: ticket) == nil)

        let smallZlib = try Self.makeZlib([0, 255, 255, 255, 255])
        let smallPNG = Self.makePNG([
            Self.makeChunk("IHDR", Self.makeIHDR(width: 1, height: 1)),
            Self.makeChunk("IDAT", smallZlib),
            Self.makeChunk("IEND", []),
        ])
        #expect(InterKnotTicketCutoutProcessor.process(smallPNG, for: ticket) == nil)
    }

    @Test func cancellingSoleCutoutWaiterCancelsInFlightRetryAndAllowsSubsequentLoad() async throws {
        let folder = TemporaryFolder()
        let ticket = InterKnotTicketCatalog.ticket(at: december, clock: clock)
        let png = try Self.originalPNG(for: ticket.geometry)
        let expectedCutout = try #require(InterKnotTicketCutoutProcessor.process(png, for: ticket))
        let original = try #require(URL(string: ticket.sourceImage.absoluteString + "?format=original"))
        let attempts = Mutex(0)
        let server = StubServer { request in
            guard request.url == original else { return .failure(.resourceUnavailable) }
            let attempt = attempts.withLock { count -> Int in
                count += 1
                return count
            }
            return attempt == 1 ? .json("unavailable", status: 503) : .json(200, png)
        }
        let current = december
        let client = InterKnotMediaClient(
            cacheDirectory: folder.url,
            session: server.session,
            apiURL: MediaWikiClient.apiURL,
            preprocessedCutoutBaseURL: nil,
            retryPolicy: CompanionRetryPolicy(maxAttempts: 3, baseDelay: .seconds(30), maxDelay: .seconds(60)),
            maxDiskBytes: CompanionCacheLimits.mediaMaxDiskBytes,
            negativeCacheTTL: CompanionCacheLimits.defaultNegativeCacheTTL,
            maxConcurrentLoads: CompanionCacheLimits.defaultMaxConcurrentLoads,
            now: { current }
        )

        let first = Task { await client.cutout(at: current, clock: clock) }
        for _ in 0..<200 where attempts.withLock({ $0 }) == 0 {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(attempts.withLock { $0 } == 1)

        let timer = ContinuousClock()
        let cancelStart = timer.now
        first.cancel()
        let cancelled = await first.value
        let elapsed = cancelStart.duration(to: timer.now)
        #expect(cancelled == nil)
        #expect(elapsed < .seconds(5))
        #expect(attempts.withLock { $0 } == 1)

        let recovered = try #require(await client.cutout(at: current, clock: clock))
        #expect(recovered == expectedCutout)
        #expect(attempts.withLock { $0 } == 2)
    }

    @Test func coalescedCutoutWaiterCancellationKeepsLoadAliveUntilLastWaiterCancels() async throws {
        let folder = TemporaryFolder()
        let current = december
        let ticket = InterKnotTicketCatalog.ticket(at: current, clock: clock)
        let original = try Self.originalPNG(for: ticket.geometry)
        let cutout = try #require(InterKnotTicketCutoutProcessor.process(original, for: ticket))
        let cache = InterKnotTicketCutoutCache(directory: folder.url, now: { current })

        // Case 1: Two coalesced waiters; cancelling only the first returns promptly while the second gets the cutout.
        let gate1 = CutoutTestGate()
        let load1Started = Mutex(false)
        let load1Cancelled = Mutex(false)
        let first = Task {
            await cache.data(for: ticket) {
                load1Started.withLock { $0 = true }
                do {
                    try await gate1.wait()
                } catch {
                    load1Cancelled.withLock { $0 = true }
                    return .transientFailure
                }
                return .success(cutout)
            }
        }
        for _ in 0..<200 where !load1Started.withLock({ $0 }) {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(load1Started.withLock { $0 })

        let second = Task {
            await cache.data(for: ticket) {
                Issue.record("Expected second caller to coalesce onto active in-flight load")
                return .transientFailure
            }
        }
        for _ in 0..<200 where await cache.pendingWaiterCount(for: ticket.stem) < 2 {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await cache.pendingWaiterCount(for: ticket.stem) == 2)

        first.cancel()
        #expect(await first.value == nil)
        #expect(!load1Cancelled.withLock { $0 })
        #expect(await cache.pendingWaiterCount(for: ticket.stem) == 1)

        gate1.open()
        #expect(await second.value == cutout)
        #expect(await cache.pendingWaiterCount(for: ticket.stem) == 0)

        // Case 2: Both coalesced waiters cancel; cancelling the second cancels the underlying task and clears pending.
        let january = try #require(InterKnotTicketCatalog.ticket(forMonth: 1))
        let januaryCutout = try #require(InterKnotTicketCutoutProcessor.process(try Self.originalPNG(for: january.geometry), for: january))
        let gate2 = CutoutTestGate()
        let load2Started = Mutex(false)
        let load2Cancelled = Mutex(false)
        let waiterA = Task {
            await cache.data(for: january) {
                load2Started.withLock { $0 = true }
                do {
                    try await gate2.wait()
                } catch {
                    load2Cancelled.withLock { $0 = true }
                    return .transientFailure
                }
                return .success(januaryCutout)
            }
        }
        for _ in 0..<200 where !load2Started.withLock({ $0 }) {
            try await Task.sleep(for: .milliseconds(5))
        }
        let waiterB = Task {
            await cache.data(for: january) {
                Issue.record("Expected second waiter to coalesce onto active in-flight load")
                return .transientFailure
            }
        }
        for _ in 0..<200 where await cache.pendingWaiterCount(for: january.stem) < 2 {
            try await Task.sleep(for: .milliseconds(5))
        }

        waiterA.cancel()
        #expect(await waiterA.value == nil)
        #expect(!load2Cancelled.withLock { $0 })

        waiterB.cancel()
        #expect(await waiterB.value == nil)
        for _ in 0..<200 where !load2Cancelled.withLock({ $0 }) {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(load2Cancelled.withLock { $0 })
        for _ in 0..<200 where await cache.pendingWaiterCount(for: january.stem) != 0 {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await cache.pendingWaiterCount(for: january.stem) == 0)

        let fresh = await cache.data(for: january) { .success(januaryCutout) }
        #expect(fresh == januaryCutout)
    }

    static func geometry(top: Int = 1, bottom: Int = 1, right: Int = 1) -> InterKnotTicketCatalog.Geometry {
        .init(reach: .init(top: top, left: 1, bottom: bottom, right: right))
    }

    /// A 680 × 472 original printed like the real ones: the body at (75, 100), a pixel at each edge the art reaches,
    /// and any `art` painted solid over it.
    static func originalPNG(for geometry: InterKnotTicketCatalog.Geometry, art: [CGRect] = []) throws -> Data {
        let image = try originalImage(for: geometry, art: art)
        let result = NSMutableData()
        let output = try #require(CGImageDestinationCreateWithData(result, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(output, image, nil)
        try #require(CGImageDestinationFinalize(output))
        return result as Data
    }

    private static func originalImage(for geometry: InterKnotTicketCatalog.Geometry, art: [CGRect] = []) throws -> CGImage {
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
        for area in art {
            for y in Int(area.minY)..<Int(area.maxY) {
                for x in Int(area.minX)..<Int(area.maxX) { paint([160, 50, 50, 255], x: x, y: y) }
            }
        }
        let cropTop = 100 - Int(geometry.bodyRect.minY)
        paint([23, 23, 23, 64], x: 76, y: cropTop + 1)
        paint([24, 23, 23, 64], x: 76, y: cropTop + 2)
        paint([0, 0, 0, 65], x: 77, y: cropTop + 2)
        paint([160, 50, 50, 128], x: 72 + Int(geometry.imageSize.width) - 3, y: cropTop + 18)
        paint([160, 50, 50, 128], x: 74, y: 300)
        paint([160, 50, 50, 128], x: 200, y: cropTop + Int(geometry.imageSize.height) - 3)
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

    private static func makePNG(_ chunks: [[UInt8]]) -> Data {
        var bytes: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]
        for chunk in chunks {
            bytes.append(contentsOf: chunk)
        }
        return Data(bytes)
    }

    private static func makeIHDR(width: Int, height: Int) -> [UInt8] {
        var bytes: [UInt8] = []
        bytes.append(contentsOf: bigEndianUInt32(UInt32(width)))
        bytes.append(contentsOf: bigEndianUInt32(UInt32(height)))
        bytes.append(contentsOf: [8, 6, 0, 0, 0])
        return bytes
    }

    private static func makeChunk(_ type: String, _ payload: [UInt8]) -> [UInt8] {
        let typeBytes = Array(type.utf8)
        var chunk: [UInt8] = []
        chunk.append(contentsOf: bigEndianUInt32(UInt32(payload.count)))
        chunk.append(contentsOf: typeBytes)
        chunk.append(contentsOf: payload)
        chunk.append(contentsOf: bigEndianUInt32(crc32(typeBytes + payload)))
        return chunk
    }

    private static func makeZlib(
        _ raw: [UInt8],
        cmf: UInt8 = 0x78,
        flg: UInt8 = 0x9C,
        adlerOverride: UInt32? = nil
    ) throws -> [UInt8] {
        var compressed = [UInt8](repeating: 0, count: max(raw.count + 64, 128))
        let count = raw.withUnsafeBufferPointer { source in
            compressed.withUnsafeMutableBufferPointer { destination in
                guard let srcBase = source.baseAddress, let dstBase = destination.baseAddress else { return 0 }
                return compression_encode_buffer(dstBase, destination.count, srcBase, source.count, nil, COMPRESSION_ZLIB)
            }
        }
        try #require(count > 0)
        var stream: [UInt8] = [cmf, flg]
        stream.append(contentsOf: compressed[0..<count])
        stream.append(contentsOf: bigEndianUInt32(adlerOverride ?? adler32(raw)))
        return stream
    }

    private static func bigEndianUInt32(_ value: UInt32) -> [UInt8] {
        [
            UInt8((value >> 24) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8(value & 0xFF),
        ]
    }

    private static func adler32(_ bytes: [UInt8]) -> UInt32 {
        let modulus: UInt32 = 65_521
        var s1: UInt32 = 1
        var s2: UInt32 = 0
        for byte in bytes {
            s1 = (s1 + UInt32(byte)) % modulus
            s2 = (s2 + s1) % modulus
        }
        return (s2 << 16) | s1
    }

    private static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB8_8320 : (crc >> 1)
            }
        }
        return ~crc
    }
}

private final class CutoutTestGate: Sendable {
    private struct State {
        var opened = false
        var waiters: [UUID: CheckedContinuation<Void, any Error>] = [:]
    }

    private let state = Mutex(State())

    func wait() async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                enum Action { case resumeOK, resumeCancelled, suspended }
                let action = state.withLock { current -> Action in
                    if current.opened { return .resumeOK }
                    if Task.isCancelled { return .resumeCancelled }
                    current.waiters[id] = continuation
                    return .suspended
                }
                switch action {
                case .resumeOK:
                    continuation.resume()
                case .resumeCancelled:
                    continuation.resume(throwing: CancellationError())
                case .suspended:
                    break
                }
            }
        } onCancel: {
            let continuation = state.withLock { $0.waiters.removeValue(forKey: id) }
            continuation?.resume(throwing: CancellationError())
        }
    }

    func open() {
        let continuations = state.withLock { current -> [CheckedContinuation<Void, any Error>] in
            current.opened = true
            let waiting = Array(current.waiters.values)
            current.waiters.removeAll()
            return waiting
        }
        for continuation in continuations {
            continuation.resume()
        }
    }
}
