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
        #expect(server.requests.map(\.url) == [PublicEventsFeedClient.feedURL])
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
}
