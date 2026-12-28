import Foundation
import Testing
@testable import StationCore

struct WidgetSnapshotTests {
    let now = StoreFixtures.now
    let role = HoYoLABFixtures.america

    static let patrol = StoreFixtures.event("Area Patrol x2", kind: .doubleDrop(.areaPatrol),
                                            start: "2026-12-01T04:00:00-05:00", end: "2026-12-07T04:00:00-05:00")
    static let simulation = StoreFixtures.event("Combat Simulation x2", kind: .doubleDrop(.combatSimulation),
                                                start: "2026-12-14T04:00:00-05:00", end: "2026-12-21T04:00:00-05:00")
    static let visitor = StoreFixtures.event("Special Visitor", kind: .login, start: "2026-12-02T11:00:00-05:00",
                                             end: "2027-02-24T05:59:59-05:00")
    static let dream = StoreFixtures.event("Lost in a Theatrical Dream", kind: .combat,
                                           start: "2026-12-02T15:00:00-05:00", end: "2026-12-09T03:59:59-05:00")
    static let auction = StoreFixtures.event("Labyrinth: Auction Tycoon", kind: .minigame,
                                             start: "2026-11-25T04:00:00-05:00", end: "2026-12-16T03:59:59-05:00")
    static let teaParty = StoreFixtures.event("Tea Party!", kind: .minigame, start: "2026-12-09T04:00:00-05:00",
                                              end: "2026-12-22T03:59:59-05:00")

