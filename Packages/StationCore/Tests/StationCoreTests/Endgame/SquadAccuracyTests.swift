import Foundation
import Testing
@testable import StationCore

struct SquadAccuracyTests {
    private let scorer = TeamScoringEngine()

    private func team(_ ids: Int...) -> [AgentID] { ids.map(AgentID.init(_:)) }

    private var modern: [AgentID] {
        team(1601, 1661, 1101, 1261, 1581, 1561, 1481, 1371, 1451, 1091, 1331, 1411, 1311, 1321, 1391, 1441)
    }

    private var legacy: [AgentID] {
        team(1191, 1141, 1131, 1241, 1251, 1031, 1321, 1161, 1311, 1261, 1271, 1171, 1111, 1011, 1151,
             1051, 1361, 1371, 1381, 1451, 1481)
    }

    private var aRanks: [AgentID] {
        team(1011, 1031, 1061, 1081, 1111, 1121, 1131, 1151, 1271, 1281, 1351, 1421, 1441)
    }

    @Test func activatedElementalBonusesReachMatchingDamageDealers() {
        let nicole = AgentID(1031), lighter = AgentID(1161)
        let cases: [([AgentID], AgentID, AgentID, CombatEffect)] = [
            (team(1031, 1501, 1411), nicole, AgentID(1501), .etherDamage),
            (team(1161, 1171, 1281), lighter, AgentID(1171), .fireDamage),
            (team(1161, 1301, 1321), lighter, AgentID(1301), .fireDamage),
        ]
        for (squad, supplier, consumer, effect) in cases {
            let score = scorer.score(squad, against: .init())
            #expect(score.legality == .legal)
            let supplied = score.reasons.filter { $0.supplier == supplier && $0.consumer == consumer }.flatMap(\.effects)
            #expect(supplied.contains(effect), "supplier \(supplier), consumer \(consumer)")
        }
    }

    @Test func resistedPrimaryCannotEarnExcellentInFallback() throws {
        let cases = [
            ("Discordant Solo - Vesper", team(1091, 1581, 1411), AgentID(1091), TeamScoreBreakdown.Grade.good),
            ("Sacrifice - Bringer", team(1401, 1581, 1171), AgentID(1401), .great),
        ]
        for (boss, squad, carry, grade) in cases {
            let profile = try #require(scorer.boss(named: boss))
            let room = EndgameTeamAllocator.Encounter(id: boss, profile: profile)
            let result = try EndgameTeamAllocator(scorer: scorer).allocate(roster: Set(squad), encounters: [room])
            let team = try #require(result.options.first?.teams.first)
            let score = team.breakdown
            #expect(result.source == .greedyFallback)
            #expect(score.primaryCarry == carry)
            #expect(score.reasons.contains { $0.kind == .resistedCarry && $0.consumer == carry })
            #expect(score.grade == grade, "\(boss): \(score.score) points")
            #expect(score.score == score.reasons.map(\.points).reduce(0, +))
            #expect(score == scorer.score(team.agents, against: profile, mode: .lenient))
        }
    }

    @Test func aResistedSecondaryStillAllowsAnExcellentOnElementPrimary() throws {
        let boss = try #require(scorer.boss(named: "Scorched Horizon"))
        let score = scorer.score(team(1581, 1561, 1261), against: boss)
        #expect(score.primaryCarry == AgentID(1561))
        #expect(score.legality == .legal && score.grade == .excellent)
        #expect(score.reasons.filter { $0.kind == .resistedCarry }.map(\.consumer) == [AgentID(1261)])
    }

    @Test func armorerAndRuptureUseTheirOwnScalingAndStunPartners() {
        let sunbringer = AgentID(1601), robin = AgentID(1661)
        let yixuan = AgentID(1371), lucia = AgentID(1451)
        let sharp = scorer.score(team(1601, 1661, 1621), against: .init(weaknesses: [.fire]))
        let sheer = scorer.score(team(1371, 1451, 1481), against: .init(weaknesses: [.ether]))
        #expect(sharp.legality == .legal && sharp.archetype == .armorer)
        #expect(sheer.legality == .legal && sheer.archetype == .rupture)
        #expect(sharp.reasons.contains { $0.supplier == robin && $0.consumer == sunbringer && $0.effects.contains(.defense) })
        #expect(sharp.reasons.contains { $0.consumer == sunbringer && $0.effects.contains(.laceration) })
        #expect(sheer.reasons.contains { $0.supplier == lucia && $0.consumer == yixuan && $0.effects.contains(.sheerForce) })

        let stunWindow = BossMatchupProfile(weaknesses: [.ether], openings: [.stunWindows])
        let balanced = scorer.score(team(1241, 1251, 1031), against: stunWindow)
        let doubleSupport = scorer.score(team(1241, 1311, 1031), against: stunWindow)
        #expect(balanced.legality == .legal && doubleSupport.legality == .legal)
        #expect(balanced.score > doubleSupport.score)
        #expect(balanced.reasons.contains { $0.kind == .bossOpening })
        #expect(doubleSupport.reasons.contains { $0.kind == .stunnerless })
    }

