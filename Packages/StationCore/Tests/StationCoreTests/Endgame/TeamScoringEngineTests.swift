import Testing
@testable import StationCore

struct TeamScoringEngineTests {
    private let miyabi = AgentID(1091)
    private let ellen = AgentID(1191)
    private let lycaon = AgentID(1141)
    private let soukaku = AgentID(1131)
    private let astra = AgentID(1311)
    private let yuzuha = AgentID(1411)

    @Test func concurrentScansAndPullsMatchSerialResultsAcrossRosters() async throws {
        let ids = [1601, 1661, 1101, 1561, 1581, 1261, 1371, 1451, 1481, 1321, 1091, 1191].map(AgentID.init(_:))
        let rooms: [EndgameTeamAllocator.Encounter] = [
            .init(id: "first", profile: .init(weaknesses: [.fire])),
            .init(id: "second", profile: .init(resistances: [.ice])),
            .init(id: "third", profile: .init()),
        ]
        let overrides = TeamCombatCatalog(bosses: ["Trial": rooms[0].profile])
        let reference = TeamScoringEngine(overrides: overrides)
        let shared = TeamScoringEngine(overrides: overrides)
        let allocator = EndgameTeamAllocator(scorer: shared)
        let advisor = RosterPullAdvisor(scorer: shared)
        let cases = try [0, 1, 2, 9, 10, 12].map { count in
            let roster = Set(ids.prefix(count))
            let levels = Dictionary(uniqueKeysWithValues: ids.prefix(count).enumerated().map {
                ($1, $0 == count % 3 ? 30 : 60)
            })
            let scan = try EndgameTeamAllocator(scorer: reference).allocate(roster: roster, levels: levels, encounters: rooms)
            let pulls = RosterPullAdvisor(scorer: reference).recommendations(for: roster)
            return (roster, levels, scan, pulls)
        }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<4 {
                for (roster, levels, scan, pulls) in cases {
                    group.addTask {
                        let result = try allocator.allocate(roster: roster, levels: levels, encounters: rooms)
                        #expect(result == scan)
                        #expect(advisor.recommendations(for: roster) == pulls)
                    }
                }
            }
            try await group.waitForAll()
        }
    }

    @Test func invalidLevelsCannotChangeTheRosterBenchmark() {
        let scorer = TeamScoringEngine()
        let team = [ellen, lycaon, soukaku]
        let valid = scorer.score(team, against: .init(), levels: [ellen: 60])
        let invalid = scorer.score(team, against: .init(), levels: [ellen: 60, lycaon: 0, soukaku: 99])
        #expect(invalid == valid)
    }

    @Test func unusedBuffCannotRaiseTheSupportQuality() {
        let team = [ellen, lycaon, yuzuha]
        let better = AgentCombatProfile(role: .support, fieldTime: .offField,
                                        supplies: [.anomalyProficiency, .anomalyBuildup], scoringTier: .exceptional)
        let ordinary = AgentCombatProfile(role: .support, fieldTime: .offField,
                                          supplies: [.anomalyProficiency, .anomalyBuildup], scoringTier: .standard)
        let boss = BossMatchupProfile()
        let stronger = TeamScoringEngine(overrides: .init(agents: [yuzuha: better]))
        let weaker = TeamScoringEngine(overrides: .init(agents: [yuzuha: ordinary]))
        let unused = stronger.score(team, against: boss)
        #expect(unused == weaker.score(team, against: boss))
        #expect(!unused.reasons.contains { $0.supplier == yuzuha })

        let anomaly = [miyabi, lycaon, yuzuha]
        let used = stronger.score(anomaly, against: boss)
        #expect(used.score > weaker.score(anomaly, against: boss).score)
        #expect(used.reasons.contains { $0.kind == .synergy && $0.supplier == yuzuha && $0.consumer == miyabi })
    }

    @Test func strictAndLenientBothExplainAResistedCarryAndMissingParries() {
        let engine = TeamScoringEngine()
        let team = [ellen, lycaon, astra]
        let boss = BossMatchupProfile(resistances: [.ice], minimumDefensiveAssists: 3)
        let strict = engine.score(team, against: boss)
        let lenient = engine.score(team, against: boss, mode: .lenient)
        #expect(strict.legality == .disqualified)
        #expect(lenient.legality == .lenient)
        #expect(lenient.reasons.filter { $0.kind == .resistedCarry }.map(\.consumer) == [ellen])
        #expect(lenient.reasons.contains { $0.kind == .defensiveAssistShortfall && $0.points < 0 })
        #expect(lenient.score < engine.score(team, against: .init()).score)
    }

    @Test func stunnerlessIsGradedByCarrySpecialty() {
        let engine = TeamScoringEngine()
        let attack = engine.score([ellen, soukaku, astra], against: .init())
        let rupture = engine.score([AgentID(1371), AgentID(1451), AgentID(1421)], against: .init())
        let anomaly = engine.score([miyabi, soukaku, astra], against: .init())
        #expect(attack.reasons.first { $0.kind == .stunnerless }?.points == -11)
        #expect(rupture.reasons.first { $0.kind == .stunnerless }?.points == -5)
        #expect(!anomaly.reasons.contains { $0.kind == .stunnerless })
    }

    @Test func inactiveAdditionalAbilityIsReportedForTheAgentItBelongsTo() {
        let engine = TeamScoringEngine()
        let inactive = engine.score([ellen, astra, AgentID(1031)], against: .init())
        let active = engine.score([ellen, lycaon, astra], against: .init())
        #expect(inactive.legality == .disqualified)
        #expect(inactive.reasons.contains { $0.kind == .inactiveAdditionalAbility && $0.consumer == ellen })
        #expect(active.legality == .legal)
    }

    @Test func strongArchetypePreferenceCanOutweighElementButCannotWaiveResistance() {
        let engine = TeamScoringEngine()
        let team = [AgentID(1371), AgentID(1451), AgentID(1421)]
        let neutral = engine.score(team, against: .init(weaknesses: [.ice]))
        let favored = engine.score(team, against: .init(weaknesses: [.ice], shill: [.rupture: .stronglyFavors]))
        #expect(neutral.reasons.contains { $0.kind == .offElement })
        #expect(favored.reasons.contains { $0.kind == .offElement })
        #expect(favored.score - neutral.score > 12)
        let countered = engine.score(team, against: .init(shill: [.rupture: .stronglyOpposes]))
        #expect(countered.legality == .disqualified)
        #expect(countered.reasons.contains { $0.kind == .antiArchetype })
    }

    @Test func conditionalSuppliesNeedAnActiveAbilityAndFreezeNeedsABossWindow() {
        let engine = TeamScoringEngine(overrides: .init(agents: [
            soukaku: .init(role: .support, fieldTime: .offField, join: [.specialty(.stun)],
                           supplies: [.freeze], joinedSupplies: [.crit]),
        ]))
        let inactive = engine.score([miyabi, astra, soukaku], against: .init(freezable: true), mode: .lenient)
        let active = engine.score([miyabi, lycaon, soukaku], against: .init(freezable: true))
        let immune = engine.score([miyabi, lycaon, soukaku], against: .init())
        let cases: [(TeamScoreBreakdown, [CombatEffect])] = [
            (inactive, [.freeze]), (active, [.crit, .freeze]), (immune, [.crit]),
        ]
        for (result, expected) in cases {
            let reason = result.reasons.first { $0.kind == .synergy && $0.supplier == soukaku }
            #expect(reason?.effects == expected)
            #expect(result.score == result.reasons.reduce(0) { $0 + $1.points })
        }
    }

    @Test func aTeammatesMatchingSupplyOffsetsBossDazeAndBuildupSlowdowns() {
        let engine = TeamScoringEngine()
        let boss = BossMatchupProfile(debuffs: [.dazeSlowdown, .buildupSlowdown])
        let stunner = engine.score([ellen, lycaon, soukaku], against: boss)
        let noStunner = engine.score([ellen, astra, soukaku], against: boss)
        let buildup = engine.score([miyabi, soukaku, yuzuha], against: boss)
        let noBuildup = engine.score([miyabi, soukaku, astra], against: boss)
        #expect(stunner.reasons.filter { $0.kind == .bossDebuffMitigated }.map(\.points) == [0])
        #expect(noStunner.reasons.filter { $0.kind == .bossDebuff }.map(\.points) == [-8])
        #expect(buildup.reasons.filter { $0.kind == .bossDebuffMitigated }.map(\.points) == [0])
        #expect(noBuildup.reasons.filter { $0.kind == .bossDebuff }.map(\.points) == [-9])
    }

    @Test func sustainedFieldTimeAndSupportlessWaiversReflectActualTeamStructure() {
        let engine = TeamScoringEngine()
        let three = engine.score([ellen, miyabi, AgentID(1261)], against: .init(), mode: .lenient)
        #expect(three.legality == .lenient)
        #expect(three.reasons.contains { $0.kind == .threeCarries })
        #expect(three.reasons.filter { $0.kind == .fieldTimeCompetition }.map(\.points) == [-16])
        let doubleStun = engine.score([AgentID(1291), lycaon, AgentID(1161)], against: .init())
        #expect(doubleStun.legality == .legal)
        #expect(!doubleStun.reasons.contains { $0.kind == .supportless })
        let pair = engine.score([miyabi, AgentID(1221), lycaon], against: .init())
        #expect(pair.legality == .legal)
        #expect(!pair.reasons.contains { $0.kind == .supportless })
    }

    @Test func polarityDisorderAllowsTwoElectricAgentsToInteract() {
        let engine = TeamScoringEngine()
        let yanagi = AgentID(1221)
        let grace = AgentID(1181)
        let score = engine.score([yanagi, grace, AgentID(1211)], against: .init(openings: [.disorders]))
        #expect(score.legality == .legal)
        #expect(score.reasons.contains { $0.supplier == grace && $0.consumer == yanagi && $0.effects.contains(.disorder) })
        #expect(score.reasons.contains { $0.kind == .bossOpening && $0.points > 0 })
    }
}
