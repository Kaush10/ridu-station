import Foundation
import Testing
@testable import StationCore

struct CodexCycleOverviewTests {
    let now = Date(timeIntervalSince1970: 0)
    let closes = Date(timeIntervalSince1970: 65 * 60)

    @Test func showsLiveStarsTrialBossesAndCatalogLinks() throws {
        let catalog = catalog(bosses: ["Butcher", "Clockwork Sentinel", "New Boss"])
        let live = cycle(runs: [.init(boss: "Butcher", stars: 2, score: 12_000)])
        let overview = try #require(CodexCycleOverview(live: live, catalog: catalog, now: now, region: .asia))

        #expect(overview.countdown == "ENDS THU 09:05 · 1H 5M")
        #expect(overview.earnedStars == 2)
        #expect(overview.maxStars == 9)
        #expect(overview.trialBosses.map(\.name) == ["Dead End Butcher", "Clockwork Sentinel", "New Boss"])
        #expect(overview.trialBosses.map(\.catalogBoss?.name) == ["Dead End Butcher", "Clockwork Sentinel", nil])
        #expect(overview.trialBosses.map(\.id) == [1, 2, 3])
    }

    @Test func preservesLiveMaskAndOmitsAmbiguousFallbackIdentities() throws {
        let catalog = catalog(bosses: ["Butcher", "Clockwork Sentinel", "Secret Boss"])
        let live = cycle(runs: [.init(boss: "  Story ???  ", stars: 0, score: 0),
                                .init(boss: "Butcher", stars: 2, score: 12_000)])
        let overview = try #require(CodexCycleOverview(live: live, catalog: catalog, now: now, region: .asia))

        #expect(overview.trialBosses.map(\.name) == ["  Story ???  ", "Dead End Butcher"])
        #expect(overview.trialBosses.map(\.catalogBoss?.name) == [nil, "Dead End Butcher"])
    }

    @Test func catalogMaskTakesPrecedenceOverAnAliasReportedByHoYoLAB() throws {
        let catalog = catalog(bosses: ["Butcher", "Clockwork Sentinel", "Secret Boss"], masked: true)
        let live = cycle(runs: ["Butcher", "Clockwork Sentinel", "Secret Boss"].map {
            .init(boss: $0, stars: 0, score: 0)
        })
        let overview = try #require(CodexCycleOverview(live: live, catalog: catalog, now: now, region: .asia))

        #expect(overview.trialBosses.map(\.name) == ["Dead End Butcher", "Clockwork Sentinel", "???"])
        #expect(overview.trialBosses.last?.catalogBoss == nil)
    }

    @Test func usesCurrentBriefAndNeverCountsAdversityAsTrial() throws {
        let buff = CycleBuff(name: "United Strength", description: .init(paragraphs: []), iconURL: nil)
        let brief = DeadlyAssaultCycleBrief(cycleId: "trial", startsAt: now, endsAt: closes, artworkURL: nil,
                                          selectableBuffs: [buff],
                                          stages: [stage("Butcher"), stage("???"), stage("Adversity", mode: .adversity)],
                                          savedAt: nil)
        let overview = try #require(CodexCycleOverview(brief: brief, catalog: .none, now: now, region: .asia))
        #expect(overview.trialBosses.map(\.name) == ["Butcher", "???"])
        #expect(overview.selectableBuffs.map(\.name) == ["United Strength"])
        #expect(overview.earnedStars == nil)
        #expect(overview.closes == closes)
        #expect(CodexCycleOverview(brief: brief, catalog: .none, now: closes, region: .asia) == nil)
        #expect(CodexCycleOverview(brief: brief, catalog: .none, now: now.addingTimeInterval(-1), region: .asia) == nil)
    }

    @Test func fallsBackToActiveCatalogWithoutUsingAnExpiredAccountCycle() throws {
        let catalog = catalog(bosses: ["Butcher", "Clockwork Sentinel", "???"])
        let expired = AssaultCycle(id: 99, opens: now.addingTimeInterval(-3_600), closes: now,
                                   stars: 9, score: 60_000, runs: [.init(boss: "Old Boss", stars: 3, score: 20_000)])
        let overview = try #require(CodexCycleOverview(live: expired, catalog: catalog, now: now, region: .asia))

        #expect(overview.earnedStars == nil)
        #expect(overview.trialBosses.map(\.name) == ["Dead End Butcher", "Clockwork Sentinel", "???"])
        #expect(overview.trialBosses.last?.catalogBoss == nil)
    }

    @Test func preservesRepeatedMasksAsSeparateTrialRooms() throws {
        let catalog = catalog(bosses: ["Butcher", "???", "???"])
        let live = AssaultCycle(id: 1, opens: now, closes: closes, stars: 0, score: 0,
                                runs: [.init(boss: "???", stars: 0, score: 0),
                                       .init(boss: "Butcher", stars: 0, score: 0)])
        let overview = try #require(CodexCycleOverview(live: live, catalog: catalog, now: now, region: .asia))
        #expect(overview.earnedStars == 0)
        #expect(overview.trialBosses.map(\.name) == ["???", "Dead End Butcher", "???"])
        #expect(overview.trialBosses.map(\.id) == [1, 2, 3])
        #expect(overview.trialBosses.map(\.catalogBoss?.name) == [nil, "Dead End Butcher", nil])
    }

    private func catalog(bosses: [String], masked: Bool = false) -> CatalogEndgame {
        CatalogEndgame(bosses: [.init(name: "Dead End Butcher", shortName: "Butcher", weaknesses: [.ice]),
                                .init(name: "Clockwork Sentinel", weaknesses: [.electric]),
                                .init(name: masked ? "???" : "Secret Boss", weaknesses: [.fire],
                                      aliases: masked ? ["Secret Boss"] : ["Story ???"])],
                       assaultLineups: [.init(opens: now, closes: closes, bosses: bosses)], shiyuWindows: [])
    }

    private func cycle(runs: [AssaultCycle.Run]) -> AssaultCycle {
        AssaultCycle(id: 1, opens: now, closes: closes, stars: 2, score: 12_000, runs: runs, hasHard: true,
                     hardChallenges: [.init(boss: "Adversity", stars: 3, score: 20_000)])
    }

    private func stage(_ name: String, mode: DeadlyAssaultStageBrief.Mode = .trial) -> DeadlyAssaultStageBrief {
        DeadlyAssaultStageBrief(mode: mode, bossName: name, enemyLevel: 70, weaknesses: [], resistances: [],
                              suggestedSpecialty: nil, stageMechanic: .init(paragraphs: []),
                              performanceRule: .init(paragraphs: []), targetScores: [])
    }
}
