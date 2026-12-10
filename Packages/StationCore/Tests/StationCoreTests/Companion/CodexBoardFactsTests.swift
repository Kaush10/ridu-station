import Foundation
@testable import StationCore
import Testing

struct CodexBoardFactsTests {
    private let catalog = PublicCatalog.bundled
    private let now = Date(timeIntervalSince1970: 100)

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
        #expect(disc.primaryPieceCount == 2)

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
        let one = try #require(GradingFixtures.disc(.one, set: setID, main: .flatHP, []))
        let two = try #require(GradingFixtures.disc(.two, set: setID, main: .flatATK, []))
        return try #require(AgentBuild(agentID: AgentID(agent), source: .enka, level: 60, mindscape: 0,
                                       engine: engine, discs: [one, two], skills: [:], stats: [:]))
    }
}
