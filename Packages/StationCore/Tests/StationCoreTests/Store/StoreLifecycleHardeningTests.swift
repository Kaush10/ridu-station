import Foundation
import Testing
@testable import StationCore
#if canImport(CloudKit)
import CloudKit
#endif

struct StoreLifecycleHardeningTests {
    private let uid = StoreFixtures.uid
    private let now = StoreFixtures.now

    @Test(.timeLimit(.minutes(1)))
    func reloadNotifiesEverySubscriberAndReleaseFinishesEvenAnIdleStream() async throws {
        let folder = TemporaryFolder()
        let writer = try StationPublicStore(folder: folder.url)
        var reader: StationPublicStore? = try StationPublicStore(folder: folder.url)
        var first = try #require(await reader?.changes()).makeAsyncIterator()
        var second = try #require(await reader?.changes()).makeAsyncIterator()

        try await writer.update { $0 = StoreFixtures.archiveWithProfile() }
        try await reader?.update { _ in }
        #expect(await first.next() != nil)
        #expect(await second.next() != nil)
        var idle = try #require(await reader?.changes()).makeAsyncIterator()
        try await reader?.update { _ in }
        reader = nil
        #expect(await first.next() == nil)
        #expect(await second.next() == nil)
        #expect(await idle.next() == nil)
    }

