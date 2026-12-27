import Foundation
import Testing
@testable import StationCore

struct BuildDiffTests {
    let profile = AgentBuildProfiles.standard[AgentID(1371)]!

    @Test func valuedTotalsSumDiscPercentagesAndUseSheetValues() throws {
        let four = try #require(GradingFixtures.disc(.four, main: .atkPercent, mainValue: 30, [
            (.hpPercent, 3, .unknown), (.defPercent, 4.8, .unknown), (.critRate, 2.4, .unknown),
        ]))
        let five = try #require(GradingFixtures.disc(.five, main: .hpPercent, mainValue: 30, [
            (.atkPercent, 6, .unknown), (.defPercent, 9.6, .unknown), (.flatATK, 57, .unknown),
        ]))
        let six = try #require(GradingFixtures.disc(.six, main: .defPercent, mainValue: 48, [
            (.atkPercent, 3, .unknown), (.hpPercent, 6, .unknown),
        ]))
        let build = try #require(AgentBuild(agentID: AgentID(1371), source: .enka, level: 60, mindscape: 0, engine: nil,
                                           discs: [four, five, six], skills: [:],
                                           stats: [.atkPercent: 50, .flatATK: 57, .critRate: 32]))

        #expect(build.valuedTotal(.atkPercent) == 39)
        #expect(build.valuedTotal(.hpPercent) == 39)
        #expect(isClose(build.valuedTotal(.defPercent), 62.4))
        #expect(build.valuedTotal(.flatATK) == nil)
        #expect(build.valuedTotal(.critRate) == 32)
    }

    @Test func readsStatAndSlotChangesFromTheStoredBuilds() throws {
        let yixuan = try GradingFixtures.build(1371)
        let weaker = try StoreFixtures.weakerYixuan()
        let diff = try #require(BuildDiff(baseline: StoreFixtures.snapshot(weaker, at: StoreFixtures.time("2026-11-18T10:00:00-05:00")),
                                          current: StoreFixtures.snapshot(yixuan, at: StoreFixtures.now)))

        #expect(diff.statChanges(profile: profile).map(\.stat) == [.hpPercent, .atkPercent])
        #expect(diff.statChanges(profile: profile).map(\.delta) == [6, -3])
        let slots = diff.slotChanges(profile: profile)
        #expect(slots.map(\.slot) == [.one])
        #expect(slots.map(\.kind) == [.swapped])
        #expect(isClose(slots.first.flatMap(\.effectiveRollsDelta), 4.87))
    }

    @Test func sourceAndSubstatOrderChangesLeaveTheSameDiscsEquipped() throws {
        let build = try GradingFixtures.build(1371)
        let inferred = try #require(GradingFixtures.withoutRollCounts(build))
        let disc = try #require(inferred.disc(in: .one))
        let reordered = try #require(DriveDisc(slot: .one, setID: disc.setID, rarity: disc.rarity, level: disc.level,
                                               main: disc.main, subs: disc.subs.reversed()))
        let unchanged = try #require(GradingFixtures.replacing(inferred, with: [reordered]))
        let baseline = StoreFixtures.snapshot(build, at: StoreFixtures.now)
        let current = StoreFixtures.snapshot(unchanged, at: StoreFixtures.now)
        let diff = try #require(BuildDiff(baseline: baseline, current: current))
        #expect(!diff.buildChanged)
        #expect(diff.slotChanges(profile: nil).isEmpty)
    }

    @Test func aSameLevelReplacementWithAnExtraSubstatIsASwap() throws {
        let build = try GradingFixtures.build(1371)
        let first = try #require(GradingFixtures.disc(.one, level: 0, main: .flatHP, [
            (.critRate, 2.4, .unknown), (.atkPercent, 3, .unknown), (.pen, 9, .unknown),
        ]))
        let second = try #require(DriveDisc(slot: .one, setID: first.setID, rarity: .s, level: 0, main: first.main,
                                            subs: first.subs + [DiscSubstat(StatAmount(.critDMG, 4.8), rolls: .unknown)]))
        let old = try #require(GradingFixtures.replacing(build, with: [first]))
        let new = try #require(GradingFixtures.replacing(build, with: [second]))
        let swap = try #require(BuildDiff(baseline: StoreFixtures.snapshot(old, at: StoreFixtures.now),
                                          current: StoreFixtures.snapshot(new, at: StoreFixtures.now)))
        #expect(swap.slotChanges(profile: profile).map(\.kind) == [.swapped])
    }

    @Test func anUpgradedDiscCountsAsLeveled() throws {
        let yixuan = try GradingFixtures.build(1371)
        let six = try #require(yixuan.disc(in: .six))
        var subs = six.subs
        let index = try #require(subs.firstIndex { $0.amount.stat == .critDMG })
        let critDMG = subs[index]
        guard case .exact(let rolls) = critDMG.rolls else { throw CancellationError() }
        subs[index] = DiscSubstat(StatAmount(.critDMG, critDMG.amount.value - 4.8), rolls: .exact(rolls - 1))
        let earlier = try #require(DriveDisc(slot: .six, setID: six.setID, rarity: six.rarity, level: 12, main: six.main,
                                             subs: subs))
        let before = try #require(GradingFixtures.replacing(yixuan, with: [earlier]))
        let diff = try #require(BuildDiff(baseline: StoreFixtures.snapshot(before, at: StoreFixtures.time("2026-11-18T10:00:00-05:00")),
                                          current: StoreFixtures.snapshot(yixuan, at: StoreFixtures.now)))

        #expect(diff.slotChanges(profile: profile).map(\.kind) == [.leveled])
        #expect(diff.slotChanges(profile: profile).first?.effectiveRollsDelta == 1)
    }

    @Test func aChangedDiscHasNoRollDeltaWhenTheEarlierBuildHadNoGrade() throws {
        let yixuan = try GradingFixtures.build(1371)
        let weaker = try StoreFixtures.weakerYixuan()
        let fiveDiscs = try #require(AgentBuild(agentID: weaker.agentID, source: weaker.source, level: weaker.level,
                                                mindscape: weaker.mindscape, engine: weaker.engine,
                                                discs: weaker.discs.filter { $0.slot != .six }, skills: weaker.skills,
                                                stats: weaker.stats))
        let diff = try #require(BuildDiff(baseline: StoreFixtures.snapshot(fiveDiscs, at: StoreFixtures.time("2026-11-18T10:00:00-05:00")),
                                          current: StoreFixtures.snapshot(yixuan, at: StoreFixtures.now)))

        let slots = diff.slotChanges(profile: profile)
        #expect(slots.map(\.kind) == [.swapped, .equipped])
        #expect(slots.first?.effectiveRollsDelta == nil)
        #expect(isClose(slots.last?.effectiveRollsDelta, 6.28))
    }

    @Test func snapshotsWithoutBuildsShowOnlyTheNumbers() throws {
        let wire: [String: Any] = ["agentID": 1371, "takenAt": 0, "contentHash": "legacy"]
        let legacy = try JSONDecoder().decode(BuildSnapshot.self, from: JSONSerialization.data(withJSONObject: wire))
        let diff = try #require(BuildDiff(baseline: legacy, current: StoreFixtures.snapshot(try GradingFixtures.build(1371),
                                                                                             at: StoreFixtures.now)))
        #expect(diff.statChanges(profile: profile).isEmpty)
        #expect(diff.slotChanges(profile: profile).isEmpty)
        #expect(diff.effectiveRollsDelta == nil)
    }
}