    @Test func thePaperFixtureMorningWritesTheGoldenWidgetSnapshot() async throws {
        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case "note": HoYoLABFixtures.json("note")
            case "hadal_info_v2": HoYoLABFixtures.json("hadal-info-v2")
            case "hadal_mem_detail_v2": HoYoLABFixtures.json("hadal-mem-detail-v2")
            default: .failure(.badURL)
            }
        }
        let client = HoYoLABFixtures.client(server)
        let today = try await client.today(for: role)
        let shiyu = try #require(try await client.shiyuCycle(for: role))
        let assault = try #require(try await client.assaultCycle(for: role))
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: { StoreFixtures.now })
        let (role, now) = (role, now)
        try await store.update { archive throws(PublicArchiveError) in
            archive.profiles.upsert(role, linkedAccount: StoreFixtures.account)
            try archive.recordToday(StoreFixtures.today(engagement: 260, at: StoreFixtures.time("2026-12-02T20:00:00-05:00")))
            try archive.recordToday(today)
            archive.endgame.recordShiyuRead([shiyu], for: role.uid, readAt: now)
            archive.endgame.recordAssaultRead([assault], for: role.uid, readAt: now)
            try archive.setNotoriousHuntClears(3, for: role.uid, at: now)
            archive.claims.setClaimed(true, eventID: Self.visitor.id, for: role.uid)
        }
        try await store.setWidgetFacts(PublicWidgetFacts(
            feed: [Self.patrol, Self.simulation, Self.visitor, Self.dream],
            checkIn: .init(uid: role.uid, gameDay: StoreFixtures.day("2026-12-04"), signed: true), gate: .open))

        let written = try #require(folder.bytes(PublicWidgetSnapshot.fileName))
        #expect(String(decoding: written, as: UTF8.self) == (try Fixture.text("Store/widget-snapshot-paper.json")))

        let widget = try #require(PublicWidgetSnapshot.read(from: folder.url))
        let proxy = try #require(widget.selected)
        #expect(widget.schemaVersion == 2)
        #expect(proxy.account == .init(uid: role.uid, nickname: "Proxy", region: .america))
        #expect(proxy.battery == BatteryReading(current: 182, max: 240, fullAt: StoreFixtures.time("2026-12-04T15:29:00-05:00"),
                                                provenance: .live(readAt: now)))
        #expect(proxy.dailies?.engagement == .init(current: 400, max: 400))
        #expect(proxy.dailies?.resetsAt == StoreFixtures.time("2026-12-05T04:00:00-05:00"))
        #expect(proxy.weekly?.notoriousHunt?.clears == 3)
        #expect(proxy.weekly?.ridu?.meter == .init(current: 700, max: 1300))
        #expect(proxy.weekly?.lostVoidBounty?.meter == .init(current: 2, max: 4))
        #expect(proxy.endgame?.shiyu?.outcome == .cleared(rating: .s, frontier: 7, score: 21_300))
        #expect(proxy.endgame?.assault == .init(cycleID: 1023, closes: StoreFixtures.time("2026-12-05T04:00:00-05:00"),
                                                stars: 6, maxStars: 9, score: 14_920, percent: 24.1,
                                                runs: assault.runs.map(PublicWidgetSnapshot.Trial.init)))
        #expect(widget.doubleDrops?.map(\.kind) == [.areaPatrol, .combatSimulation])
        #expect(widget.readStatus(of: proxy) == .live(readAt: now))
        #expect(widget.checkedIn(proxy, at: now) == true)
    }

    @Test func everyProfileIsInTheSnapshotAndAWidgetPicksOneByUID() throws {
        var archive = try StoreFixtures.fullArchive()
        try archive.recordToday(StoreFixtures.today(StoreFixtures.otherUID, engagement: 0, battery: 12))
        let snapshot = PublicWidgetSnapshot(archive: archive, facts: .none)

        #expect(snapshot.profiles.map(\.id) == [StoreFixtures.uid, StoreFixtures.otherUID])
        #expect(snapshot.selected?.battery?.current == 182)
        let other = try #require(snapshot.profile(StoreFixtures.otherUID))
        #expect(other.account.region == .europe)
        #expect(other.battery?.current == 12)
        #expect(other.endgame == nil)
        #expect(other.weekly?.notoriousHunt == nil)
        #expect(snapshot.profile(nil)?.id == StoreFixtures.uid)
        #expect(snapshot.profile(GameUID(rawValue: "1999999999")!)?.id == StoreFixtures.uid)

        try archive.profiles.select(StoreFixtures.otherUID)
        #expect(PublicWidgetSnapshot(archive: archive, facts: .none).selected?.battery?.current == 12)
    }

    @Test(arguments: [#"{"schemaVersion":2}"#, #"{"schemaVersion":99,"profiles":[]}"#])
    func incompatibleOrIncompleteWidgetsAreSetAsideAndRebuilt(json: String) throws {
        let folder = TemporaryFolder()
        try StoreFiles.createFolder(folder.url)
        try Data(json.utf8).write(to: folder.file(PublicWidgetSnapshot.fileName))
        #expect(PublicWidgetSnapshot.read(from: folder.url) == nil)
        _ = try StationPublicStore(folder: folder.url)
        #expect(folder.names().contains { $0.hasPrefix("widget-snapshot.corrupt-") })
        #expect(PublicWidgetSnapshot.read(from: folder.url)?.schemaVersion == PublicWidgetSnapshot.schemaVersion)
    }

    @Test func invalidProfileIdentitiesCannotRedirectAWidget() throws {
        let widget = PublicWidgetSnapshot(archive: try StoreFixtures.fullArchive(), facts: .none)
        let encoded = try widget.encoded()
        let text = String(decoding: encoded, as: UTF8.self)
        let duplicate = text.replacingOccurrences(of: StoreFixtures.otherUID.rawValue, with: StoreFixtures.uid.rawValue)
        #expect(throws: DecodingError.self) { try PublicWidgetSnapshot.decode(Data(duplicate.utf8)) }

        var json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        json["selectedUID"] = "1999999999"
        let missing = try JSONSerialization.data(withJSONObject: json)
        #expect(throws: DecodingError.self) { try PublicWidgetSnapshot.decode(missing) }
    }

    @Test func aVersionOneFileStillDecodesAsTheSelectedProfile() throws {
        let snapshot = try PublicWidgetSnapshot.decode(try Fixture.data("Store/widget-snapshot-v1.json"))

        #expect(snapshot.schemaVersion == 1)
        #expect(snapshot.selectedUID == StoreFixtures.uid)
        let proxy = try #require(snapshot.selected)
        #expect(snapshot.profiles.count == 1)
        #expect(proxy.account.nickname == "Proxy")
        #expect(proxy.linked)
        #expect(proxy.battery?.current == 182)
        #expect(proxy.endgame?.assault?.stars == 6)
        #expect(proxy.pass == nil)
        #expect(snapshot.doubleDrops?.map(\.kind) == [.areaPatrol, .combatSimulation])
        #expect(snapshot.readStatus(of: proxy) == .live(readAt: now))

        let empty = try PublicWidgetSnapshot.decode(Data(#"{"schemaVersion": 1}"#.utf8))
        #expect(empty.profiles.isEmpty)
        #expect(empty.selected == nil)
    }

    @Test func pausedReadsAndUnlinkedProfilesShowAnEstimateFromTheLastRead() throws {
        var archive = try StoreFixtures.fullArchive()
        let pausedAt = StoreFixtures.time("2026-12-04T10:02:00-05:00")
        let live = PublicWidgetSnapshot(archive: archive, facts: PublicWidgetFacts(feed: nil, checkIn: nil, gate: .open))
        let paused = PublicWidgetSnapshot(archive: archive, facts: PublicWidgetFacts(
            feed: nil, checkIn: nil, gate: .paused(.sessionExpired(retcode: -100), since: pausedAt)))
        let retrying = PublicWidgetSnapshot(archive: archive, facts: PublicWidgetFacts(
            feed: nil, checkIn: nil, gate: .retryLater(.offline, at: pausedAt)))

        #expect(live.readStatus(of: try #require(live.selected)) == .live(readAt: now))
        #expect(paused.readsPausedSince == pausedAt)
        #expect(paused.readStatus(of: try #require(paused.selected)) == .estimate(lastRead: now))
        #expect(retrying.readStatus(of: try #require(retrying.selected)) == .live(readAt: now))
        #expect(live.readStatus(of: try #require(live.profile(StoreFixtures.otherUID))) == .unread)

        try archive.recordToday(StoreFixtures.today(StoreFixtures.otherUID, engagement: 0, battery: 12))
        let unlinked = PublicWidgetSnapshot(archive: archive, facts: .none)
        #expect(unlinked.readStatus(of: try #require(unlinked.profile(StoreFixtures.otherUID)))
            == .estimate(lastRead: now))
    }

    @Test func theCheckInLampBelongsToOneProfileAndOneGameDay() throws {
        let archive = try StoreFixtures.fullArchive()
        let snapshot = PublicWidgetSnapshot(archive: archive, facts: PublicWidgetFacts(
            feed: nil, checkIn: .init(uid: StoreFixtures.uid, gameDay: StoreFixtures.day("2026-12-04"), signed: true),
            gate: .open))
        let proxy = try #require(snapshot.selected)

        #expect(snapshot.checkedIn(proxy, at: StoreFixtures.time("2026-12-05T03:59:00-05:00")) == true)
        #expect(snapshot.checkedIn(proxy, at: StoreFixtures.time("2026-12-05T04:00:00-05:00")) == nil)
        #expect(snapshot.checkedIn(try #require(snapshot.profile(StoreFixtures.otherUID)), at: now) == nil)
    }

    @Test func onlyBonusWindowsCrossTheWidgetBoundary() throws {
        let archive = try StoreFixtures.fullArchive()
        let claimedVisitor = StoreFixtures.event("Special Visitor@2026-12-02T11:00:00", kind: .login,
                                                 start: "2026-12-02T11:00:00-05:00", end: "2027-02-24T05:59:59-05:00")
        let snapshot = PublicWidgetSnapshot(archive: archive, facts: PublicWidgetFacts(
            feed: [Self.patrol, claimedVisitor, Self.auction, Self.dream, Self.teaParty], checkIn: nil, gate: .open))
        let json = String(decoding: try snapshot.encoded(), as: UTF8.self)
        #expect(!json.contains("claimedEventIDs"))
        #expect(!json.contains("Special Visitor"))
        #expect(!json.contains("Tea Party"))
        #expect(snapshot.activeDoubleDrop(at: now, on: .america)?.kind == .areaPatrol)
        #expect(snapshot.activeDoubleDrop(at: StoreFixtures.time("2026-12-07T04:00:00-05:00"), on: .america) == nil)
    }
}
