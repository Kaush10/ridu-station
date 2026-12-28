import Foundation
import Synchronization
import Testing
@testable import StationCore

struct InterKnotTicketDiscoveryTests {
    private let catalogFiles = [Upload("Ticket_December.png", sha1: "b"), Upload("Ticket_December_2025.png", sha1: "c")]

    @Test(arguments: [true, false])
    func aPartialListingKeepsValidTicketsAndRejectsUnrelatedFiles(incomplete: Bool) async throws {
        let prefix = InterKnotTicketCatalog.filePrefix
        let impostor = String(repeating: "x", count: prefix.count)
        let server = StubServer { _ in .json("""
        {"query":{"allimages":[\(incomplete ? "{}," : "")
          {"name":"\(impostor)Ticket_December_fake.png","mime":"image/png","width":680,"height":472,
           "sha1":"\(String(repeating: "b", count: 40))","url":"https://example.test/fake.png"},
          {"name":"\(prefix)Ticket_December_2026.png","mime":"image/png","width":680,"height":472,
           "sha1":"\(String(repeating: "a", count: 40))","url":"https://example.test/ticket.png"}]}}
        """) }
        let wiki = MediaWikiClient(session: server.session, apiURL: MediaWikiClient.apiURL)
        #expect(try await wiki.ticketUploads(in: "December").map(\.file) == ["Ticket_December_2026.png"])
    }

