import Foundation
@testable import StationCore
import Testing

struct CodexBoardFactsTests {
    private let catalog = PublicCatalog.bundled
    private let now = Date(timeIntervalSince1970: 100)

    @Test func canonicalBossWinsAliasCollisionsAcrossBoardSearchAndCycle() throws {
        let endgame = CatalogEndgame(bosses: [
            .init(name: "First Boss", shortName: "Second Boss", weaknesses: [.fire], aliases: ["Story - ???"]),
            .init(name: "Second Boss", weaknesses: [.ice], aliases: ["Other Name"]),
        ], assaultLineups: [], shiyuWindows: [])
        let catalog = try PublicCatalog(generatedAt: now, agents: [], wEngines: [], bangboos: [], discSets: [],
                                        coming: [], codes: [], endgame: endgame)
        let stages = [stage("Other_Name", mode: .trial), stage("Story - ???", mode: .trial),
                      stage("SECOND BÓSS", mode: .adversity, level: 75)]
        let brief = DeadlyAssaultCycleBrief(cycleId: "current", startsAt: now, endsAt: now.addingTimeInterval(100),
                                          artworkURL: nil, selectableBuffs: [], stages: stages, savedAt: nil)

        let facts = CodexBoardFacts(catalog: catalog, currentCycle: brief)
        #expect(facts.bosses.map(\.name) == ["Second Boss", "Story - ???", "First Boss"])
        #expect(facts.bosses.map(\.stageNumber) == [1, 2, nil])

        let search = CodexSearchEngine(catalog: catalog, bossStages: stages)
        let matches = search.search(.init(category: .bosses, text: "Other Name")).matches
        guard case let .boss(match) = try #require(matches.first) else {
            Issue.record("Expected a boss match for Other Name")
            return
        }
        #expect(matches.count == 1)
        #expect(match.name == "Second Boss")
        #expect(match.stageLabel == "Trial 1")
        let masked = search.search(.init(category: .bosses, text: "Story")).matches
        #expect(masked.map(\.name) == ["Story - ???"])

