import CoreGraphics
import Foundation
import ImageIO
import StationCore
import StationDesignKit
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import StationPublicUI

/// Runs on the iOS Simulator, where ImageIO decodes PNGs premultiplied. Build 11 lost the ticket art to that decode.
struct InterKnotTicketDecodeTests {
    @Test func cutsTheTicketOutOfAPNGThisPlatformDecodesPremultiplied() throws {
        let ticket = try #require(InterKnotTicketCatalog.ticket(forMonth: 12))
        let png = try Self.syntheticOriginal(for: ticket)
        let cutout = try #require(InterKnotTicketCutoutProcessor.process(png, for: ticket))
        let image = try #require(PublicImageCache.downsample(cutout, maxPixelSize: 508))
        #expect(CGSize(width: image.width, height: image.height) == ticket.imageSize)
    }

    /// The reset swaps the ticket, and each one's art comes with the frame it was measured in.
    @Test func eachDaysArtCarriesItsOwnTicket() async throws {
        let first = try #require(GameDay(year: 2026, month: 12, day: 1))
        let tickets = InterKnotTicketCatalog.tickets(forMonth: 12)
        var originals: [String: Data] = [:]
        for ticket in tickets { originals[ticket.sourceImage.path()] = try Self.syntheticOriginal(for: ticket) }
        let session = PublicFixtureProtocol.session { [originals] request in
            request.url.flatMap { originals[$0.path()] }.map { FixtureReply.data($0) }
        }
        defer { session.invalidateAndCancel() }
        let station = try Self.makeStation(session)
        var shown: TodayPassArt?
        for (offset, ticket) in tickets.enumerated() {
            let day = first.adding(days: offset)
            let loaded = await station.interKnotTicketArt(on: day)
            shown = TodayPassArt.settled(loaded, over: shown, on: day)
            #expect(shown?.ticket == ticket)
            #expect(shown.map { CGSize(width: $0.image.width, height: $0.image.height) } == ticket.imageSize)
        }
        // Offline, the ticket already up stays until its month ends.
        #expect(TodayPassArt.settled(nil, over: shown, on: first.adding(days: 30))?.ticket == tickets.last)
        #expect(TodayPassArt.settled(nil, over: shown, on: first.adding(days: 31))?.ticket == nil)
    }

    #if DEBUG
    /// Ceremony Lab's pick replaces the day's ticket until it is cleared, and never leaves the pass without one.
    @Test func aLabPickShowsOnTodayUntilAutomaticIsBack() async throws {
        let day = try #require(GameDay(year: 2026, month: 12, day: 2))
        let april = try #require(CeremonyLabTickets.ticket("ticket-04-alt"))
        let december = try #require(CeremonyLabTickets.ticket("ticket-12"))
        var originals: [String: Data] = [:]
        for ticket in [april, december] { originals[ticket.sourceImage.path()] = try Self.syntheticOriginal(for: ticket) }
        let session = PublicFixtureProtocol.session { [originals] request in
            request.url.flatMap { originals[$0.path()] }.map { FixtureReply.data($0) } ?? .status(404)
        }
        defer { session.invalidateAndCancel() }
        let station = try Self.makeStation(session)
        let picked = await station.interKnotTicketArt(on: day, labTicket: "ticket-04-alt")
        #expect(picked?.ticket == april)
        #expect(picked.map { CGSize(width: $0.image.width, height: $0.image.height) } == april.imageSize)
        #expect(await station.interKnotTicketArt(on: day, labTicket: "")?.ticket == december)
        #expect(await station.interKnotTicketArt(on: day, labTicket: "ticket-99")?.ticket == december)
        // The wiki answers 404 for July here.
        #expect(await station.interKnotTicketArt(on: day, labTicket: "ticket-07")?.ticket == december)
        // The real daily turn never reads the pick.
        #expect(await station.interKnotTicketArt(on: day)?.ticket == december)
    }

    @Test func theLabListsEveryTicketUnderItsMonthAndEdition() {
        let months = CeremonyLabTickets.months
        #expect(months.map(\.name) == ["January", "February", "March", "April", "May", "June", "July", "August",
                                       "September", "October", "November", "December"])
        #expect(months.map { $0.tickets.map(CeremonyLabTickets.edition) } == [
            ["2026", "2025"], ["2026", "2025", "Festival Edition"], ["2026", "2025"], ["2026", "2025"],
            ["2026", "2025"], ["2026", "2025"], ["2026", "2025", "2024"], ["2026", "2025", "2024"],
            ["2026", "2025", "2024"], ["2026", "2025", "2024"], ["2025", "2024"], ["2025", "2024"],
        ])
        #expect(months.flatMap(\.tickets).count == 29)
    }
    #endif

    @Test func comingBackToTodayDoesNotAskAgainForATicketTheWikiLacks() async throws {
        let requests = Mutex(0)
        let session = PublicFixtureProtocol.session { _ in
            requests.withLock { $0 += 1 }
            return .status(404)
        }
        defer { session.invalidateAndCancel() }
        let station = try Self.makeStation(session)
        let day = try #require(GameDay(year: 2026, month: 12, day: 1))
        #expect(await station.interKnotTicketArt(on: day)?.ticket == nil)
        let asked = requests.withLock { $0 }
        #expect(asked > 0)
        #expect(await station.interKnotTicketArt(on: day)?.ticket == nil)
        #expect(requests.withLock { $0 } == asked)
    }

    static func makeStation(_ session: URLSession) throws -> PublicStation {
        let base = try PublicFixture.services(for: .account)
        return PublicStation(services: PublicServices(
            storeFolder: base.storeFolder, vault: base.vault, session: session, now: base.now,
            eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI, catalogURL: nil,
            fallbackRegion: base.fallbackRegion, loadGate: base.loadGate, saveGate: base.saveGate,
            remoteArt: true, notifier: base.notifier, loadNotify: base.loadNotify, saveNotify: base.saveNotify,
            webPages: base.webPages, cloudKit: .noEntitlement))
    }

    /// Streams the real December ticket from the wiki. Set STATION_LIVE_TICKET=1 (TEST_RUNNER_ prefix for xcodebuild).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["STATION_LIVE_TICKET"] == "1"))
    func streamsTheLiveDecemberTicket() async throws {
        let ticket = try #require(InterKnotTicketCatalog.ticket(forMonth: 12))
        let cache = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: cache) }
        let december = try Date("2025-12-01T12:00:00Z", strategy: .iso8601)
        let cutout = try #require(await InterKnotMediaClient(cacheDirectory: cache)
            .cutout(at: december, clock: ServerRegion.america.clock))
        let image = try #require(PublicImageCache.downsample(cutout, maxPixelSize: 508))
        #expect(CGSize(width: image.width, height: image.height) == ticket.imageSize)
    }

    /// A 680 × 472 straight-RGBA original whose body and overhang match the ticket's sidecar.
    static func syntheticOriginal(for ticket: InterKnotTicketCatalog.Ticket,
                                  body: [UInt8] = [80, 110, 150, 255]) throws -> Data {
        let width = 680
        let height = 472
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        func paint(_ value: [UInt8], x: Int, y: Int) {
            let start = (y * width + x) * 4
            rgba.replaceSubrange(start..<(start + 4), with: value)
        }
        for y in 100...395 { for x in 75..<570 { paint(body, x: x, y: y) } }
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
