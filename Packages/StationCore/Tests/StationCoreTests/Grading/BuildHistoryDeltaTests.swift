import Foundation
import Testing
@testable import StationCore

struct BuildHistoryDeltaTests {
    @Test func comparesSelectedHistoryWithTheActiveRead() throws {
        let yixuan = try GradingFixtures.build(1371)
        let weaker = try StoreFixtures.weakerYixuan()
        let earlier = StoreFixtures.now.addingTimeInterval(-120)
        let selected = StoreFixtures.snapshot(weaker, at: earlier.addingTimeInterval(60))
        let profile = AgentBuildProfiles.standard[AgentID(1371)]
        var history = BuildSnapshotHistory()
        history.record(StoreFixtures.snapshot(yixuan, at: earlier), for: StoreFixtures.uid)
        history.record(selected, for: StoreFixtures.uid)
        let delta = try #require(BuildHistoryDelta(baseline: history.snapshots(of: yixuan.agentID, for: StoreFixtures.uid).last,
                                                   active: .init(yixuan, readAt: StoreFixtures.now), profile: profile))

        #expect(delta.diff.baseline.takenAt == selected.takenAt)
        #expect(delta.diff.current.takenAt == StoreFixtures.now)
        #expect(delta.diff.buildChanged)
        #expect(delta.statChanges.map(\.stat) == [.hpPercent, .atkPercent])
        #expect(delta.statChanges.map(\.delta) == [6, -3])
        #expect(delta.slotChanges.map(\.slot) == [.one])
        #expect(delta.slotChanges.map(\.kind) == [.swapped])
        #expect(isClose(delta.slotChanges.first?.effectiveRollsDelta, 4.87))
    }

    @Test func emptyHistoryMissingBuildAndWrongAgentCannotProduceDelta() throws {
        let yixuan = try GradingFixtures.build(1371)
        let read = AgentRoster.Read(yixuan, readAt: StoreFixtures.now)
        let empty = BuildSnapshotHistory().baseline(of: yixuan.agentID, for: StoreFixtures.uid)
        let same = StoreFixtures.snapshot(yixuan, at: StoreFixtures.now)
        let other = StoreFixtures.snapshot(try GradingFixtures.build(1091), at: StoreFixtures.now)

        #expect(BuildHistoryDelta(baseline: empty?.snapshot, active: read, profile: nil) == nil)
        #expect(BuildHistoryDelta(baseline: same, active: nil, profile: nil) == nil)
        #expect(BuildHistoryDelta(baseline: other, active: read, profile: nil) == nil)
    }

    @Test func legacySnapshotRetainsGradeDeltasWithoutInventingGearChanges() throws {
        let yixuan = try GradingFixtures.build(1371)
        let earlier = StoreFixtures.snapshot(try StoreFixtures.weakerYixuan(), at: StoreFixtures.now.addingTimeInterval(-60))
        var record = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(earlier)) as? [String: Any])
        record.removeValue(forKey: "build")
        let legacy = try JSONDecoder().decode(BuildSnapshot.self, from: JSONSerialization.data(withJSONObject: record))
        let delta = try #require(BuildHistoryDelta(baseline: legacy, active: .init(yixuan, readAt: StoreFixtures.now),
                                                   profile: AgentBuildProfiles.standard[yixuan.agentID]))

        #expect(delta.diff.buildChanged)
        #expect(isClose(delta.diff.effectiveRollsDelta, 4.87))
        #expect(delta.statChanges.isEmpty)
        #expect(delta.slotChanges.isEmpty)
    }
}
