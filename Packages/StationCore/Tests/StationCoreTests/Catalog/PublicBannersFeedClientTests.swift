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
        let server = StubServer { request in
            if request.url == PublicBannersFeedClient.defaultOTAURL {
                return .json("OTA unavailable", status: 500)
            }
            return .json(200, fixture)
        }
        let client = PublicBannersFeedClient(session: server.session, now: { CatalogSample.fixtureNow })
        let feed = await client.banners(on: .america)
        #expect(feed.origin == .live(fetchedAt: CatalogSample.fixtureNow))
        #expect(feed.content.map(\.name) == [
            "Burning Night Into Day", "Radiant Timbre", "Dragonfire Mirage", "Iridescent Starsong",
            "Final Act's Nocturne", "Sworn to Noble Courage", "Practiced Perfection", "Requiem Araneae",
        ])
        #expect(feed.content.map(\.phase) == [1, 1, 1, 1, 2, 2, 2, 2])
        #expect(server.requests.first?.url == PublicBannersFeedClient.defaultOTAURL)
        let request = try #require(server.requests.last)
        #expect(request.url.host == "zenless-zone-zero.fandom.com")
        #expect(request.query("generator") == "categorymembers")
        #expect(request.query("gcmtitle") == "Category:Signal Searches by Date Descending")
        #expect(request.query("gcmlimit") == "16")
        #expect(request.query("rvprop") == "content")
    }

    @Test func supportsOTAPrimaryETag304DiskFallbackCorruptFallbackAndFutureBannerChannels() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appending(path: "banners.json")

        let start = EventTime.instant(iso.date(from: "2026-12-02T03:00:00Z")!)
        let end = EventTime.instant(iso.date(from: "2027-01-12T22:00:00Z")!)
        let window = try #require(EventWindow(start: start, end: end))
        let validBanner = SignalBanner(id: "Future/2026-12-02", name: "Starlight Signal", channel: .exclusive,
                                       featuredS: ["Sunbringer"], featuredA: ["Anby"], version: "3.5", phase: 1,
                                       window: window)
        let encodedValid = try JSONSerialization.jsonObject(with: CatalogJSON.encoder.encode(validBanner))
        let futureUnknownChannel: [String: Any] = [
            "id": "Chronicle/2026-12-02", "name": "Chronicle Wish", "channel": "chronicleChannel",
            "featuredS": ["FutureAgent"], "featuredA": [], "version": "3.5", "phase": 1,
            "window": try JSONSerialization.jsonObject(with: CatalogJSON.encoder.encode(window)),
        ]
        let otaBody = try JSONSerialization.data(withJSONObject: [
            "schemaVersion": 1,
            "generatedAt": "2026-12-10T00:00:00Z",
            "banners": [encodedValid, futureUnknownChannel],
            "extraTopLevel": true,
        ])

        // 1. OTA primary succeeds and drops only the unknown future channel
        let tag = #"W/"banners-ota-1""#
        let otaServer = StubServer { _ in .json(200, otaBody, headers: ["ETag": tag]) }
        let first = await PublicBannersFeedClient(session: otaServer.session, now: { CatalogSample.fixtureNow })
            .banners(on: .america, caching: cache)
        #expect(otaServer.requests.map(\.url) == [PublicBannersFeedClient.defaultOTAURL])
        #expect(first.origin == .live(fetchedAt: CatalogSample.fixtureNow))
        #expect(first.content == [validBanner])
        #expect(try cache.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(try CatalogCache.metadataURL(for: cache).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

        // 2. 304 Not Modified reuses cached banners with If-None-Match
        let later = CatalogSample.fixtureNow.addingTimeInterval(180)
        let unchangedServer = StubServer { _ in .json("", status: 304) }
        let revalidated = await PublicBannersFeedClient(session: unchangedServer.session, now: { later })
            .banners(on: .america, caching: cache)
        #expect(unchangedServer.requests.first?.header("If-None-Match") == tag)
        #expect(revalidated.origin == .live(fetchedAt: later))
        #expect(revalidated.content == [validBanner])

        // 3. Both OTA and direct upstream down -> disk cache fallback
        let outageServer = StubServer { _ in .json("Down", status: 503) }
        let fromDisk = await PublicBannersFeedClient(session: outageServer.session, now: { later })
            .banners(on: .america, caching: cache)
        #expect(fromDisk.origin == .live(fetchedAt: later))
        #expect(fromDisk.content == [validBanner])

        // 4. Corrupt disk cache + outage -> bundled fallback
        try Data("corrupt".utf8).write(to: cache)
        let offlineServer = StubServer { _ in .failure(.notConnectedToInternet) }
        let fromBundle = await PublicBannersFeedClient(session: offlineServer.session, now: { later })
            .banners(on: .america, caching: cache)
        #expect(fromBundle.origin == .bundled(fallbackFrom: .offline))
        #expect(fromBundle.content == PublicBannersFeedClient.current(PublicBannersFeedClient.bundled,
                                                                      at: later, on: .america))
        #expect(offlineServer.requests.allSatisfy { $0.header("If-None-Match") == nil })
    }

    @Test func decodesPublishedFlatTimeBannersV1SchemaWithoutFallingBackToUpstream() async throws {
        let publishedBannersV1 = Data("""
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-17T18:00:00Z",
          "banners": [
            {
              "id": "Burning Night Into Day/2026-12-02",
              "name": "Burning Night Into Day",
              "channel": "exclusive",
              "featuredS": ["Sunbringer"],
              "featuredA": ["Anby", "Nicole Demara"],
              "version": "3.4",
              "phase": 1,
              "startTime": "2026-12-02T11:00:00",
              "startTimeOffset": "GMT+8",
              "endTime": "2027-01-12T14:59:59",
              "endTimeOffset": null
            },
            {
              "id": "Radiant Timbre/2026-12-02",
              "name": "Radiant Timbre",
              "channel": "wEngine",
              "featuredS": ["Radiant Timbre"],
              "featuredA": ["Box Cutter"],
              "version": "3.4",
              "phase": 1,
              "startTime": "2026-12-02T11:00:00",
              "startTimeOffset": "GMT+8",
              "endTime": "2027-01-12T14:59:59",
              "endTimeOffset": null
            },
            {
              "id": "Future Channel/2026-12-02",
              "name": "Future Channel",
              "channel": "chronicle",
              "featuredS": ["FutureAgent"],
              "featuredA": [],
              "version": "3.4",
              "phase": 1,
              "startTime": "2026-12-02T11:00:00",
              "startTimeOffset": "GMT+8",
              "endTime": "2027-01-12T14:59:59",
              "endTimeOffset": null
            }
          ]
        }
        """.utf8)

        let server = StubServer { request in
            if request.url == PublicBannersFeedClient.defaultOTAURL {
                return .json(200, publishedBannersV1, headers: ["ETag": #"W/"banners-flat-1""#])
            }
            return .json("must not fall back to fandom", status: 500)
        }
        let feed = await PublicBannersFeedClient(session: server.session, now: { CatalogSample.fixtureNow })
            .banners(on: .america)
        #expect(server.requests.map(\.url) == [PublicBannersFeedClient.defaultOTAURL])
        #expect(feed.origin == .live(fetchedAt: CatalogSample.fixtureNow))
        #expect(feed.content.count == 2)
        let exclusive = try #require(feed.content.first { $0.channel == .exclusive })
        #expect(exclusive.id == "Burning Night Into Day/2026-12-02")
        #expect(exclusive.name == "Burning Night Into Day")
        #expect(exclusive.featuredS == ["Sunbringer"])
        #expect(exclusive.featuredA == ["Anby", "Nicole Demara"])
        #expect(exclusive.version == "3.4")
        #expect(exclusive.phase == 1)
        #expect(exclusive.window.start == .instant(iso.date(from: "2026-12-02T03:00:00Z")!))
        #expect(exclusive.window.end == .serverLocal(EventTime.WallClock("2027-01-12T14:59:59")!))
        #expect(exclusive.window.interval(on: .america).end == iso.date(from: "2027-01-12T19:59:59Z"))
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

    @Test func throwsUnsupportedSchemaBeforeDecodingV1BannerFields() async throws {
        let v2ChangedBanners = Data(#"{"schemaVersion": 2, "generatedAt": 1765324800, "banners": {"grouped": true}}"#.utf8)
        let v2ChangedQuery = Data(#"{"schemaVersion": 2, "query": "changed"}"#.utf8)
        let v2MissingFields = Data(#"{"schemaVersion": 2, "v2Entries": []}"#.utf8)

        #expect(throws: CatalogError.unsupportedSchema(2)) {
            try PublicBannersFeedClient.parse(v2ChangedBanners)
        }
        #expect(throws: CatalogError.unsupportedSchema(2)) {
            try PublicBannersFeedClient.parseWithMetadata(v2ChangedQuery)
        }
        #expect(throws: CatalogError.unsupportedSchema(2)) {
            try PublicBannersFeedClient.parse(v2MissingFields)
        }

        let server = StubServer { _ in .json(200, v2ChangedBanners) }
        let feed = await PublicBannersFeedClient(session: server.session, now: { CatalogSample.fixtureNow })
            .banners(on: .america)
        #expect(feed.origin == .bundled(fallbackFrom: .unsupportedSchema(2)))
        #expect(feed.content == PublicBannersFeedClient.current(PublicBannersFeedClient.bundled,
                                                                at: CatalogSample.fixtureNow, on: .america))
    }

    @Test func makeRequestBuildsQueryAndRejectsMalformedAPIURLs() async throws {
        let server = StubServer { _ in .json("unused", status: 500) }
        let validClient = PublicBannersFeedClient(session: server.session, now: { CatalogSample.fixtureNow })
        let built = try validClient.makeRequest()
        let url = try #require(built.url)
        #expect(url.host() == "zenless-zone-zero.fandom.com")
        let queryItems = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let query = Dictionary(queryItems.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        #expect(query["action"] == "query")
        #expect(query["format"] == "json")
        #expect(query["formatversion"] == "2")
        #expect(query["generator"] == "categorymembers")
        #expect(query["gcmtitle"] == PublicBannersFeedClient.category)
        #expect(query["gcmlimit"] == String(PublicBannersFeedClient.newestPageCount))
        #expect(query["prop"] == "revisions")
        #expect(query["rvprop"] == "content")
        #expect(query["rvslots"] == "main")

        let invalidAPIs: [URL] = [
            try #require(URL(string: "https:")),
            try #require(URL(string: "https:/api.php")),
            try #require(URL(string: "relative/api.php")),
            URL(filePath: "/tmp/api.php"),
        ]
        for badAPI in invalidAPIs {
            let badClient = PublicBannersFeedClient(session: server.session, now: { CatalogSample.fixtureNow },
                                                    otaURL: nil, api: badAPI)
            #expect(throws: CatalogError.malformed) {
                try badClient.makeRequest()
            }
        }

        let noOTAServer = StubServer { _ in .json("should not be called", status: 500) }
        let malformedOnly = PublicBannersFeedClient(session: noOTAServer.session, now: { CatalogSample.fixtureNow },
                                                    otaURL: nil, api: try #require(URL(string: "https:")))
        let fallback = await malformedOnly.banners(on: .america)
        #expect(noOTAServer.requests.isEmpty)
        #expect(fallback.origin == .bundled(fallbackFrom: .malformed))

        let validOTA = Data("""
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-10T00:00:00Z",
          "banners": [
            {
              "id": "OTA/2026-12-02",
              "name": "OTA Banner",
              "channel": "exclusive",
              "featuredS": ["Sunbringer"],
              "featuredA": ["Anby"],
              "version": "3.4",
              "phase": 1,
              "startTime": "2026-12-02T11:00:00",
              "startTimeOffset": "GMT+8",
              "endTime": "2027-01-12T14:59:59"
            }
          ]
        }
        """.utf8)
        let otaOnlyServer = StubServer { _ in .json(200, validOTA) }
        let otaWithBadAPI = PublicBannersFeedClient(session: otaOnlyServer.session, now: { CatalogSample.fixtureNow },
                                                    otaURL: PublicBannersFeedClient.defaultOTAURL,
                                                    api: try #require(URL(string: "https:")))
        let fromOTA = await otaWithBadAPI.banners(on: .america)
        #expect(fromOTA.origin == .live(fetchedAt: CatalogSample.fixtureNow))
        #expect(fromOTA.content.map(\.name) == ["OTA Banner"])
    }

    @Test func rejectsFutureSkewedCachedBannersAndMetadata() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appending(path: "banners.json")
        let poisonedDate = try #require(iso.date(from: "2099-01-01T00:00:00Z"))
        let validDate = try #require(iso.date(from: "2026-12-10T00:00:00Z"))

        let poisonedBody = Data("""
        {
          "schemaVersion": 1,
          "generatedAt": "2099-01-01T00:00:00Z",
          "banners": [
            {
              "id": "Poison/2026-12-02",
              "name": "Poisoned Banner",
              "channel": "exclusive",
              "featuredS": ["Sunbringer"],
              "featuredA": [],
              "version": "9.9",
              "phase": 1,
              "startTime": "2026-12-02T11:00:00",
              "startTimeOffset": "GMT+8",
              "endTime": "2027-01-12T14:59:59"
            }
          ]
        }
        """.utf8)
        let validBody = Data("""
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-10T00:00:00Z",
          "banners": [
            {
              "id": "Valid/2026-12-02",
              "name": "Valid Banner",
              "channel": "exclusive",
              "featuredS": ["Sunbringer"],
              "featuredA": [],
              "version": "3.5",
              "phase": 1,
              "startTime": "2026-12-02T11:00:00",
              "startTimeOffset": "GMT+8",
              "endTime": "2027-01-12T14:59:59"
            }
          ]
        }
        """.utf8)

        CatalogCache.keep(poisonedBody, at: cache, source: PublicBannersFeedClient.defaultOTAURL,
                          etag: #"W/"poison""#, fetchedAt: CatalogSample.fixtureNow, generatedAt: poisonedDate)
        #expect(PublicBannersFeedClient.cached(at: cache, now: CatalogSample.fixtureNow, on: .america) == nil)

        let offlineServer = StubServer { _ in .failure(.notConnectedToInternet) }
        let fallback = await PublicBannersFeedClient(session: offlineServer.session, now: { CatalogSample.fixtureNow })
            .banners(on: .america, caching: cache)
        #expect(fallback.origin == .bundled(fallbackFrom: .offline))
        #expect(offlineServer.requests.allSatisfy { $0.header("If-None-Match") == nil })

        let recoveryServer = StubServer { _ in .json(200, validBody) }
        let recovered = await PublicBannersFeedClient(session: recoveryServer.session, now: { CatalogSample.fixtureNow })
            .banners(on: .america, caching: cache)
        #expect(recovered.origin == .live(fetchedAt: CatalogSample.fixtureNow))
        #expect(recovered.content.map(\.name) == ["Valid Banner"])

        // Poisoned sidecar metadata timestamp with a valid body is also rejected
        CatalogCache.keep(validBody, at: cache, source: PublicBannersFeedClient.defaultOTAURL,
                          etag: #"W/"bad-meta""#, fetchedAt: CatalogSample.fixtureNow, generatedAt: poisonedDate)
        #expect(PublicBannersFeedClient.cached(at: cache, now: CatalogSample.fixtureNow, on: .america) == nil)

        // Valid timestamp passes default skew and fails when exceeding a tighter configured skew
        CatalogCache.keep(validBody, at: cache, source: PublicBannersFeedClient.defaultOTAURL,
                          etag: #"W/"good""#, fetchedAt: CatalogSample.fixtureNow, generatedAt: validDate)
        #expect(PublicBannersFeedClient.cached(at: cache, now: CatalogSample.fixtureNow, on: .america)?
            .content.map(\.name) == ["Valid Banner"])
        #expect(PublicBannersFeedClient.cached(at: cache, now: CatalogSample.fixtureNow,
                                               on: .america, maxFutureSkew: 60) == nil)
    }
}
