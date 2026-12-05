import Foundation
import Testing
@testable import StationCore

struct PublicBannersFeedClientTests {
    let iso = ISO8601DateFormatter()

    func fixture() throws -> Data {
        try Fixture.data("Catalog/banners-fandom-2026-12-04.json")
    }

    func banner(_ id: String) throws -> SignalBanner {
        try #require(try PublicBannersFeedClient.parse(fixture()).first { $0.id == id })
    }

    @Test func parsesEveryChannelPageOfTheRealCategoryAnswer() throws {
        let banners = try PublicBannersFeedClient.parse(fixture())
        #expect(banners.count == 16)
        #expect(Set(banners.map(\.version)) == ["3.3", "3.4"])
    }

    @Test func readsInfoboxAndPoolIntoABanner() throws {
        let sunbringer = try banner("Burning Night Into Day/2026-12-02")
        #expect(sunbringer.name == "Burning Night Into Day")
        #expect(sunbringer.channel == .exclusive)
        #expect(sunbringer.featuredS == ["Sunbringer"])
        #expect(sunbringer.featuredA == [])
        #expect(sunbringer.version == "3.4")
        #expect(sunbringer.phase == 1)
        #expect(sunbringer.window.start == .instant(iso.date(from: "2026-12-02T03:00:00Z")!))
        #expect(sunbringer.window.end == .serverLocal(EventTime.WallClock("2027-01-12T14:59:59")!))
        #expect(sunbringer.window.interval(on: .america).end == iso.date(from: "2027-01-12T19:59:59Z"))

        let severian = try banner("Answers in the Wind/2026-11-11")
        #expect(severian.featuredS == ["Severian Lowell"])
        #expect(severian.featuredA == ["Pulchra Fellini", "Nicole Demara"])
        #expect((severian.version, severian.phase) == ("3.3", 2))
        #expect(severian.window.interval(on: .america).start == iso.date(from: "2026-11-11T17:00:00Z"))

        let grip = try banner("Incarcerating Grip/2026-11-11")
        #expect(grip.channel == .wEngine)
        #expect(grip.featuredS == ["Incarcerating Grip"])
        #expect(grip.featuredA == ["Box Cutter", "The Vault"])

        let kafka = try banner("Final Act's Nocturne/2027-01-01")
        #expect((kafka.featuredS, kafka.version, kafka.phase) == (["Kafka"], "3.4", 2))
        #expect(try banner("Into the Flames of Life/2026-10-21").phase == 1)
    }

    @Test func featuredAgentsResolveInTheBundledCatalog() throws {
        let catalog = PublicCatalog.bundled
        let names = try PublicBannersFeedClient.parse(fixture()).filter { $0.channel == .exclusive }
            .flatMap { $0.featuredS + $0.featuredA }
        #expect(names.filter { catalog.agent(named: $0) == nil } == [])
    }

    @Test func returnsActiveAndUpcomingBannersForTheServer() async throws {
        let fixture = try fixture()
        let server = StubServer { _ in .json(200, fixture) }
        let client = PublicBannersFeedClient(session: server.session, now: { CatalogSample.fixtureNow })
        let feed = await client.banners(on: .america)
        #expect(feed.origin == .live(fetchedAt: CatalogSample.fixtureNow))
        #expect(feed.content.map(\.name) == [
            "Burning Night Into Day", "Radiant Timbre", "Dragonfire Mirage", "Iridescent Starsong",
            "Final Act's Nocturne", "Sworn to Noble Courage", "Practiced Perfection", "Requiem Araneae",
        ])
        #expect(feed.content.map(\.phase) == [1, 1, 1, 1, 2, 2, 2, 2])
        let request = try #require(server.requests.first)
        #expect(request.url.host == "zenless-zone-zero.fandom.com")
        #expect(request.query("generator") == "categorymembers")
        #expect(request.query("gcmtitle") == "Category:Signal Searches by Date Descending")
        #expect(request.query("gcmlimit") == "16")
        #expect(request.query("rvprop") == "content")
    }

    @Test func aBannerEndingAtServerTimeStaysActiveLongerInAmerica() async throws {
        let fixture = try fixture()
        let server = StubServer { _ in .json(200, fixture) }
        let moment = iso.date(from: "2026-12-01T18:00:00Z")!
        let client = PublicBannersFeedClient(session: server.session, now: { moment })
        let america = await client.banners(on: .america).content.map(\.name)
        let asia = await client.banners(on: .asia).content.map(\.name)
        #expect(america.contains("Answers in the Wind"))
        #expect(!asia.contains("Answers in the Wind"))
    }

    @Test(arguments: [
        (StubReply.failure(.notConnectedToInternet), CatalogError.offline),
        (.json("Bad Gateway", status: 502), .httpStatus(502)),
        (.json(#"{"batchcomplete": true}"#), .malformed),
        (.json(#"{"query": {"pages": [{"title": "Signal Search", "revisions": [{"slots": {"main": {"content": "Just prose"}}}]}]}}"#),
         .malformed),
    ])
    func fallsBackToTheBundledSnapshot(reply: StubReply, reason: CatalogError) async {
        let server = StubServer { _ in reply }
        let client = PublicBannersFeedClient(session: server.session, now: { CatalogSample.fixtureNow })
        let feed = await client.banners(on: .america)
        #expect(feed.origin == .bundled(fallbackFrom: reason))
        #expect(feed.content == PublicBannersFeedClient.current(PublicBannersFeedClient.bundled,
                                                                at: CatalogSample.fixtureNow, on: .america))
        #expect(!feed.content.isEmpty)
    }
}