    @Test func aNewUploadTakesTurnsWithTheCatalogInItsOwnFrame() async throws {
        let folder = TemporaryFolder()
        let geometry = InterKnotTicketTests.geometry(top: 90, right: 30)
        let original = try InterKnotTicketTests.originalPNG(for: geometry)
        let uploads = catalogFiles + [Upload("Ticket_December_2026.png", sha1: "a", png: original)]
        let wiki = try Self.wiki { uploads }
        let client = InterKnotMediaClient(cacheDirectory: folder.url, session: wiki.session)
        await client.prepare(after: Self.december(2))
        #expect(wiki.requests.compactMap { $0.query("aiprefix") } == ["Inter-Knot_Membership_Ticket_December"])
        #expect(wiki.requests.map(Self.file) == [nil, "Ticket_December_2026.png"])

        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let reopened = InterKnotMediaClient(cacheDirectory: folder.url, session: offline.session)
        let pass = try #require(await reopened.cutout(on: Self.december(3)))
        #expect(pass.ticket.sourceFile == "Ticket_December_2026.png")
        #expect(pass.ticket.geometry == geometry)
        #expect(pass.png == InterKnotTicketCutoutProcessor.cutout(from: original)?.png)
        #expect(offline.requests.isEmpty)
        #expect(await Self.turns(of: client, days: 1...4) == [
            "Ticket_December_2025.png", "Ticket_December.png", "Ticket_December_2026.png", "Ticket_December_2025.png",
        ])
    }

    @Test func todaysPassLoadsWithoutAskingForUploads() async throws {
        let folder = TemporaryFolder()
        let wiki = try Self.wiki { [] }
        let client = InterKnotMediaClient(cacheDirectory: folder.url, session: wiki.session)
        #expect(await client.cutout(on: Self.december(1))?.ticket.stem == "ticket-12-alt")
        #expect(wiki.requests.map(Self.file) == ["Ticket_December_2025.png"])
    }

    @Test func theNextDayIsReadyBeforeTheResetEvenAcrossMonths() async throws {
        let folder = TemporaryFolder()
        let wiki = try Self.wiki { [] }
        let client = InterKnotMediaClient(cacheDirectory: folder.url, session: wiki.session)
        await client.prepare(after: Self.december(1).adding(days: -1))
        await client.prepare(after: Self.december(1))
        #expect(wiki.requests.map(Self.file) == [nil, "Ticket_December_2025.png", "Ticket_December.png"])

        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let reopened = InterKnotMediaClient(cacheDirectory: folder.url, session: offline.session)
        #expect(await Self.turns(of: reopened, days: 1...2) == ["Ticket_December_2025.png", "Ticket_December.png"])
        #expect(offline.requests.isEmpty)
    }

    @Test func asksOnceADayAndMeasuresAFileAgainOnlyWhenItsArtChanges() async throws {
        let folder = TemporaryFolder()
        let first = InterKnotTicketTests.geometry(top: 90, right: 30)
        let second = InterKnotTicketTests.geometry(top: 60)
        let uploads = Mutex([Upload("Ticket_December_2026.png", sha1: "a", png: try InterKnotTicketTests.originalPNG(for: first))])
        let replacement = Upload("Ticket_December_2026.png", sha1: "d", png: try InterKnotTicketTests.originalPNG(for: second))
        let time = Mutex(StoreFixtures.time("2026-12-02T12:00:00Z"))
        let wiki = try Self.wiki { uploads.withLock { $0 } }
        let client = InterKnotMediaClient(cacheDirectory: folder.url, session: wiki.session, now: { time.withLock { $0 } })

        await client.prepare(after: Self.december(2))
        await client.prepare(after: Self.december(2))
        #expect(wiki.requests.map(Self.file) == [nil, "Ticket_December_2026.png"])
        #expect(await client.cutout(on: Self.december(3))?.ticket.geometry == first)

        time.withLock { $0 += 86_400 }
        await client.prepare(after: Self.december(2))
        #expect(wiki.requests.map(Self.file) == [nil, "Ticket_December_2026.png", nil])

        uploads.withLock { $0 = [replacement] }
        time.withLock { $0 += 86_400 }
        await client.prepare(after: Self.december(2))
        #expect(wiki.requests.map(Self.file) == [nil, "Ticket_December_2026.png", nil, nil, "Ticket_December_2026.png"])
        #expect(await client.cutout(on: Self.december(3))?.ticket.geometry == second)
    }

    @Test func anOutageKeepsWhatWasFoundAndABrokenDownloadIsTriedAgain() async throws {
        let folder = TemporaryFolder()
        let upload = Upload("Ticket_December_2026.png", sha1: "a",
                            png: try InterKnotTicketTests.originalPNG(for: InterKnotTicketTests.geometry(top: 90)))
        let down = Mutex<Set<String?>>(["Ticket_December_2026.png"])
        let time = Mutex(StoreFixtures.time("2026-12-02T12:00:00Z"))
        let wiki = try Self.wiki(isDown: { file in down.withLock { $0.contains(file) } }) { [upload] }
        let client = InterKnotMediaClient(cacheDirectory: folder.url, session: wiki.session, now: { time.withLock { $0 } })

        await client.prepare(after: Self.december(2))
        #expect(await client.cutout(on: Self.december(3))?.ticket.stem == "ticket-12-alt")
        down.withLock { $0 = [] }
        await client.prepare(after: Self.december(2))
        #expect(await client.cutout(on: Self.december(3))?.ticket.sourceFile == "Ticket_December_2026.png")

        down.withLock { $0 = [nil] }
        time.withLock { $0 += 86_400 }
        await client.prepare(after: Self.december(2))
        #expect(await client.cutout(on: Self.december(3))?.ticket.sourceFile == "Ticket_December_2026.png")
    }

    @Test func leavesOutEverythingThatIsNotATicketForTheMonth() async throws {
        let folder = TemporaryFolder()
        let ticket = try InterKnotTicketTests.originalPNG(for: InterKnotTicketTests.geometry(top: 90))
        let poster = try InterKnotTicketTests.originalPNG(for: InterKnotTicketTests.geometry(),
                                                          art: [CGRect(x: 0, y: 0, width: 680, height: 472)])
        var wide = Upload("Ticket_December_Wide.png", sha1: "1", png: ticket)
        wide.width = 1024
        var photo = Upload("Ticket_December_Photo.png", sha1: "2", png: ticket)
        photo.mime = "image/jpeg"
        var insecure = Upload("Ticket_December_Plain.png", sha1: "3", png: ticket)
        insecure.url = insecure.url.replacingOccurrences(of: "https:", with: "http:")
        let uploads = catalogFiles + [
            wide, photo, insecure,
            Upload("Ticket_Decemberfest.png", sha1: "4", png: ticket),
            Upload("Ticket_December_Poster.png", sha1: "5", png: poster),
            Upload("Ticket_December_2026.png", sha1: "6", png: ticket),
            Upload("Ticket_December_2026_Copy.png", sha1: "6", png: ticket),
        ]
        let wiki = try Self.wiki { uploads }
        let client = InterKnotMediaClient(cacheDirectory: folder.url, session: wiki.session)
        await client.prepare(after: Self.december(2))
        #expect(wiki.requests.map(Self.file) == [nil, "Ticket_December_Poster.png", "Ticket_December_2026.png"])
        #expect(await Self.turns(of: client, days: 1...4) == [
            "Ticket_December_2025.png", "Ticket_December.png", "Ticket_December_2026.png", "Ticket_December_2025.png",
        ])
    }

    /// Reads the live listing for three months. Set STATION_LIVE_TICKET=1.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["STATION_LIVE_TICKET"] == "1"))
    func readsTheLiveListings() async throws {
        let wiki = MediaWikiClient(session: .shared, apiURL: MediaWikiClient.apiURL)
        for month in ["January", "May", "December"] {
            #expect(try await wiki.ticketUploads(in: month).allSatisfy { $0.file.hasPrefix("Ticket_" + month) })
        }
    }

    private static func december(_ day: Int) -> GameDay {
        GameDay(year: 2026, month: 12, day: day)!
    }

    private static func turns(of client: InterKnotMediaClient, days: ClosedRange<Int>) async -> [String?] {
        var files: [String?] = []
        for day in days { files.append(await client.cutout(on: december(day))?.ticket.sourceFile) }
        return files
    }

    /// The file a request downloads, or nil for the listing.
    private static func file(_ request: RecordedRequest) -> String? {
        request.url.pathComponents.first { $0.hasSuffix(".png") }
            .map { String($0.dropFirst(InterKnotTicketCatalog.filePrefix.count)) }
    }

    /// A wiki that lists `uploads` and serves them along with the catalog's own December tickets.
    private static func wiki(isDown: @escaping @Sendable (String?) -> Bool = { _ in false },
                             _ uploads: @escaping @Sendable () -> [Upload]) throws -> StubServer {
        var originals: [String: Data] = [:]
        for ticket in InterKnotTicketCatalog.tickets(forMonth: 12) {
            originals[ticket.sourceFile] = try InterKnotTicketTests.originalPNG(for: ticket.geometry)
        }
        return StubServer { [originals] request in
            let requested = file(request)
            if isDown(requested) { return .failure(.notConnectedToInternet) }
            guard let requested else {
                let listing = ["query": ["allimages": uploads()]]
                guard let data = try? JSONEncoder().encode(listing) else { return .failure(.badServerResponse) }
                return .json(200, data)
            }
            let upload = uploads().first { $0.name == InterKnotTicketCatalog.filePrefix + requested }
            guard let png = originals[requested] ?? upload?.png else { return .failure(.resourceUnavailable) }
            return .json(200, png)
        }
    }

    private struct Upload: Encodable, Sendable {
        let name: String
        var url: String
        var mime = "image/png"
        let sha1: String
        var width = 680
        let height = 472
        let png: Data

        init(_ file: String, sha1: Character, png: Data = Data()) {
            name = InterKnotTicketCatalog.filePrefix + file
            url = "https://static.wikia.nocookie.net/zenless-zone-zero/images/a/ab/\(name)/revision/latest?cb=\(sha1)"
            self.sha1 = String(repeating: sha1, count: 40)
            self.png = png
        }

        private enum CodingKeys: String, CodingKey { case name, url, mime, sha1, width, height }
    }
}
