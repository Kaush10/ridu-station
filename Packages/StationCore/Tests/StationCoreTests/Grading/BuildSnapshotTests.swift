import Foundation
import Testing
@testable import StationCore

struct BuildSnapshotTests {
    let profiles = AgentBuildProfiles.standard
    let baselineDay = Date(timeIntervalSince1970: 1_795_000_000)
    let laterDay = Date(timeIntervalSince1970: 1_795_086_400)

    func snapshot(_ build: AgentBuild, at date: Date) -> BuildSnapshot {
        BuildSnapshot(build: build, grade: DiscGradingEngine.grade(build, profile: profiles[build.agentID]), takenAt: date)
    }

    @Test func contentHashCoversEngineDiscsAndSkillsOnly() throws {
        let yixuan = try GradingFixtures.build(1371)
        let hash = BuildSnapshot.contentHash(of: yixuan)
        #expect(hash == "242aab5b661184d35cef482ed4eb795e2513ccbcfb06af5b82a263cfc41a9021")

        let shuffled = try #require(GradingFixtures.replacing(yixuan, with: yixuan.discs.compactMap { disc in
            DriveDisc(slot: disc.slot, setID: disc.setID, rarity: disc.rarity, level: disc.level, main: disc.main,
                      subs: disc.subs.reversed())
        }))
        #expect(BuildSnapshot.contentHash(of: shuffled) == hash)
        #expect(BuildSnapshot.contentHash(of: try #require(GradingFixtures.withoutRollCounts(yixuan))) == hash)
        var stats = yixuan.stats
        stats[.critRate] = 90
        #expect(BuildSnapshot.contentHash(of: try #require(GradingFixtures.replacing(yixuan, with: [], stats: stats)))
            == hash)

        var skills = yixuan.skills
        skills[.core] = 6
        let fewerSkills = try #require(AgentBuild(agentID: yixuan.agentID, source: yixuan.source, level: yixuan.level,
                                                  mindscape: yixuan.mindscape, engine: yixuan.engine,
                                                  discs: yixuan.discs, skills: skills, stats: yixuan.stats))
        #expect(BuildSnapshot.contentHash(of: fewerSkills) != hash)
        let otherEngine = try #require(AgentBuild(agentID: yixuan.agentID, source: yixuan.source,
                                                  level: yixuan.level, mindscape: yixuan.mindscape,
                                                  engine: EquippedEngine(id: 14137, rarity: .s, level: 60,
                                                                         modification: 2, refinement: 2),
                                                  discs: yixuan.discs, skills: yixuan.skills, stats: yixuan.stats))
        #expect(BuildSnapshot.contentHash(of: otherEngine) != hash)
    }

    @Test func snapshotsCarryTheGradeNumbersAndRoundTrip() throws {
        let saved = snapshot(try GradingFixtures.build(1371), at: baselineDay)
        let numbers = try #require(saved.numbers)
        #expect(isClose(numbers.effectiveRolls, 35.75))
        #expect(numbers.tier == .sss)
        #expect(numbers.precision == .exactEnka)
        #expect(saved.agentID == AgentID(1371))
        #expect(try JSONDecoder().decode(BuildSnapshot.self, from: JSONEncoder().encode(saved)) == saved)
        #expect(snapshot(try GradingFixtures.build(1131), at: baselineDay).numbers == nil)
    }

    @Test func swappingOutAStrongDiscReadsAsMinusFourPointTwo() throws {
        let yixuan = try GradingFixtures.build(1371)
        let weaker = try #require(GradingFixtures.disc(.one, set: 33100, main: .flatHP, mainValue: 2200, [
            (.critRate, 2.4, .exact(1)), (.atkPercent, 3, .exact(1)), (.flatATK, 76, .exact(4)), (.pen, 18, .exact(2)),
        ]))
        let current = try #require(GradingFixtures.replacing(yixuan, with: [weaker]))
        let diff = try #require(BuildDiff(baseline: snapshot(yixuan, at: baselineDay),
                                          current: snapshot(current, at: laterDay)))
        let before = 3 * 1.0 + 2 * 1.0 + 2 * 0.75 + 2 * 0.0
        let after = 1 * 1.0 + 1 * 0.5 + 4 * 0.2 + 2 * 0.0
        #expect(isClose(diff.effectiveRollsDelta, after - before))
        #expect(isClose(diff.effectiveRollsDelta, -4.2))
        #expect(diff.effectiveRollsDeltaLabel == "-4.2")
        #expect(diff.tierDelta == -1)
        #expect(diff.current.numbers?.tier == .ss)
        #expect(diff.buildChanged)

        let improvement = try #require(BuildDiff(baseline: snapshot(current, at: baselineDay),
                                                 current: snapshot(yixuan, at: laterDay)))
        #expect(improvement.effectiveRollsDeltaLabel == "+4.2")
        #expect(improvement.tierDelta == 1)
        let unchanged = try #require(BuildDiff(baseline: snapshot(yixuan, at: baselineDay),
                                               current: snapshot(yixuan, at: laterDay)))
        #expect(unchanged.effectiveRollsDeltaLabel == "0.0")
        #expect(unchanged.tierDelta == 0)
        #expect(!unchanged.buildChanged)
    }

    @Test func diffsNeedOneAgentAndTwoGradedSides() throws {
        let yixuan = snapshot(try GradingFixtures.build(1371), at: baselineDay)
        #expect(BuildDiff(baseline: yixuan, current: snapshot(try GradingFixtures.build(1091), at: laterDay)) == nil)
        let soukaku = try GradingFixtures.build(1131)
        let unbuilt = try #require(BuildDiff(baseline: snapshot(soukaku, at: baselineDay),
                                             current: snapshot(soukaku, at: laterDay)))
        #expect(unbuilt.effectiveRollsDelta == nil)
        #expect(unbuilt.tierDelta == nil)
        #expect(unbuilt.effectiveRollsDeltaLabel == nil)
    }
}
