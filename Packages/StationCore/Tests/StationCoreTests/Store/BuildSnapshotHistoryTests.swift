import Foundation
import Testing
@testable import StationCore

struct BuildSnapshotHistoryTests {
    let uid = StoreFixtures.uid
    let yixuanID = AgentID(1371)
    let monday = StoreFixtures.time("2026-11-30T10:00:00-05:00")
    let wednesday = StoreFixtures.time("2026-12-02T10:00:00-05:00")
    let friday = StoreFixtures.now

    @Test func appendsOnlyWhenTheBuildContentChanges() throws {
        let yixuan = try GradingFixtures.build(1371)
        let rereadFromHoYoLAB = try #require(GradingFixtures.withoutRollCounts(yixuan))
        var history = BuildSnapshotHistory()
        let appended = [
            history.record(StoreFixtures.snapshot(yixuan, at: monday), for: uid),
            history.record(StoreFixtures.snapshot(yixuan, at: wednesday), for: uid),
            history.record(StoreFixtures.snapshot(rereadFromHoYoLAB, at: wednesday), for: uid),
            history.record(StoreFixtures.snapshot(try StoreFixtures.weakerYixuan(), at: friday), for: uid),
        ]
        #expect(appended == [true, false, false, true])

        #expect(history.snapshots(of: yixuanID, for: uid).map(\.takenAt) == [monday, friday])
        #expect(history.agents(for: uid) == [yixuanID])
        #expect(history.agents(for: StoreFixtures.otherUID).isEmpty)
    }

    @Test func theBaselineIsTheOldestUntilAPinMovesIt() throws {
        let yixuan = try GradingFixtures.build(1371)
        var history = BuildSnapshotHistory()
        history.record(StoreFixtures.snapshot(yixuan, at: monday), for: uid)
        let weaker = StoreFixtures.snapshot(try StoreFixtures.weakerYixuan(), at: wednesday)
        history.record(weaker, for: uid)
        history.record(StoreFixtures.snapshot(yixuan, at: friday), for: uid)

        let fromOldest = try #require(history.diffAgainstBaseline(of: yixuanID, for: uid))
        #expect(history.baseline(of: yixuanID, for: uid) == .oldest(StoreFixtures.snapshot(yixuan, at: monday)))
        #expect(fromOldest.effectiveRollsDeltaLabel == "0.0")
        #expect(!fromOldest.buildChanged)

        try history.pinBaseline(weaker, for: uid)
        let fromPin = try #require(history.diffAgainstBaseline(of: yixuanID, for: uid))
        #expect(history.baseline(of: yixuanID, for: uid) == .pinned(weaker))
        #expect(fromPin.effectiveRollsDeltaLabel == "+4.2")
        #expect(fromPin.tierDelta == 1)

        history.unpinBaseline(of: yixuanID, for: uid)
        #expect(history.diffAgainstBaseline(of: yixuanID, for: uid)?.effectiveRollsDeltaLabel == "0.0")
        #expect(history.diffAgainstBaseline(of: AgentID(1091), for: uid) == nil)
    }

    @Test func pinningASnapshotTheHistoryNeverSawIsRejected() throws {
        var history = BuildSnapshotHistory()
        history.record(StoreFixtures.snapshot(try GradingFixtures.build(1371), at: monday), for: uid)
        let stranger = StoreFixtures.snapshot(try StoreFixtures.weakerYixuan(), at: friday)

        #expect(throws: PublicArchiveError.unknownSnapshot(yixuanID)) { try history.pinBaseline(stranger, for: uid) }
        #expect(throws: PublicArchiveError.unknownSnapshot(yixuanID)) {
            try history.pinBaseline(stranger, for: StoreFixtures.otherUID)
        }
        #expect(history.baseline(of: yixuanID, for: uid)?.snapshot.takenAt == monday)
    }

    @Test func mergingUnionsBothHistoriesAndKeepsTheLocalPin() throws {
        let yixuan = StoreFixtures.snapshot(try GradingFixtures.build(1371), at: monday)
        let weaker = StoreFixtures.snapshot(try StoreFixtures.weakerYixuan(), at: wednesday)
        var phone = BuildSnapshotHistory()
        phone.record(yixuan, for: uid)
        try phone.pinBaseline(yixuan, for: uid)
        var backup = BuildSnapshotHistory()
        backup.record(yixuan, for: uid)
        backup.record(weaker, for: uid)
        try backup.pinBaseline(weaker, for: uid)

        let merged = phone.merging(backup)
        #expect(merged.snapshots(of: yixuanID, for: uid).map(\.takenAt) == [monday, wednesday])
        #expect(merged.baseline(of: yixuanID, for: uid) == .pinned(yixuan))
        #expect(merged.merging(backup) == merged)
        #expect(BuildSnapshotHistory().merging(backup).baseline(of: yixuanID, for: uid) == .pinned(weaker))
    }

    @Test func decodingRejectsAPinThatPointsNowhere() throws {
        var history = BuildSnapshotHistory()
        let yixuan = StoreFixtures.snapshot(try GradingFixtures.build(1371), at: monday)
        history.record(yixuan, for: uid)
        try history.pinBaseline(yixuan, for: uid)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = String(decoding: try encoder.encode(history), as: UTF8.self)
        let dangling = json.replacingOccurrences(of: "\"pin\":{\"contentHash\":\"\(yixuan.contentHash)\"",
                                                 with: "\"pin\":{\"contentHash\":\"0000\"")
        #expect(dangling != json)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(BuildSnapshotHistory.self, from: Data(dangling.utf8))
        }
        #expect(try JSONDecoder().decode(BuildSnapshotHistory.self, from: Data(json.utf8)) == history)
    }
}
