import Foundation
import Testing
@testable import StationCore

struct PublicEventsFeedClientTests {
    let iso = ISO8601DateFormatter()

    func snapshot() throws -> PublicEventsFeedClient.Snapshot {
        try PublicEventsFeedClient.parse(Fixture.data("Catalog/events-zzz-en-US-2026-12-04.json"))
    }

    func event(_ name: String) throws -> GameEvent {
        try #require(try snapshot().events.first { $0.name == name })
    }

    @Test func repeatedFeedRowsShareOneClaimButLaterRunsStaySeparate() throws {
        let data = Data("""
        {"version":"3.4","versionName":"Test","startTime":"2026-10-20T06:00:00","endTime":"2026-12-01T06:00:00",
         "activities":[
          {"name":"Patrol","startTime":"2026-11-01T04:00:00","endTime":"2026-11-02T03:59:59"},
          {"name":"Patrol","startTime":"2026-11-01 04:00:00","endTime":"2026-11-02T03:59:59"},
          {"name":"Patrol","startTime":"2026-11-08T04:00:00","endTime":"2026-11-09T03:59:59"}]}
        """.utf8)
        let events = try PublicEventsFeedClient.parse(data).events
        #expect(events.map { $0.start.instant(on: .america) } == [
            iso.date(from: "2026-11-01T09:00:00Z"), iso.date(from: "2026-11-08T09:00:00Z"),
        ])
    }

    @Test func parsesTheRealFeedWithItsVersion() throws {
        let snapshot = try snapshot()
        #expect(snapshot.version == "3.4")
        #expect(snapshot.versionName == "The Finality of the Day")
        #expect(snapshot.events.count == 15)
        #expect(snapshot.versionWindow.interval(on: .america)
            == DateInterval(start: iso.date(from: "2026-12-01T22:00:00Z")!, end: iso.date(from: "2027-01-12T22:00:00Z")!))
    }

    @Test func updateBoundTimesAreUTCPlus8AndResetTimesAreServerTime() throws {
        let program = try event("All-New Program")
        #expect(program.start == .instant(iso.date(from: "2026-12-02T03:00:00Z")!))
        #expect(program.end == .serverLocal(EventTime.WallClock("2027-01-12T03:59:59")!))
        #expect(program.window.interval(on: .america).end == iso.date(from: "2027-01-12T08:59:59Z"))

        let hypothesis = try event("Potential Hypothesis: Thundering Feather")
        #expect(hypothesis.window.interval(on: .america).end == iso.date(from: "2027-01-12T21:59:59Z"))
        #expect(hypothesis.window.interval(on: .asia).end == iso.date(from: "2027-01-12T21:59:59Z"))

        let patrol = try event("Advanced Bounty: Area Patrol")
        #expect(patrol.window.interval(on: .america)
            == DateInterval(start: iso.date(from: "2026-12-14T09:00:00Z")!, end: iso.date(from: "2026-12-19T08:59:59Z")!))

        let teaParty = try event("Speak Your Mind Tea Party!")
        #expect(teaParty.window.interval(on: .america).start == iso.date(from: "2026-12-09T15:00:00Z"))
    }

    @Test func classifiesEveryEventInTheRealFeed() throws {
        let kinds = Dictionary(uniqueKeysWithValues: try snapshot().events.map { ($0.name, $0.kind) })
        #expect(kinds == [
            "Special Visitor": .login,
            "Lost in a Theatrical Dream": .story,
            "Potential Hypothesis: Thundering Feather": .combat,
            "All-New Program": .login,
            "Enigma of the Labyrinth: Auction Tycoon": .minigame,
            "Opening Act: Enter the Knight": .combat,
            "Speak Your Mind Tea Party!": .story,
            "Advanced Bounty: Area Patrol": .doubleDrop(.areaPatrol),
            "Unbelievable Heart!": .other,
            "Starbound Rendezvous": .login,
            "\"En-Nah\" Into Your Lap": .login,
            "Operation Maximum Decibels": .other,
            "Surprises Are on the Way": .login,
            "Snap! Tracking Hot Topics!": .other,
            "Data Bounty: Combat Simulation": .doubleDrop(.combatSimulation),
        ])
    }

    @Test(arguments: [
        ("Advanced Bounty: Routine Cleanup", "During the event, Routine Cleanup rewards will be doubled.",
         EventKind.doubleDrop(.routineCleanup)),
        ("Double Trouble", "During the event, Hollow Zero rewards will be doubled.", .other),
        ("Boopon Bazaar", "Visit the event shop to exchange tokens for Boopons.", .shop),
        ("Ridu Weekly", "Complete the event story to obtain Polychromes.", .story),
        ("Bangboo Kart", "Race in the minigame to earn Denny.", .minigame),
    ])
    func classifiesByNameAndDescription(name: String, summary: String, expected: EventKind) {
        #expect(PublicEventsFeedClient.kind(name: name, summary: summary) == expected)
    }

    @Test func parsesRewardsFromDescriptions() throws {
        let rewards = Dictionary(uniqueKeysWithValues: try snapshot().events.map { ($0.name, $0.rewards) })
        #expect(rewards["All-New Program"] == ["Encrypted Master Tape ×10"])
        #expect(rewards["Special Visitor"] == [
            "limited S-Rank Agent Robin", "upgrade supplies that will level up your Agent to Lv. 40",
            "two-piece set Drive Disc Yunkui Tales", "four-piece set Drive Disc Bunny in Wonderland",
        ])
        #expect(rewards["Lost in a Theatrical Dream"] == [
            "collab-exclusive Bangboo Pom-Pom", "Hamster Cage Pass", "event-exclusive title \"The Hunt Begins\"",
            "Polychromes", "upgrade materials",
        ])
        #expect(rewards["Opening Act: Enter the Knight"] == ["Polychromes", "Hi-Fi Master Copies"])
        #expect(rewards["Starbound Rendezvous"] == ["Polychrome ×240", "Proxy Accessory \"Pom-Pom Plush\""])
        #expect(rewards["Surprises Are on the Way"] == ["Polychrome ×1,600"])
        #expect(rewards["Snap! Tracking Hot Topics!"] == ["Tuning Calibrator", "Polychromes", "Boopons"])
        #expect(rewards["Advanced Bounty: Area Patrol"] == [])
    }

    @Test func keepsCoversOnlyWhenTheFeedHasOne() throws {
        #expect(try event("Special Visitor").cover?.host == "fastcdn.hoyoverse.com")
        #expect(try event("Enigma of the Labyrinth: Auction Tycoon").cover == nil)
    }

    @Test func usesTheVersionStillForAnEventWithoutArtwork() throws {
        let snapshot = try snapshot()
        let upcoming = try event("Enigma of the Labyrinth: Auction Tycoon")
        let candidates = upcoming.artworkCandidates(fallback: snapshot.versionCover)
        #expect(candidates.map(\.absoluteString) == [
            "https://fastcdn.hoyoverse.com/content-v2/nap/167559/5060f1b942be55814769dd3373f4bab2_6531141172682881630.jpg",
        ])
    }

    @Test func currentEventsDependOnTheServer() throws {
        let snapshot = try snapshot()
        let moment = iso.date(from: "2027-01-12T05:00:00Z")!
        let america = Set(snapshot.current(at: moment, on: .america).map(\.name))
        let asia = Set(snapshot.current(at: moment, on: .asia).map(\.name))
        #expect(america.subtracting(asia) == ["Lost in a Theatrical Dream", "All-New Program", "Starbound Rendezvous",
                                               "\"En-Nah\" Into Your Lap", "Operation Maximum Decibels",
                                               "Surprises Are on the Way", "Snap! Tracking Hot Topics!",
                                               "Data Bounty: Combat Simulation"])
        #expect(asia == ["Special Visitor", "Potential Hypothesis: Thundering Feather",
                         "Enigma of the Labyrinth: Auction Tycoon", "Opening Act: Enter the Knight"])
    }

    @Test func fetchReturnsTheLiveFeed() async throws {
        let fixture = try Fixture.data("Catalog/events-zzz-en-US-2026-12-04.json")
        let server = StubServer { _ in .json(200, fixture) }
        let feed = await PublicEventsFeedClient(session: server.session, now: { CatalogSample.fixtureNow }).fetch()
        #expect(feed.origin == .live(fetchedAt: CatalogSample.fixtureNow))
        #expect(feed.content == (try snapshot()))
        #expect(server.requests.map(\.url) == [PublicEventsFeedClient.defaultOTAURL])
    }

    @Test func otaFailureFallsBackToDirectUpstreamDiskCacheAndBundled() async throws {
        let fixture = try Fixture.data("Catalog/events-zzz-en-US-2026-12-04.json")
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appending(path: "events.json")

        // 1. OTA 500 -> direct upstream 200 (with ETag)
        let fallbackServer = StubServer { request in
            if request.url == PublicEventsFeedClient.defaultOTAURL {
                return .json("Internal Server Error", status: 500)
            }
            return .json(200, fixture, headers: ["ETag": #"W/"events-upstream-1""#])
        }
        let live = await PublicEventsFeedClient(session: fallbackServer.session, now: { CatalogSample.fixtureNow })
            .fetch(caching: cache)
        #expect(live.origin == .live(fetchedAt: CatalogSample.fixtureNow))
        #expect(live.content == (try snapshot()))
        #expect(fallbackServer.requests.map(\.url) == [
            PublicEventsFeedClient.defaultOTAURL, PublicEventsFeedClient.feedURL,
        ])
        #expect(try cache.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(try CatalogCache.metadataURL(for: cache).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

        // 2. Both OTA and direct upstream down -> last-known-good disk cache
        let later = CatalogSample.fixtureNow.addingTimeInterval(300)
        let outageServer = StubServer { _ in .json("Service Unavailable", status: 503) }
        let fromDisk = await PublicEventsFeedClient(session: outageServer.session, now: { later })
            .fetch(caching: cache)
        #expect(fromDisk.origin == .live(fetchedAt: CatalogSample.fixtureNow))
        #expect(fromDisk.content == (try snapshot()))

        // 3. Corrupt disk cache + outage -> bundled fallback without sending If-None-Match
        try Data("not valid json".utf8).write(to: cache)
        let offlineServer = StubServer { _ in .failure(.notConnectedToInternet) }
        let fromBundle = await PublicEventsFeedClient(session: offlineServer.session, now: { later })
            .fetch(caching: cache)
        #expect(fromBundle.origin == .bundled(fallbackFrom: .offline))
        #expect(fromBundle.content == PublicEventsFeedClient.bundled)
        #expect(offlineServer.requests.allSatisfy { $0.header("If-None-Match") == nil })
    }

    @Test func reusesCachedEventsOn304NotModifiedAndGuardsStaleRollback() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appending(path: "events.json")
        let otaEnvelope = Data("""
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-10T00:00:00Z",
          "version": "3.5",
          "versionName": "Future Signal",
          "startTime": "2026-12-02T06:00:00",
          "endTime": "2027-01-13T06:00:00",
          "futureMetadata": {"rollout": 100},
          "activities": [
            {
              "name": "Future Raid",
              "description": "Challenge the new raid to obtain Polychrome ×300.",
              "startTime": "2026-12-02T11:00:00",
              "endTime": "2027-01-12T03:59:59",
              "kind": "futureRaidCategory",
              "extraField": true
            },
            {
              "brokenEntry": 123
            }
          ]
        }
        """.utf8)

        let tag = #"W/"events-ota-1""#
        let initialServer = StubServer { _ in .json(200, otaEnvelope, headers: ["ETag": tag]) }
        let first = await PublicEventsFeedClient(session: initialServer.session, now: { CatalogSample.fixtureNow })
            .fetch(caching: cache)
        #expect(first.origin == .live(fetchedAt: CatalogSample.fixtureNow))
        #expect(first.content.version == "3.5")
        #expect(first.content.events.count == 1)
        #expect(first.content.events.first?.kind == .combat)

        // 304 Not Modified reuses cached payload and refreshes timestamp
        let later = CatalogSample.fixtureNow.addingTimeInterval(120)
        let unchangedServer = StubServer { _ in .json("", status: 304) }
        let revalidated = await PublicEventsFeedClient(session: unchangedServer.session, now: { later })
            .fetch(caching: cache)
        #expect(unchangedServer.requests.first?.header("If-None-Match") == tag)
        #expect(revalidated.origin == .live(fetchedAt: later))
        #expect(revalidated.content.version == "3.5")
        #expect(PublicEventsFeedClient.cached(at: cache)?.origin == .live(fetchedAt: later))

        // Stale rollback on OTA is refused and falls back to cached v3.5 snapshot when upstream is also down
        let staleOTA = Data("""
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-01T00:00:00Z",
          "version": "3.0",
          "versionName": "Old Patch",
          "startTime": "2026-12-02T06:00:00",
          "endTime": "2027-01-13T06:00:00",
          "activities": [
            {
              "name": "Stale Event",
              "description": "Log in for rewards.",
              "startTime": "2026-12-02T11:00:00",
              "endTime": "2027-01-12T03:59:59"
            }
          ]
        }
        """.utf8)
        let rollbackServer = StubServer { request in
            if request.url == PublicEventsFeedClient.defaultOTAURL {
                return .json(200, staleOTA)
            }
            return .failure(.notConnectedToInternet)
        }
        let defended = await PublicEventsFeedClient(session: rollbackServer.session, now: { later })
            .fetch(caching: cache)
        #expect(defended.content.version == "3.5")

        // The body still dates the feed if a write was interrupted before the sidecar landed.
        try Data("broken".utf8).write(to: CatalogCache.metadataURL(for: cache))
        let recovered = await PublicEventsFeedClient(session: rollbackServer.session, now: { later })
            .fetch(caching: cache)
        #expect(recovered.content.version == "3.5")
        #expect(PublicEventsFeedClient.cached(at: cache)?.content.version == "3.5")
    }

    @Test(arguments: [
        (StubReply.failure(.notConnectedToInternet), CatalogError.offline),
        (.failure(.timedOut), .offline),
        (.json("Not Found", status: 404), .httpStatus(404)),
        (.json(#"{"activities": "nope"}"#), .malformed),
        (.json("<!DOCTYPE html><html></html>"), .malformed),
        (.json(#"{"version":"3.4","versionName":"x","startTime":"9999999999999999-12-02T06:00:00","endTime":"2027-01-13T06:00:00","activities":[]}"#), .malformed),
        (.json(#"{"version": "3.4", "versionName": "x", "startTime": "2026-12-02T06:00:00", "endTime": "2027-01-13T06:00:00", "activities": []}"#),
         .malformed),
    ])
    func fallsBackToTheBundledSnapshot(reply: StubReply, reason: CatalogError) async {
        let server = StubServer { _ in reply }
        let feed = await PublicEventsFeedClient(session: server.session, now: { CatalogSample.fixtureNow }).fetch()
        #expect(feed.origin == .bundled(fallbackFrom: reason))
        #expect(feed.content == PublicEventsFeedClient.bundled)
        #expect(!feed.content.events.isEmpty)
    }

    @Test func throwsUnsupportedSchemaBeforeDecodingV1PayloadFields() async throws {
        let v2ChangedShape = Data(#"{"schemaVersion": 2, "generatedAt": 1765324800, "items": [{"title": "v2"}]}"#.utf8)
        let v2NestedPayload = Data(#"{"schemaVersion": 2, "payload": {"wrong": true}}"#.utf8)
        let v0MissingFields = Data(#"{"schemaVersion": 0}"#.utf8)

        #expect(throws: CatalogError.unsupportedSchema(2)) {
            try PublicEventsFeedClient.parse(v2ChangedShape)
        }
        #expect(throws: CatalogError.unsupportedSchema(2)) {
            try PublicEventsFeedClient.parseWithMetadata(v2NestedPayload)
        }
        #expect(throws: CatalogError.unsupportedSchema(0)) {
            try PublicEventsFeedClient.parse(v0MissingFields)
        }

        let server = StubServer { _ in .json(200, v2ChangedShape) }
        let feed = await PublicEventsFeedClient(session: server.session, now: { CatalogSample.fixtureNow }).fetch()
        #expect(feed.origin == .bundled(fallbackFrom: .unsupportedSchema(2)))
        #expect(feed.content == PublicEventsFeedClient.bundled)
    }

    @Test func validatesActivityCoverWithCompanionHTTPSRules() throws {
        let json = Data("""
        {
          "version": "3.5",
          "versionName": "Cover Validation",
          "startTime": "2026-12-02T06:00:00",
          "endTime": "2027-01-13T06:00:00",
          "cover": "HTTPS://fastcdn.hoyoverse.com/version-cover.jpg",
          "activities": [
            {
              "name": "Uppercase HTTPS",
              "startTime": "2026-12-02T11:00:00",
              "endTime": "2027-01-12T03:59:59",
              "cover": "HTTPS://fastcdn.hoyoverse.com/upper.jpg"
            },
            {
              "name": "Standard HTTPS",
              "startTime": "2026-12-02T11:00:00",
              "endTime": "2027-01-12T03:59:59",
              "cover": "https://fastcdn.hoyoverse.com/lower.jpg"
            },
            {
              "name": "Hostless Scheme",
              "startTime": "2026-12-02T11:00:00",
              "endTime": "2027-01-12T03:59:59",
              "cover": "https:"
            },
            {
              "name": "Hostless Path",
              "startTime": "2026-12-02T11:00:00",
              "endTime": "2027-01-12T03:59:59",
              "cover": "https:/no-host.jpg"
            },
            {
              "name": "Insecure HTTP",
              "startTime": "2026-12-02T11:00:00",
              "endTime": "2027-01-12T03:59:59",
              "cover": "http://fastcdn.hoyoverse.com/plain.jpg"
            },
            {
              "name": "Embedded Credentials",
              "startTime": "2026-12-02T11:00:00",
              "endTime": "2027-01-12T03:59:59",
              "cover": "https://user:pass@fastcdn.hoyoverse.com/secret.jpg"
            }
          ]
        }
        """.utf8)

        let parsed = try PublicEventsFeedClient.parse(json)
        let eventsByName = Dictionary(uniqueKeysWithValues: parsed.events.map { ($0.name, $0) })
        #expect(parsed.versionCover?.absoluteString == "HTTPS://fastcdn.hoyoverse.com/version-cover.jpg")
        #expect(try #require(eventsByName["Uppercase HTTPS"]).cover?.absoluteString
            == "HTTPS://fastcdn.hoyoverse.com/upper.jpg")
        #expect(try #require(eventsByName["Standard HTTPS"]).cover?.absoluteString
            == "https://fastcdn.hoyoverse.com/lower.jpg")
        #expect(try #require(eventsByName["Hostless Scheme"]).cover == nil)
        #expect(try #require(eventsByName["Hostless Path"]).cover == nil)
        #expect(try #require(eventsByName["Insecure HTTP"]).cover == nil)
        #expect(try #require(eventsByName["Embedded Credentials"]).cover == nil)
    }

    @Test func wrapsMidnightVersionStartToUTCPlus8EndTime() throws {
        let json = Data("""
        {
          "version": "3.6",
          "versionName": "Midnight Update",
          "startTime": "2026-12-02T00:00:00",
          "endTime": "2027-01-13T00:00:00",
          "activities": [
            {
              "name": "Before Midnight Update",
              "startTime": "2026-12-02T00:00:00",
              "endTime": "2027-01-12T23:59:59"
            },
            {
              "name": "Server Reset End",
              "startTime": "2026-12-05T10:00:00",
              "endTime": "2027-01-12T03:59:59"
            }
          ]
        }
        """.utf8)

        let parsed = try PublicEventsFeedClient.parse(json)
        let tiedToUpdate = try #require(parsed.events.first { $0.name == "Before Midnight Update" })
        #expect(tiedToUpdate.start == .instant(iso.date(from: "2026-12-01T16:00:00Z")!))
        #expect(tiedToUpdate.end == .instant(iso.date(from: "2027-01-12T15:59:59Z")!))
        #expect(tiedToUpdate.window.interval(on: .america).end == iso.date(from: "2027-01-12T15:59:59Z"))
        #expect(tiedToUpdate.window.interval(on: .asia).end == iso.date(from: "2027-01-12T15:59:59Z"))

        let serverReset = try #require(parsed.events.first { $0.name == "Server Reset End" })
        #expect(serverReset.start == .serverLocal(EventTime.WallClock("2026-12-05T10:00:00")!))
        #expect(serverReset.end == .serverLocal(EventTime.WallClock("2027-01-12T03:59:59")!))
        #expect(serverReset.window.interval(on: .america).end == iso.date(from: "2027-01-12T08:59:59Z"))
        #expect(serverReset.window.interval(on: .asia).end == iso.date(from: "2027-01-11T19:59:59Z"))
    }

    @Test func rejectsFutureSkewedCachedEventsSnapshotAndMetadata() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appending(path: "events.json")
        let poisonedDate = try #require(iso.date(from: "2099-01-01T00:00:00Z"))
        let validDate = try #require(iso.date(from: "2026-12-10T00:00:00Z"))

        let poisonedBody = Data("""
        {
          "schemaVersion": 1,
          "generatedAt": "2099-01-01T00:00:00Z",
          "version": "9.9",
          "versionName": "Poisoned",
          "startTime": "2026-12-02T06:00:00",
          "endTime": "2027-01-13T06:00:00",
          "activities": [
            {
              "name": "Poisoned Event",
              "startTime": "2026-12-02T11:00:00",
              "endTime": "2027-01-12T03:59:59"
            }
          ]
        }
        """.utf8)
        let validBody = Data("""
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-10T00:00:00Z",
          "version": "3.5",
          "versionName": "Valid Signal",
          "startTime": "2026-12-02T06:00:00",
          "endTime": "2027-01-13T06:00:00",
          "activities": [
            {
              "name": "Valid Event",
              "startTime": "2026-12-02T11:00:00",
              "endTime": "2027-01-12T03:59:59"
            }
          ]
        }
        """.utf8)

        CatalogCache.keep(poisonedBody, at: cache, source: PublicEventsFeedClient.defaultOTAURL,
                          etag: #"W/"poison""#, fetchedAt: CatalogSample.fixtureNow, generatedAt: poisonedDate)
        #expect(PublicEventsFeedClient.cached(at: cache, now: CatalogSample.fixtureNow) == nil)

        let offlineServer = StubServer { _ in .failure(.notConnectedToInternet) }
        let fallback = await PublicEventsFeedClient(session: offlineServer.session, now: { CatalogSample.fixtureNow })
            .fetch(caching: cache)
        #expect(fallback.origin == .bundled(fallbackFrom: .offline))
        #expect(fallback.content == PublicEventsFeedClient.bundled)
        #expect(offlineServer.requests.allSatisfy { $0.header("If-None-Match") == nil })

        let recoveryServer = StubServer { _ in .json(200, validBody) }
        let recovered = await PublicEventsFeedClient(session: recoveryServer.session, now: { CatalogSample.fixtureNow })
            .fetch(caching: cache)
        #expect(recovered.origin == .live(fetchedAt: CatalogSample.fixtureNow))
        #expect(recovered.content.version == "3.5")

        // Poisoned sidecar metadata timestamp with a valid body is also rejected
        CatalogCache.keep(validBody, at: cache, source: PublicEventsFeedClient.defaultOTAURL,
                          etag: #"W/"bad-meta""#, fetchedAt: CatalogSample.fixtureNow, generatedAt: poisonedDate)
        #expect(PublicEventsFeedClient.cached(at: cache, now: CatalogSample.fixtureNow) == nil)

        // Valid timestamp passes default skew and fails when exceeding a tighter configured skew
        CatalogCache.keep(validBody, at: cache, source: PublicEventsFeedClient.defaultOTAURL,
                          etag: #"W/"good""#, fetchedAt: CatalogSample.fixtureNow, generatedAt: validDate)
        #expect(PublicEventsFeedClient.cached(at: cache, now: CatalogSample.fixtureNow)?.content.version == "3.5")
        #expect(PublicEventsFeedClient.cached(at: cache, now: CatalogSample.fixtureNow, maxFutureSkew: 60) == nil)
    }
}