    // Version 3.4 Phase I trial order: https://zenless.hoyoverse.com/en-us/news/167559
    private var phaseOne: DeadlyAssaultCycleBrief {
        func stage(_ name: String, _ weak: [Attribute], _ resist: [Attribute], _ specialty: Specialty) -> DeadlyAssaultStageBrief {
            .init(mode: .trial, bossName: name, enemyLevel: 70, weaknesses: weak, resistances: resist,
                  suggestedSpecialty: specialty, stageMechanic: .init(paragraphs: []),
                  performanceRule: .init(paragraphs: []), targetScores: [])
        }
        let stages = [stage("Newborn Chain - ???", [.fire], [.ice], .armorer),
                      stage("Phaethon of the Scorched Horizon", [.wind], [.physical], .anomaly),
                      stage("Etheric Other - Truvia", [.fire], [.ice], .anomaly)]
        return .init(cycleId: "2026-12-02", startsAt: .distantPast, endsAt: .distantFuture,
                     artworkURL: nil, selectableBuffs: [], stages: stages, savedAt: nil)
    }

    @Test func maskedTrialAssignsThreeOwnedCoresAndKeepsTheBorrowedElementInOrder() throws {
        let cards: [(String, [Attribute])] = [("???", []), ("Scorched Horizon", []), ("Blasphemer", [])]
        let matches = phaseOne.matchingStages(cards, mode: .trial, catalog: PublicCatalog.bundled.endgame)
        #expect(matches.compactMap { $0 } == phaseOne.stages)
        let rooms = try zip(cards, matches).map { card, match in
            EndgameTeamAllocator.Encounter(id: card.0, profile: scorer.boss(for: try #require(match)))
        }
        let best = try checkedAllocation(modern, rooms).teams
        #expect(best.map(\.breakdown.grade) == [.excellent, .excellent, .excellent])
        try #require(best.count == 3)
        #expect(best[0].breakdown.archetype == .armorer)
        #expect(Set(team(1601, 1661)).isSubset(of: Set(best[0].agents)))
        let wind = best[1]
        #expect(wind.breakdown.primaryCarry == AgentID(1561))
        #expect(wind.breakdown.reasons.contains { $0.supplier == AgentID(1581) && $0.effects.contains(.refringe) && $0.consumer == nil })
        #expect(wind.breakdown.reasons.contains { $0.kind == .bossOpening && $0.text.contains("Vortex") })
        #expect(!wind.breakdown.reasons.contains { $0.consumer == AgentID(1581) && $0.kind == .resistedCarry })
        #expect(best[2].breakdown.primaryCarry == AgentID(1371))
        #expect(best[2].breakdown.reasons.contains { $0.kind == .offElement })
    }

    @Test(arguments: [
        ["Newborn Chain - ???", "Ye Shiyuan the Thrall", "Girtablullu"],
        ["Kusarikku", "Autonomous Assault Unit - Typhon Destroyer", "Etheric Other - Truvia"],
    ])
    func fullRosterFieldsThreeExcellentTeamsInTheOtherPublished34Phases(_ lineup: [String]) throws {
        let owned = PublicCatalog.bundled.agents.map(\.id)
        let rooms = try lineup.map { name in
            EndgameTeamAllocator.Encounter(id: name, profile: try #require(scorer.boss(named: name)))
        }
        let best = try checkedAllocation(owned, rooms)
        #expect(best.teams.map(\.breakdown.grade) == [.excellent, .excellent, .excellent])
    }

    @Test func legacyRosterMatchesWeaknessesWhenTheStrongerCarryDoesNotFitBetter() throws {
        let rotations: [[(Attribute, Attribute)]] = [
            [(.fire, .ice), (.ice, .ether), (.ether, .fire)],
            [(.physical, .electric), (.electric, .physical), (.fire, .ice)],
        ]
        let expected: [[Attribute]] = [[.fire, .ice, .ether], [.ice, .electric, .ether]]
        for (rotation, elements) in zip(rotations, expected) {
            let rooms = rotation.map { weak, resist in
                EndgameTeamAllocator.Encounter(id: weak.rawValue, profile: .init(weaknesses: [weak], resistances: [resist]))
            }
            let best = try checkedAllocation(legacy, rooms)
            let selected = best.teams.compactMap { $0.breakdown.primaryCarry.flatMap { PublicCatalog.bundled.agent($0)?.attribute } }
            #expect(selected == elements)
        }
    }

    @Test func aRanksEarnOKAndWeakThenShareSevenAgentsAcrossThreeRooms() throws {
        let rooms = [
            EndgameTeamAllocator.Encounter(id: "Physical", profile: .init(weaknesses: [.physical], resistances: [.electric])),
            .init(id: "Electric", profile: .init(weaknesses: [.electric], resistances: [.physical])),
            .init(id: "Fire", profile: .init(weaknesses: [.fire], resistances: [.ice])),
        ]
        #expect(aRanks.allSatisfy { PublicCatalog.bundled.agent($0)?.rarity == .a })
        let full = try checkedAllocation(aRanks, rooms)
        #expect(full.teams.map(\.breakdown.grade) == [.ok, .weak, .ok])

        let thin = Array(aRanks.prefix(7))
        let fallback = try checkedAllocation(thin, rooms, source: .greedyFallback)
        #expect(fallback.teams.map { $0.agents.count }.sorted() == [2, 2, 3])
        #expect(Set(fallback.teams.flatMap(\.agents)) == Set(thin))
        for team in fallback.teams where team.agents.count < 3 {
            #expect(team.breakdown.legality == .lenient)
            #expect(team.breakdown.reasons.contains { $0.kind == .incompleteTeam })
        }
    }

    private func checkedAllocation(_ roster: [AgentID], _ rooms: [EndgameTeamAllocator.Encounter],
                                   source: EndgameTeamAllocator.Result.Source = .strict) throws -> EndgameTeamAllocator.Option {
        let result = try EndgameTeamAllocator(scorer: scorer).allocate(roster: Set(roster), encounters: rooms, limit: 4)
        #expect(result.source == source)
        let scores = result.options.map(\.score)
        #expect(scores == scores.sorted(by: >))
        for option in result.options {
            let agents = option.teams.flatMap(\.agents)
            #expect(Set(agents).isSubset(of: Set(roster)))
            #expect(agents.count == Set(agents).count)
            #expect(option.teams.map(\.encounterID) == rooms.map(\.id))
            #expect(option.score == option.teams.map(\.breakdown.score).reduce(0, +))
            for (squad, room) in zip(option.teams, rooms) {
                if source == .strict {
                    #expect(squad.agents.count == 3 && squad.breakdown.legality == .legal)
                }
                let score = scorer.score(squad.agents, against: room.profile, mode: source == .strict ? .strict : .lenient)
                #expect(squad.breakdown == score)
            }
        }
        return try #require(result.options.first)
    }

    @Test func starterPullOpensPhysicalResistanceAndDeepRosterGetsNoCreditForOverlap() throws {
        let starter = Set(team(1011, 1031, 1081))
        let candidates = Set(team(1241, 1061, 1101))
        let advisor = RosterPullAdvisor(scorer: scorer, currentAssault: phaseOne)
        let picks = advisor.recommendations(for: starter, candidates: candidates)
        let first = try #require(picks.first)
        #expect(first.agentID == AgentID(1241))
        #expect(first.lift == .opensMatchups)
        #expect(first.gapsFilled.contains(.carryAttribute(.ether)))
        #expect(first.openedMatchups.contains("Sacrifice - Bringer"))
        #expect(picks.last?.lift == .overlap)

        let allocator = EndgameTeamAllocator(scorer: scorer)
        for roster in [starter, Set(legacy), Set(modern)] {
            let options = advisor.recommendations(for: roster, candidates: candidates)
            #expect(Set(options.map(\.agentID)) == candidates.subtracting(roster))
            for stage in phaseOne.stages {
                let name = try #require(PublicCatalog.bundled.endgame.boss(named: stage.bossName)?.name)
                let room = EndgameTeamAllocator.Encounter(id: name, profile: scorer.boss(for: stage))
                func bestGrade(_ owned: Set<AgentID>) throws -> TeamScoreBreakdown.Grade? {
                    let result = try allocator.allocate(roster: owned, encounters: [room], limit: 1)
                    return result.source == .strict ? try #require(result.options.first?.teams.first?.breakdown.grade) : nil
                }
                let before = try bestGrade(roster)
                for pick in options {
                    let after = try bestGrade(roster.union([pick.agentID]))
                    #expect(pick.openedMatchups.contains(name) == (before == nil && after != nil))
                    #expect(pick.improvedMatchups.contains(name) == (before != nil && after != before))
                }
            }
        }
    }
}