        let overview = try #require(CodexCycleOverview(brief: brief, catalog: endgame, now: now, region: .america))
        #expect(overview.trialBosses.map(\.name) == ["Second Boss", "Story - ???"])
        #expect(overview.trialBosses.map(\.catalogBoss?.name) == ["Second Boss", nil])
    }

    @Test func bossRowsUseCurrentStageLevelRunStarsAndPhaseOneHP() throws {
        let uid = StoreFixtures.uid
        let trial = stage("Dead End Butcher", mode: .trial)
        let masked = stage("Newborn Chain - ???", mode: .trial)
        let adversity = stage("Clockwork Sentinel", mode: .adversity, level: 75)
        let close = now.addingTimeInterval(100)
        let cycle = DeadlyAssaultCycleBrief(cycleId: "current", startsAt: now, endsAt: close,
                                          artworkURL: nil, selectableBuffs: [], stages: [trial, masked, adversity], savedAt: nil)
        var archive = EndgameArchive()
        archive.recordAssaultRead([
            AssaultCycle(id: 2, opens: now, closes: close, stars: 9, score: 40_000,
                         runs: [.init(boss: "Butcher", stars: 3, score: 9_000)],
                         hasHard: true, hardChallenges: [.init(boss: adversity.bossName, stars: 1, score: 31_000)]),
            AssaultCycle(id: 1, opens: now.addingTimeInterval(-100), closes: now, stars: 3, score: 20_000,
                         runs: [.init(boss: masked.bossName, stars: 3, score: 20_000)]),
        ], for: uid, readAt: now)

        let board = CodexBoardFacts(catalog: catalog, currentCycle: cycle,
                                    bossIntel: [try intel(trial.bossName, hp: 24_600), try intel(adversity.bossName, hp: 39_000)],
                                    archive: archive, uid: uid)
        let butcher = try #require(board.bosses.first { $0.name == trial.bossName })
        #expect(butcher.stageLabel == "Stage 1")
        #expect(butcher.stageNumber == 1)
        #expect(butcher.level == 70)
        #expect(butcher.stars == 3)
        #expect(butcher.hp == 24_600)

        let sentinel = try #require(board.bosses.first { $0.name == adversity.bossName })
        #expect(sentinel.stageLabel == "Adversity")
        #expect(sentinel.stageNumber == nil)
        #expect(sentinel.level == 75)
        #expect(sentinel.stars == 1)
        #expect(sentinel.hp == 39_000)

        let hidden = try #require(board.bosses.first { $0.name == "Newborn Chain - ???" })
        #expect(hidden.stageNumber == 2)
        #expect(hidden.stars == nil)
        #expect(hidden.hp == nil)
        #expect(board.bossesByHP.prefix(3).map(\.name) == ["Clockwork Sentinel", "Dead End Butcher", "Newborn Chain - ???"])

        let typhon = try #require(board.bosses.first { $0.name == "Autonomous Assault Unit - Typhon Destroyer" })
        #expect(typhon.level == nil)
    }

    @Test func gearRowsShowOneWearerAndSortBundledBaseATKBeforeUnknownValues() throws {
        let qingming = try #require(catalog.wEngine(14137))
        let demara = try #require(catalog.wEngine(13101))
        let uncatalogedStats = CatalogWEngine(id: 1, name: "Future W-Engine", rarity: .s,
                                              specialty: qingming.specialty, icon: qingming.icon)
        let fixture = try PublicCatalog(generatedAt: now, agents: catalog.agents,
                                        wEngines: [demara, uncatalogedStats, qingming], bangboos: [],
                                        discSets: catalog.discSets, coming: [], codes: [])
        var roster = AgentRoster()
        roster.recordBuild(try build(1371, engineID: qingming.id, refinement: 2, setID: 31000), readAt: now)
        let single = CodexBoardFacts(catalog: fixture, roster: roster)
        let engine = try #require(single.wEngines.first { $0.id == qingming.id })
        #expect(engine.name == "Qingming Birdcage")
        #expect(engine.equippedCount == 1)
        #expect(engine.primaryWearerName == "Yixuan")
        #expect(engine.primaryRefinement == 2)
        #expect(engine.baseATK == 50...743)
        #expect(single.wEnginesByBaseATK.map(\.id) == [14137, 13101, 1])
        #expect(single.wEnginesByBaseATK.last?.baseATK == nil)

        let disc = try #require(single.driveDiscs.first { $0.id == 31000 })
        #expect(disc.equippedCount == 1)
        #expect(disc.primaryWearerName == "Yixuan")
        #expect(disc.primaryPieceCount == 4)

        roster.recordBuild(try build(1011, engineID: qingming.id, refinement: 3, setID: 31000), readAt: now)
        let multiple = CodexBoardFacts(catalog: fixture, roster: roster)
        let sharedEngine = try #require(multiple.wEngines.first { $0.id == qingming.id })
        #expect(sharedEngine.equippedCount == 2)
        #expect(sharedEngine.primaryWearerName == nil)
        #expect(sharedEngine.primaryRefinement == nil)
        let sharedDisc = try #require(multiple.driveDiscs.first { $0.id == 31000 })
        #expect(sharedDisc.equippedCount == 2)
        #expect(sharedDisc.primaryWearerName == nil)
    }

    @Test func discUsageCountsActiveFourPiecesOncePerPreferredBuild() throws {
        let astral = 32800
        let branch = 32700
        let set = try #require(catalog.discSet(astral))
        var roster = AgentRoster()
        for pieces in 1...5 {
            roster.recordBuild(try discBuild(1000 + pieces, sets: Array(repeating: astral, count: pieces)), readAt: now)
        }
        roster.recordBuild(try discBuild(1004, sets: [astral, astral, astral, astral], source: .hoyolab), readAt: now)
        roster.recordBuild(try discBuild(1006, sets: [astral, astral, branch, branch]), readAt: now)
        roster.recordBuild(try discBuild(1007, sets: [branch, branch, branch, branch, astral, astral]), readAt: now)
        roster.recordBuild(try discBuild(1008, sets: [astral, astral, astral, astral]), readAt: now)
        roster.recordBuild(try discBuild(1008, sets: [astral], source: .hoyolab), readAt: now)

        let board = CodexBoardFacts(catalog: catalog, roster: roster)
        let astralRow = try #require(board.driveDiscs.first { $0.id == astral })
        let branchRow = try #require(board.driveDiscs.first { $0.id == branch })
        #expect(astralRow.equippedCount == 2)
        #expect(astralRow.primaryWearerName == nil)
        #expect(branchRow.equippedCount == 1)
        #expect(branchRow.primaryWearerName == "Agent 1007")
        #expect(branchRow.primaryPieceCount == 4)
        #expect(catalog.fourPieceWearers(in: set.routineCleanup, roster: roster) == 3)
        #expect(CodexInventory.discSetWearers(for: astral, in: roster).map(\.pieceCount) == [4, 5, 2, 3, 2, 2])
    }

    private func stage(_ name: String, mode: DeadlyAssaultStageBrief.Mode, level: Int = 70) -> DeadlyAssaultStageBrief {
        DeadlyAssaultStageBrief(mode: mode, bossName: name, enemyLevel: level, weaknesses: [], resistances: [],
                               suggestedSpecialty: nil, stageMechanic: .init(paragraphs: []),
                               performanceRule: .init(paragraphs: []), targetScores: [])
    }

    private func intel(_ name: String, hp: Int) throws -> BossIntel {
        try JSONDecoder().decode(BossIntel.self, from: Data("""
        {"name":"\(name)","wikiTitle":"\(name)","weaknesses":[],"resistances":[],
         "phases":[{"phase":1,"hp":\(hp),"elementalResistances":[]},{"phase":2,"hp":96000,"elementalResistances":[]}],
         "overview":{"paragraphs":[]}}
        """.utf8))
    }

    private func build(_ agent: Int, engineID: Int, refinement: Int, setID: Int) throws -> AgentBuild {
        let engine = EquippedEngine(id: engineID, rarity: .s, level: 60, modification: 5, refinement: refinement)
        return try discBuild(agent, sets: Array(repeating: setID, count: 4), engine: engine)
    }

    private func discBuild(_ agent: Int, sets: [Int], source: BuildSource = .enka, engine: EquippedEngine? = nil) throws -> AgentBuild {
        let mains: [StatKind] = [.flatHP, .flatATK, .flatDEF, .atkPercent, .atkPercent, .atkPercent]
        let discs = try zip(DiscSlot.allCases, sets).map { slot, set in
            try #require(GradingFixtures.disc(slot, set: set, main: mains[slot.rawValue - 1], []))
        }
        return try #require(AgentBuild(agentID: AgentID(agent), source: source, level: 60, mindscape: 0,
                                       engine: engine, discs: discs, skills: [:], stats: [:]))
    }
}
