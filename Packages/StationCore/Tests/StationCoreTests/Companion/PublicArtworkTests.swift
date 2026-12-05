import Foundation
import Synchronization
import Testing
@testable import StationCore

struct PublicArtworkTests {
    let start = Date(timeIntervalSince1970: 1_796_400_000)
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    @Test func loadsAllRiduPacksAndReopensTheCatalogOffline() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = StubServer { request in
            switch request.query("last_id") {
            case nil:
                .json("""
                {"retcode":0,"data":{"list":[
                   {"id":"8","title":"Ridu Stroll Sticker Pack 8","url":"https://art.example/8.png","details":[
                    {"id":"82","url":"https://upload-os-bbs.hoyolab.com/82.png?x-oss-process=image/format,webp","sort":2},
                    {"id":"81","url":"https://art.example/81.png","sort":1}]},
                   {"id":"9","title":"Different Game Stickers","details":[
                    {"id":"91","url":"https://art.example/91.png","sort":1}]}],"is_last":false,"last_id":"99"}}
                """)
            case "99":
                .json(#"{"retcode":0,"data":{"list":[],"is_last":false,"last_id":"199"}}"#)
            case "199":
                .json("""
                {"retcode":0,"data":{"list":[{"id":"7","title":"Ridu Stroll Sticker Pack 7","details":[
                 {"id":"71","url":"https://art.example/71.png","sort":0}]}],"is_last":true,"last_id":"0"}}
                """)
            default: .failure(.unsupportedURL)
            }
        }
        let start = start
        let client = RiduStrollClient(cacheDirectory: directory, session: server.session, now: { start })
        let catalog = try await client.catalog()
        #expect(catalog.packs.map(\.id) == ["8", "7"])
        #expect(catalog.pack(id: "8")?.stickers.map(\.id) == ["81", "82"])
        #expect(catalog.sticker(id: "82")?.imageURL.absoluteString == "https://upload-os-bbs.hoyolab.com/82.png")
        #expect(catalog.stickers(for: AgentID(1), associations: [AgentID(1): ["81", "71"]]).map(\.id) == ["81", "71"])
        #expect(server.requests.allSatisfy { $0.query("type") == "3" && $0.query("gids") == "8"
            && $0.query("page_size") == "100" && $0.header("Cookie") == nil })

        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let reopened = RiduStrollClient(cacheDirectory: directory, session: offline.session,
                                       now: { start.addingTimeInterval(90_000) })
        #expect(try await reopened.catalog() == catalog)
    }

    @Test func rejectsAnEmptyNonAdvancingStickerCatalog() async throws {
        let corrupt = StubServer { _ in .json(#"{"retcode":0,"data":{"list":[],"is_last":false,"last_id":"0"}}"#) }
        let client = RiduStrollClient(cacheDirectory: directory, session: corrupt.session)
        await #expect(throws: CatalogError.malformed) { try await client.catalog() }
    }

    @Test func resolvesDatedTicketThenMonthOnlyAndCachesTheRequestedMonth() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let december = HoYoLABFixtures.time("2026-12-04T12:00:00Z")
        let january = HoYoLABFixtures.time("2027-01-02T12:00:00Z")
        let server = StubServer { request in
            switch request.query("titles") {
            case "File:Inter-Knot Membership Ticket December.png":
                Self.image("https://art.example/dec.png")
            case "File:Inter-Knot Membership Ticket January 2027.png":
                Self.image("https://art.example/jan-2027.png")
            default:
                .json(#"{"query":{"pages":{"-1":{"title":"File:Missing","missing":""}}}}"#)
            }
        }
        let client = InterKnotMediaClient(cacheDirectory: directory, session: server.session, now: { december })
        let ticket = try await client.ticket()
        #expect(ticket.year == 2026 && ticket.month == 12)
        #expect(ticket.fileTitle == "File:Inter-Knot Membership Ticket December.png")
        #expect(ticket.imageURL.absoluteString == "https://art.example/dec.png")
        #expect(try await client.ticket(at: january).imageURL.absoluteString == "https://art.example/jan-2027.png")
        #expect(server.requests.compactMap { $0.query("titles") } == [
            "File:Inter-Knot Membership Ticket December 2026.png",
            "File:Inter-Knot Membership Ticket December.png",
            "File:Inter-Knot Membership Ticket January 2027.png",
        ])

        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let reopened = InterKnotMediaClient(cacheDirectory: directory, session: offline.session, now: { january })
        #expect(try await reopened.ticket(at: december) == ticket)
    }

    @Test func cachedValueReturnsDuringRevalidationAndUpdatesOnSuccess() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = Mutex(start)
        let cache = CompanionCache<String>(directory: directory, namespace: "fixture", freshFor: 60,
                                           now: { clock.withLock { $0 } })
        #expect(try await cache.value(for: "ticket") { "first" } == "first")
        clock.withLock { $0 = $0.addingTimeInterval(61) }
        #expect(try await cache.value(for: "ticket", staleWhileRevalidate: true) { "updated" } == "first")
        #expect(try await cache.value(for: "ticket") { throw CatalogError.offline } == "updated")
        let reopened = CompanionCache<String>(directory: directory, namespace: "fixture", freshFor: 60,
                                              now: { clock.withLock { $0 } })
        #expect(try await reopened.value(for: "ticket") { throw CatalogError.offline } == "updated")
    }

    @Test func eventArtPrefersStaticWikiStillsAndHasComingFallback() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = StubServer { request in
            switch request.query("titles") {
            case "Training_Event":
                .json(#"{"query":{"pages":[{"title":"Training Event","revisions":[{"slots":{"main":{"content":"{{Event Infobox|image=Event Still.jpg}}"}}}]}]}}"#)
            case "File:Event Still.jpg":
                Self.image("https://art.example/Event_Still.jpg/revision/latest?cb=1")
            default:
                .json(#"{"query":{"pages":[{"title":"Coming","missing":true}]}}"#)
            }
        }
        let events = EventArtworkClient(cacheDirectory: directory, session: server.session)
        let gif = URL(string: "https://art.example/cover.GIF?size=7600000")!
        let fallback = URL(string: "https://art.example/version.png")!
        let window = try #require(EventWindow(start: .instant(start), end: .instant(start.addingTimeInterval(3600))))
        let event = GameEvent(id: "one", name: "Training Event", kind: .other, window: window, rewards: [], summary: "", cover: gif)
        let upcoming = GameEvent(id: "coming", name: "Coming", kind: .other, window: window, rewards: [], summary: "", cover: nil)

        #expect(await events.candidates(for: event).map(\.absoluteString) == [
            "https://art.example/Event_Still.jpg/revision/latest?cb=1", gif.absoluteString,
        ])
        #expect(await events.candidates(for: upcoming, fallback: fallback) == [fallback])
        #expect(event.artworkCandidates(staticCovers: [fallback], fallback: fallback) == [fallback, gif])
        #expect(event.artworkCandidates(fallback: fallback) == [gif, fallback])
    }

    @Test func newEventArtIsDiscoveredAfterTheMissingEntryExpires() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = Mutex(start)
        let published = Mutex(false)
        let server = StubServer { request in
            if request.query("prop") == "imageinfo" { return Self.image("https://art.example/new.png") }
            if published.withLock({ $0 }) {
                return .json(#"{"query":{"pages":[{"title":"New Event","revisions":[{"*":"{{Event Infobox|image=New.png}}"}]}]}}"#)
            }
            return .json(#"{"query":{"pages":[{"title":"New Event","missing":true}]}}"#)
        }
        let events = EventArtworkClient(cacheDirectory: directory, session: server.session, now: { clock.withLock { $0 } })
        let window = try #require(EventWindow(start: .instant(start), end: .instant(start.addingTimeInterval(3600))))
        let event = GameEvent(id: "new", name: "New Event", kind: .other, window: window, rewards: [], summary: "", cover: nil)
        let fallback = URL(string: "https://art.example/version.png")!
        #expect(await events.candidates(for: event, fallback: fallback) == [fallback])
        published.withLock { $0 = true }
        #expect(await events.candidates(for: event, fallback: fallback) == [fallback])
        clock.withLock { $0 = $0.addingTimeInterval(22_000) }
        #expect(await events.candidates(for: event, fallback: fallback).map(\.absoluteString) == [
            "https://art.example/new.png", fallback.absoluteString,
        ])
    }

    private static func image(_ url: String) -> StubReply {
        .json(#"{"query":{"pages":{"1":{"title":"File:Fixture","imageinfo":[{"url":"\#(url)"}]}}}}"#)
    }
}
