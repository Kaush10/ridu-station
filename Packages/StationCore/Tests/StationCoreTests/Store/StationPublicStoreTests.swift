import Foundation
import Testing
@testable import StationCore

struct StationPublicStoreTests {
    let uid = StoreFixtures.uid
    let now: @Sendable () -> Date = { StoreFixtures.now }

    @Test func aFreshFolderOpensEmptyAndWritesNoArchiveUntilSomethingChanges() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: now)

        #expect(store.opening == .fresh)
        #expect(await store.archive == PublicArchive())
        #expect(folder.names() == ["widget-snapshot.json"])
        let widget = try #require(PublicWidgetSnapshot.read(from: folder.url))
        #expect(widget.profiles.isEmpty)
        #expect(widget.selected == nil)
    }

    @Test func updatesLandOnDiskAndAReopenedStoreReadsThemBack() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: now)
        let archive = try StoreFixtures.fullArchive()
        try await store.update { $0 = archive }

        let reopened = try StationPublicStore(folder: folder.url, now: now)
        #expect(reopened.opening == .loaded)
        #expect(await reopened.archive == archive)
        #expect(folder.names() == ["archive.json", "widget-snapshot.json"])
    }

    @Test func aRejectedChangeLeavesMemoryAndDiskAsTheyWere() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: now)
        try await store.update { $0.profiles.upsert(StoreFixtures.role, linkedAccount: nil) }
        let before = folder.bytes("archive.json")
        let today = StoreFixtures.today(StoreFixtures.otherUID, engagement: 400)

        await #expect(throws: StationPublicStoreError.rejected(.unknownProfile(StoreFixtures.otherUID))) {
            try await store.update { archive throws(PublicArchiveError) in
                archive.pulls.merge([StoreFixtures.pull(1_700_000_001)], for: StoreFixtures.otherUID)
                try archive.recordToday(today)
            }
        }
        #expect(await store.archive.pulls.history(of: StoreFixtures.otherUID).isEmpty)
        #expect(folder.bytes("archive.json") == before)
    }

    @Test func aNewerSchemaIsRefusedAndTheFileIsNeverTouched() throws {
        let folder = TemporaryFolder()
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        let future = Data(#"{"schemaVersion": 2, "profiles": {"byUID": {}}, "somethingNew": true}"#.utf8)
        try future.write(to: folder.file("archive.json"))

        #expect(throws: StationPublicStoreError.newerSchema(found: 2, supported: 1)) {
            try StationPublicStore(folder: folder.url, now: now)
        }
        #expect(folder.bytes("archive.json") == future)
        #expect(folder.names() == ["archive.json"])
    }

    @Test func anOutOfRangePlannerHorizonQuarantinesTheArchive() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: now)
        try await store.update { archive in
            archive.plans.update(for: nil) {
                $0.createPlan(name: "Trip", horizonOverride: GameDay("2026-12-31"), at: StoreFixtures.now)
            }
        }
        let original = String(decoding: try #require(folder.bytes("archive.json")), as: UTF8.self)
        let damaged = Data(original.replacingOccurrences(of: "2026-12-31", with: "99999999999999999-01-01").utf8)
        try damaged.write(to: folder.file("archive.json"))

        let recovered = try StationPublicStore(folder: folder.url, now: now)
        let quarantined = folder.file("archive.corrupt-1796395260.json")
        #expect(recovered.opening == .setAsideCorruptFile(quarantined))
        #expect(try Data(contentsOf: quarantined) == damaged)
        #expect(await recovered.archive == PublicArchive())
    }

    @Test func aCorruptFileIsSetAsideNotDeleted() throws {
        let folder = TemporaryFolder()
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        let garbage = Data("{\"schemaVersion\": 1, \"profiles\": [tru".utf8)
        try garbage.write(to: folder.file("archive.json"))

        let store = try StationPublicStore(folder: folder.url, now: now)
        #expect(store.opening == .setAsideCorruptFile(folder.file("archive.corrupt-1796395260.json")))
        #expect(folder.bytes("archive.corrupt-1796395260.json") == garbage)
        #expect(folder.bytes("archive.json") == nil)

        try garbage.write(to: folder.file("archive.json"))
        let again = try StationPublicStore(folder: folder.url, now: now)
        #expect(again.opening == .setAsideCorruptFile(folder.file("archive.corrupt-1796395260-1.json")))
        #expect(folder.names() == ["archive.corrupt-1796395260-1.json", "archive.corrupt-1796395260.json",
                                   "widget-snapshot.json"])
    }

    @Test func aSameSizeRestoreWithPreservedModificationTimeSurvivesTheNextEdit() async throws {
        let folder = TemporaryFolder()
        try StoreFiles.createFolder(folder.url)
        let file = folder.file(StationPublicStore.archiveFileName)
        let attributes: [FileAttributeKey: Any] = [.modificationDate: StoreFixtures.now]
        var archive = StoreFixtures.archiveWithProfile()
        archive.roster.setStarred(true, agent: AgentID(1091), for: uid)
        try StoreFiles.encodeArchive(archive).write(to: file)
        try FileManager.default.setAttributes(attributes, ofItemAtPath: file.path)
        let store = try StationPublicStore(folder: folder.url, now: now)

        archive.roster.setStarred(false, agent: AgentID(1091), for: uid)
        archive.roster.setStarred(true, agent: AgentID(1371), for: uid)
        try StoreFiles.encodeArchive(archive).write(to: file)
        try FileManager.default.setAttributes(attributes, ofItemAtPath: file.path)
        try await store.update { $0.roster.setStarred(true, agent: AgentID(1011), for: StoreFixtures.uid) }
        #expect(await store.archive.roster[uid].starred == [AgentID(1371), AgentID(1011)])
    }

    @Test func failedWidgetRefreshKeepsTheFeedReadFromAnotherHandle() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: now)
        let other = try StationPublicStore(folder: folder.url, now: now)
        let patrol = StoreFixtures.event("Area Patrol", kind: .doubleDrop(.areaPatrol), start: "2026-12-02T11:00:00-05:00",
                                        end: "2027-02-24T05:59:59-05:00")
        try await other.setWidgetFacts(.init(feed: [patrol], checkIn: nil, gate: .open))
        do {
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.url.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.url.path) }
            await #expect(throws: StationPublicStoreError.self) {
                try await store.setWidgetFacts(.init(feed: [], checkIn: nil, gate: .open))
            }
        }
        try await store.setWidgetFacts(.init(feed: nil, checkIn: nil, gate: .open))
        #expect(await store.widget?.doubleDrops?.map(\.kind) == [.areaPatrol])
    }

    @Test func aWidgetWriteFailureDoesNotRejectACommittedArchive() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: now)
        let widgetFile = folder.file("widget-snapshot.json")
        try FileManager.default.removeItem(at: widgetFile)
        try FileManager.default.createDirectory(at: widgetFile, withIntermediateDirectories: false)

        let role = GameRole(uid: GameUID(rawValue: "1000000042")!, region: .america, nickname: "Proxy", level: 40)
        try await store.update { (archive: inout PublicArchive) throws(PublicArchiveError) in
            archive.profiles.upsert(role, linkedAccount: nil)
            try archive.profiles.select(role.uid)
        }

        let reopened = try StationPublicStore(folder: folder.url, now: now)
        #expect(await reopened.archive.profiles.selected?.role == role)
        #expect(PublicWidgetSnapshot.read(from: folder.url) == nil)
    }

    @Test func theWidgetFileFollowsTodayActivityAndEndgameButNotPulls() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: now)
        try await store.update { $0.profiles.upsert(StoreFixtures.role, linkedAccount: nil) }
        let sentinel = Data("untouched".utf8)
        try sentinel.write(to: folder.file("widget-snapshot.json"))

        try await store.update { $0.pulls.merge([StoreFixtures.pull(1_700_000_001)], for: StoreFixtures.uid) }
        try await store.update { $0.plans.update(for: StoreFixtures.uid) { $0.income = .interKnotPass } }
        #expect(folder.bytes("widget-snapshot.json") == sentinel)

        let today = StoreFixtures.today(engagement: 400)
        try await store.update { archive throws(PublicArchiveError) in try archive.recordToday(today) }
        #expect(PublicWidgetSnapshot.read(from: folder.url)?.selected?.battery?.current == 182)

        try sentinel.write(to: folder.file("widget-snapshot.json"))
        try await store.update { $0.endgame.recordAssaultRead([StoreFixtures.currentAssault], for: StoreFixtures.uid,
                                                               readAt: StoreFixtures.now) }
        #expect(PublicWidgetSnapshot.read(from: folder.url)?.selected?.endgame?.assault?.score == 14_920)
    }

    @Test func applyingTheSameReadTwiceRewritesNothing() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: now)
        let today = StoreFixtures.today(engagement: 400)
        try await store.update { $0.profiles.upsert(StoreFixtures.role, linkedAccount: nil) }
        try await store.update { archive throws(PublicArchiveError) in try archive.recordToday(today) }
        let files = [folder.file("archive.json"), folder.file("widget-snapshot.json")]
        let written = try files.map { try Data(contentsOf: $0) }
        let sentinel = Date(timeIntervalSince1970: 1_700_000_000)
        for file in files {
            try FileManager.default.setAttributes([.modificationDate: sentinel], ofItemAtPath: file.path)
        }

        try await store.update { archive throws(PublicArchiveError) in try archive.recordToday(today) }
        #expect(try files.map { try Data(contentsOf: $0) } == written)
        for file in files {
            #expect(try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == sentinel)
        }
    }

    @Test func unchangedWidgetFactsRepairACorruptSnapshotWithoutLosingTheFeed() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: now)
        let patrol = StoreFixtures.event("Area Patrol", kind: .doubleDrop(.areaPatrol), start: "2026-12-02T11:00:00-05:00",
                                        end: "2027-02-24T05:59:59-05:00")
        try await store.setWidgetFacts(.init(feed: [patrol], checkIn: nil, gate: .open))
        let saved = try #require(PublicWidgetSnapshot.read(from: folder.url))
        try Data("{".utf8).write(to: folder.file(PublicWidgetSnapshot.fileName))
        try await store.setWidgetFacts(.init(feed: nil, checkIn: nil, gate: .open))
        #expect(PublicWidgetSnapshot.read(from: folder.url) == saved)
    }

    @Test func widgetFactsReachTheWidgetAndSurviveAWriteAndAReopen() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: now)
        try await store.update { $0.profiles.upsert(StoreFixtures.role, linkedAccount: StoreFixtures.account) }
        let patrol = StoreFixtures.event("Area Patrol x2", kind: .doubleDrop(.areaPatrol), start: "2026-12-01T04:00:00-05:00",
                                         end: "2026-12-07T04:00:00-05:00")
        let login = StoreFixtures.event("Special Visitor", kind: .login, start: "2026-12-02T11:00:00-05:00",
                                        end: "2027-02-24T05:59:59-05:00")
        let pausedAt = StoreFixtures.time("2026-12-04T10:02:00-05:00")
        let checkIn = PublicWidgetSnapshot.CheckInDay(uid: uid, gameDay: StoreFixtures.day("2026-12-04"), signed: false)
        try await store.setWidgetFacts(PublicWidgetFacts(feed: [patrol, login], checkIn: checkIn,
                                                         gate: .paused(.captchaRequired(retcode: 1034), since: pausedAt)))

        let written = try #require(PublicWidgetSnapshot.read(from: folder.url))
        #expect(written.doubleDrops == [.init(kind: .areaPatrol, window: patrol.window)])
        #expect(written.checkIn == checkIn)
        #expect(written.readsPausedSince == pausedAt)
        let reopened = try StationPublicStore(folder: folder.url, now: now)
        try await reopened.update { $0.profiles.upsert(StoreFixtures.otherRole, linkedAccount: nil) }
        let widget = try #require(PublicWidgetSnapshot.read(from: folder.url))
        #expect(widget.selected?.account.nickname == "Proxy")
        #expect(widget.doubleDrops?.map(\.kind) == [.areaPatrol])
        #expect(widget.checkIn == checkIn)
        #expect(widget.readsPausedSince == pausedAt)
    }

    @Test func reopeningAfterAnInterruptedSwitchUsesTheSelectedProxysWidgetFacts() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: now)
        let otherAccount = try #require(HoYoLABAccountID(rawValue: "200000043"))
        try await store.update { archive throws(PublicArchiveError) in
            archive.profiles.upsert(StoreFixtures.role, linkedAccount: StoreFixtures.account)
            archive.profiles.upsert(StoreFixtures.otherRole, linkedAccount: otherAccount)
            try archive.recordToday(StoreFixtures.today(StoreFixtures.otherUID, engagement: 0, battery: 12))
        }
        let start = StoreFixtures.now
        let window = CatalogEndgame.Window(opens: start, closes: start.addingTimeInterval(3600))
        try await store.setWidgetFacts(.init(feed: [], checkIn: nil,
                                             gate: .paused(.sessionExpired(retcode: -100), since: start),
                                             assaultWindow: window))
        let beforeSwitch = try #require(folder.bytes(PublicWidgetSnapshot.fileName))
        try await store.update { archive throws(PublicArchiveError) in
            try archive.profiles.select(StoreFixtures.otherUID)
        }
        // Reproduce termination after archive.json was replaced but before widget-snapshot.json was replaced.
        try beforeSwitch.write(to: folder.file(PublicWidgetSnapshot.fileName), options: .atomic)
        _ = try StationPublicStore(folder: folder.url, now: now)

        let snapshot = try #require(PublicWidgetSnapshot.read(from: folder.url))
        let selected = try #require(snapshot.selected)
        #expect(selected.id == StoreFixtures.otherUID)
        #expect(selected.battery?.current == 12)
        #expect(snapshot.readStatus(of: selected) == .live(readAt: start))
        #expect(snapshot.assaultWindow == nil)
        #expect(snapshot.doubleDrops == [])
    }

    @Test func factsReadBeforeTheFeedAnswersKeepTheLastFeedAndReplaceTheRest() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: now)
        try await store.update { $0.profiles.upsert(StoreFixtures.role, linkedAccount: StoreFixtures.account) }
        let patrol = StoreFixtures.event("Area Patrol", kind: .doubleDrop(.areaPatrol), start: "2026-12-02T11:00:00-05:00",
                                        end: "2027-02-24T05:59:59-05:00")
        try await store.setWidgetFacts(PublicWidgetFacts(feed: [patrol], checkIn: nil,
                                                         gate: .paused(.sessionExpired(retcode: -100), since: StoreFixtures.now)))
        let checkIn = PublicWidgetSnapshot.CheckInDay(uid: uid, gameDay: StoreFixtures.day("2026-12-04"), signed: true)

        try await store.setWidgetFacts(PublicWidgetFacts(feed: nil, checkIn: checkIn, gate: .open))
        let kept = try #require(PublicWidgetSnapshot.read(from: folder.url))
        #expect(kept.doubleDrops?.map(\.kind) == [.areaPatrol])
        #expect(kept.checkIn == checkIn)
        #expect(kept.readsPausedSince == nil)

        try await store.setWidgetFacts(PublicWidgetFacts(feed: [], checkIn: nil, gate: .open))
        let emptied = try #require(PublicWidgetSnapshot.read(from: folder.url))
        #expect(emptied.doubleDrops == [])
        #expect(emptied.checkIn == nil)
    }

    @Test func theFolderIsTheAppGroupWhenOneExistsAndApplicationSupportUnderFreeProvisioning() {
        let container = URL(filePath: "/private/var/mobile/Containers/Shared/AppGroup/FIXTURE", directoryHint: .isDirectory)
        let shared = StationPublicStore.location(appGroupIdentifier: "group.com.kaush.stationpublic") { identifier in
            identifier == "group.com.kaush.stationpublic" ? container : nil
        }
        #expect(shared == .appGroup(container.appending(path: "StationPublic", directoryHint: .isDirectory)))
        #expect(shared.widgetsCanRead)

        let unsigned = StationPublicStore.location(appGroupIdentifier: "group.com.kaush.stationpublic") { _ in nil }
        #expect(unsigned.folder.lastPathComponent == "StationPublic")
        #expect(unsigned.folder.deletingLastPathComponent() == URL.applicationSupportDirectory)
        #expect(!unsigned.widgetsCanRead)
        #expect(StationPublicStore.location(appGroupIdentifier: nil) { _ in container } == unsigned)
        #expect(StationPublicStore.location(appGroupIdentifier: "") { _ in container } == unsigned)
    }

    @Test func guestScratchpadPersistsAcrossReopenAndHandsOffToFirstProfileWithoutOverwriting() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: now)
        let wallet = try #require(PullWallet(polychromes: 4_800, encryptedMasterTapes: 5))
        let eventID = "Special Visitor@2026-12-02T11:00:00"
        try await store.update { archive in
            archive.plans.update(for: nil) {
                $0.setWallet(wallet, at: StoreFixtures.now)
                $0.income = .interKnotPass
            }
            archive.claims.setClaimed(true, eventID: eventID, for: nil)
        }

        let reopened = try StationPublicStore(folder: folder.url, now: now)
        #expect(await reopened.archive.plans.planner(of: nil).wallet?.limitedPulls == 35)
        #expect(await reopened.archive.claims.claimedEventIDs(of: nil) == [eventID])

        try await reopened.update { archive in
            archive.profiles.upsert(StoreFixtures.role, linkedAccount: nil)
        }
        let handoff = await reopened.archive
        #expect(handoff.plans.planner(of: StoreFixtures.uid).wallet?.limitedPulls == 35)
        #expect(handoff.plans.planner(of: StoreFixtures.uid).income == .interKnotPass)
        #expect(handoff.plans.planner(of: nil) == PullPlanner())
        #expect(handoff.claims.claimedEventIDs(of: StoreFixtures.uid) == [eventID])
        #expect(handoff.claims.claimedEventIDs(of: nil).isEmpty)
    }

    @Test func firstProfileSelectionPersistsBothGuestAndExistingUIDPlans() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: now)
        let guest = try #require(PullTarget(agent: AgentID(1091), copy: .mindscape(0)))
        let saved = try #require(PullTarget(agent: AgentID(1371), copy: .mindscape(0)))
        try await store.update { archive in
            archive.plans.update(for: nil) { $0 = PullPlanner(queue: [guest]) }
            archive.plans.update(for: StoreFixtures.uid) { $0 = PullPlanner(queue: [saved]) }
        }

        try await store.update { $0.profiles.upsert(StoreFixtures.role, linkedAccount: nil) }

        let reopened = try StationPublicStore(folder: folder.url, now: now)
        let archive = await reopened.archive
        let planner = archive.plans.planner(of: StoreFixtures.uid)
        #expect(planner.activePlanID == PullPlanner.defaultPlanID)
        #expect(planner.activePlans.map(\.namedTargets) == [[saved], [guest]])
        #expect(Set(planner.plans.map(\.id)).count == 2)
        #expect(archive.plans.planner(of: nil) == PullPlanner())
    }
}
