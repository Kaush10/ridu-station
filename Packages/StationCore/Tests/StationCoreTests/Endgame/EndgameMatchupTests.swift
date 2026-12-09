import Foundation
import Testing
@testable import StationCore

struct EndgameMatchupTests {
    struct Matchup: Sendable, CustomTestStringConvertible {
        let boss: String
        let preferred: [Int]
        let alternative: [Int]
        let reason: TeamScoreBreakdown.Reason.Kind

        var testDescription: String { boss }
    }

    static let matchups: [Matchup] = [
        .init(boss: "Sacrifice Bringer", preferred: [1091, 1221, 1411], alternative: [1191, 1141, 1131],
              reason: .bossOpening),
        .init(boss: "Miasma Priest", preferred: [1371, 1391, 1451], alternative: [1241, 1251, 1031],
              reason: .archetypeMatchup),
        .init(boss: "Wandering Hunter", preferred: [1051, 1481, 1451], alternative: [1191, 1141, 1131],
              reason: .archetypeMatchup),
        .init(boss: "Notorious Pompey", preferred: [1321, 1161, 1151], alternative: [1321, 1101, 1151],
              reason: .bossOpening),
        .init(boss: "Notorious Marionettes", preferred: [1291, 1141, 1161], alternative: [1191, 1141, 1131],
              reason: .bossOpening),
        .init(boss: "Typhon Slugger", preferred: [1381, 1361, 1071], alternative: [1111, 1211, 1181],
              reason: .bossOpening),
        .init(boss: "The Defiler", preferred: [1381, 1361, 1301], alternative: [1221, 1271, 1211],
              reason: .archetypeMatchup),
        .init(boss: "Thrall & Sobek", preferred: [1291, 1141, 1161], alternative: [1261, 1271, 1171],
              reason: .bossOpening),
    ]

    @Test(arguments: matchups)
    func aTeamThatPlaysTheFightOutranksTheAlternative(_ matchup: Matchup) throws {
        let engine = TeamScoringEngine()
        let boss = try #require(engine.boss(named: matchup.boss))
        let preferred = engine.score(matchup.preferred.map(AgentID.init(_:)), against: boss)
        let alternative = engine.score(matchup.alternative.map(AgentID.init(_:)), against: boss)
        #expect(preferred.legality == .legal, "\(preferred.reasons.map(\.text))")
        #expect(preferred.reasons.contains { $0.kind == matchup.reason && $0.points > 0 })
        #expect(preferred.score > alternative.score, "\(preferred.reasons.map(\.text)) vs \(alternative.reasons.map(\.text))")
        if matchup.boss == "Typhon Slugger" {
            #expect(alternative.legality == .disqualified)
            #expect(alternative.reasons.contains { $0.kind == .defensiveAssistShortfall })
        } else {
            #expect(alternative.legality == .legal)
        }
    }

    @Test func otaCanOverrideAnExistingAgentAndBossAndAddANewBoss() throws {
        let baseline = PublicCatalog.bundled
        let miyabi = AgentID(1091)
        let team = [miyabi, AgentID(1221), AgentID(1411)]
        let original = TeamScoringEngine(catalog: baseline)
        let legacy = try PublicCatalog.decode(CatalogSample.json())
        #expect(legacy.teamCombat == .init())
        #expect(TeamScoringEngine(catalog: legacy).boss(named: "Sacrifice Bringer")?.weaknesses == [.ice])

        let data = try CatalogJSON.encoder.encode(baseline)
        var document = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        document["teamCombat"] = [
            "agents": ["1091": ["role": "carry", "archetype": "anomaly", "fieldTime": "onField"]],
            "bosses": [
                "Sacrifice Bringer": ["weaknesses": ["Fire"], "shill": ["anomaly": -1]],
                "Training Trial": ["minimumDefensiveAssists": 2],
            ],
        ]
        let remote = try PublicCatalog.decode(JSONSerialization.data(withJSONObject: document))
        #expect(try PublicCatalog.decode(CatalogJSON.encoder.encode(remote)) == remote)
        let updated = TeamScoringEngine(catalog: remote)
        let before = try #require(original.boss(named: "Sacrifice Bringer"))
        let after = try #require(updated.boss(named: "Sacrifice - Bringer"))
        #expect(before.weaknesses == [.ice])
        #expect(after.weaknesses == [.fire])
        #expect(updated.boss(named: "Training Trial")?.minimumDefensiveAssists == 2)
        #expect(updated.score(team, against: after).score < original.score(team, against: before).score)

        document["teamCombat"] = ["bosses": ["Bad data": ["shill": ["anomaly": 3]]]]
        #expect(throws: CatalogError.malformed) {
            try PublicCatalog.decode(JSONSerialization.data(withJSONObject: document))
        }
    }

    @Test func corpusDiffReportsPointAndRankChangesAndNewCoverage() throws {
        let before = TeamScoringEngine()
        let after = TeamScoringEngine(overrides: .init(bosses: [
            "Sacrifice - Bringer": .init(weaknesses: [.ice], shill: [.anomaly: .stronglyOpposes]),
            "Training Trial": .init(),
        ]))
        let anby = [1011, 1081, 1031].map(AgentID.init(_:))
        let miyabi = [1091, 1221, 1411].map(AgentID.init(_:))
        let ellen = [1191, 1141, 1131].map(AgentID.init(_:))
        let corpus: [TeamScoreDelta.Matchup] = [
            .init(boss: "Sacrifice Bringer", teams: [miyabi, ellen, miyabi.reversed()]),
            .init(boss: "Training Trial", teams: [anby]),
        ]
        #expect(TeamScoreDelta.compare(corpus, before: before, after: before).isEmpty)
        let changes = TeamScoreDelta.compare(corpus, before: before, after: after)
        #expect(changes.count == 3)
        let changedCarry = try #require(changes.first { $0.team == miyabi.sorted() })
        #expect(changedCarry.before?.rank == 1)
        #expect(changedCarry.after?.rank == nil)
        #expect(changedCarry.after?.breakdown.legality == .disqualified)
        #expect(changedCarry.points == -95)
        let promoted = try #require(changes.first { $0.team == ellen.sorted() })
        #expect(promoted.before?.rank == 2)
        #expect(promoted.after?.rank == 1)
        let added = try #require(changes.first { $0.boss == "Training Trial" })
        #expect(added.before == nil)
        #expect(added.after?.rank == 1)
    }

    @Test func liveStagesKeepTheirOwnAffinitiesAndKnownBossMechanics() {
        let engine = TeamScoringEngine()
        let mechanic = StructuredMechanic(paragraphs: [])
        let stage = DeadlyAssaultStageBrief(mode: .trial, bossName: "Autonomous Assault Unit - Typhon Destroyer",
                                            enemyLevel: 70, weaknesses: [.electric, .wind], resistances: [.fire],
                                            suggestedSpecialty: .attack, stageMechanic: mechanic, performanceRule: mechanic,
                                            targetScores: [])
        let profile = engine.boss(for: stage)
        #expect(profile.weaknesses == [.electric, .wind])
        #expect(profile.resistances == [.fire])
        #expect(profile.minimumDefensiveAssists == 2)
        #expect(profile.shill == [.attack: .favors])
        let monster = ShiyuCycle.Monster(id: 1, name: "Shiyu target", level: 70,
                                         affinities: [.fire: .weakness, .ice: .resistance, .ether: .neutral])
        #expect(engine.boss(for: monster) == .init(weaknesses: [.fire], resistances: [.ice]))
    }
}