    @Test func contendingHandlesKeepAllEditsToTheSameFolder() async throws {
        let folder = TemporaryFolder()
        let stores = try (0..<8).map { _ in try StationPublicStore(folder: folder.url) }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (index, store) in stores.enumerated() {
                group.addTask {
                    try await store.update {
                        $0.claims.setClaimed(true, eventID: "edit-\(index)", for: StoreFixtures.uid)
                    }
                }
            }
            try await group.waitForAll()
        }
        let archive = try await StationPublicStore(folder: folder.url).archive
        #expect(archive.claims.claimedEventIDs(of: uid).count == stores.count)
    }

    @Test func failedMigrationRenameRemovesOnlyTheStagingFile() throws {
        let folder = TemporaryFolder()
        let target = folder.file("archive.json")
        try StoreFiles.createFolder(target)
        do throws(StoreFileError) {
            try PublicStoreMigration.publish(Data("test".utf8), to: target)
            Issue.record("Renaming a file over a directory should fail")
        } catch {
            #expect(error.path == target.path)
        }
        #expect(folder.names() == ["archive.json"])
    }

    @Test func membershipDropsUnsupportedKeysAndNonfiniteReads() throws {
        let json = """
        {"accounts":{"\(uid)":{"firstReadAt":0,
          "claims":{"0000-01-01":1,"2001-01-01":2},
          "expiryReads":{"10000-01-01":1,"0001-01-01":2,"2001-02-01":3,"9999-12-31":4}
        }}}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let seconds = try decoder.singleValueContainer().decode(Double.self)
            return Date(timeIntervalSinceReferenceDate: seconds == 4 ? .infinity : seconds)
        }
        let history = try decoder.decode(InterKnotMembershipHistory.self, from: Data(json.utf8))
        #expect(history.claim(for: uid, on: StoreFixtures.day("2001-01-01")) == .claimed)
        let renewals = history.renewals(for: uid, clock: GameClock(utcOffsetSeconds: 4 * 3600))
        #expect(renewals.map(\.addedDays) == [31])
        #expect(renewals.first?.lastClaimDay == StoreFixtures.day("2001-01-31"))
        let badFirst = json.replacingOccurrences(of: "\"firstReadAt\":0", with: "\"firstReadAt\":4")
        #expect(throws: DecodingError.self) {
            try decoder.decode(InterKnotMembershipHistory.self, from: Data(badFirst.utf8))
        }
    }

    @Test func decodingRemovesForeignBuildsAndTheirPinsBeforeChoosingABaseline() throws {
        let json = """
        {"tracks":{"\(uid)":{"1371":{"snapshots":[
          {"agentID":1091,"takenAt":0,"contentHash":"foreign"},
          {"agentID":1371,"takenAt":2,"contentHash":"local"},
          {"agentID":1371,"takenAt":1,"contentHash":"local"}
        ],"pin":{"takenAt":0,"contentHash":"foreign"}}}}}
        """
        let history = try JSONDecoder().decode(BuildSnapshotHistory.self, from: Data(json.utf8))
        let agent = AgentID(1371)
        let snapshots = history.snapshots(of: agent, for: uid)
        #expect(snapshots.map(\.agentID) == [agent])
        let first = try #require(snapshots.first)
        #expect(first.takenAt == Date(timeIntervalSinceReferenceDate: 1))
        #expect(history.baseline(of: agent, for: uid) == .oldest(first))
        #expect(BuildSnapshotHistory().merging(history) == history)
    }

    @Test func lateDuplicateBuildsPreservePinsAndRealReversions() throws {
        let build = try GradingFixtures.build(1371)
        let original = StoreFixtures.snapshot(build, at: now)
        let later = StoreFixtures.snapshot(try StoreFixtures.weakerYixuan(), at: now.addingTimeInterval(2))
        let duplicate = StoreFixtures.snapshot(build, at: now.addingTimeInterval(1))
        var history = BuildSnapshotHistory()
        history.record(original, for: uid)
        history.record(later, for: uid)
        let changed = history.record(duplicate, for: uid)
        #expect(!changed)
        var backup = BuildSnapshotHistory()
        backup.record(duplicate, for: uid)
        try backup.pinBaseline(duplicate, for: uid)
        let reverted = StoreFixtures.snapshot(build, at: now.addingTimeInterval(3))
        history.record(reverted, for: uid)
        let merged = history.merging(backup)
        #expect(merged.snapshots(of: build.agentID, for: uid) == [duplicate, later, reverted])
        #expect(merged.baseline(of: build.agentID, for: uid) == .pinned(duplicate))
        #expect(merged.merging(backup) == merged)
    }

    @Test func afterglowSkipsBlankKeysAndKeepsMaskedBossesWithNonnegativeRuns() throws {
        let cycle = AssaultCycle(id: 1, opens: now, closes: now.addingTimeInterval(60), stars: 0, score: 0,
                                 runs: [.init(boss: " _ ", stars: 3, score: 99),
                                        .init(boss: "???", stars: -1, score: -10)])
        var archive = EndgameArchive()
        archive.recordAssaultRead([cycle], for: uid, readAt: now)
        archive.acknowledgeAssaultBeat(boss: "  ", stars: 1, score: 5, isNewBest: true,
                                      deltaScore: 5, cycleID: 1, for: uid)
        archive.acknowledgeAssaultBeat(boss: "Other", stars: -1, score: -2, isNewBest: false, cycleID: 1, for: uid)
        let record = try #require(archive.assaultAfterglow(for: uid, cycleID: 1))
        let zero = EndgameAfterglowRecord.RunBaseline(stars: 0, score: 0)
        #expect(record.baselineRuns == ["???": zero, "other": zero])
        #expect(record.newBestBosses.isEmpty)
        #expect(record.newBestDeltas.isEmpty)
    }

    @Test func partialReadAfterClockSetbackDiscardsFutureAvailabilityOnly() {
        var archive = EndgameArchive()
        archive.recordShiyuRead([StoreFixtures.previousShiyu], for: uid, readAt: now.addingTimeInterval(60))
        archive.recordShiyuRead([StoreFixtures.currentShiyu], for: uid, readAt: now, complete: false, now: now)
        archive.recordShiyuRead([], for: uid, readAt: now, complete: false, now: now)
        #expect(archive.shiyuCycles(of: uid).map(\.availability) == [.onThisPhoneAndHoYoLAB, .onThisPhoneOnly])
    }

    @Test func loadoutComparisonHandlesNonfiniteSubstatsAndReorderedSlots() throws {
        let base = try GradingFixtures.build(1371)
        let disc = try #require(GradingFixtures.disc(.one, main: .flatHP, [(.critRate, .nan, .unknown)]))
        let build = try #require(GradingFixtures.replacing(base, with: [disc]))
        let reversed = try #require(GradingFixtures.replacing(base, with: Array(build.discs.reversed())))
        #expect(build.wears(sameLoadoutAs: build))
        #expect(build.wears(sameLoadoutAs: reversed))
        #expect(!build.wears(sameLoadoutAs: base))
    }

    @Test func mergedStarsKeepFirstOccurrenceOrder() throws {
        var roster = AgentRoster()
        roster.setStarred(true, agent: AgentID(1371))
        let data = Data(#"{"starred":[1091,1371,1091,1261,1261]}"#.utf8)
        let incoming = try JSONDecoder().decode(AgentRoster.self, from: data)
        #expect(roster.merging(incoming).starred == [AgentID(1371), AgentID(1091), AgentID(1261)])
    }

    #if canImport(CloudKit)
    @Test func cloudKitRejectsMissingPartialErrorsAndUnrelatedRecordVersions() {
        let error = CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [CKRecord.ID: CKError]()])
        #expect(BackupSyncError(cloudKit: error) == .cloud(.rejected(code: error.errorCode)))
        let other = CKRecord(recordType: CloudKitPrivateDatabase.recordType, recordID: CKRecord.ID(recordName: "other"))
        let version = CloudKitPrivateDatabase.version(of: other)
        #expect(throws: BackupSyncError.cloud(.serverConflict)) {
            try CloudKitPrivateDatabase.record(at: version)
        }
    }
    #endif
}
