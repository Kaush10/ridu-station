import Testing
@testable import StationCore

struct AssaultRotationTests {
    private let engine = TeamScoringEngine()
    private let names = ["Newborn Chain", "Scorched Horizon", "Blasphemer"]
    private let modern = [1601, 1661, 1101, 1261, 1581, 1561, 1481, 1371, 1451, 1091, 1331, 1411, 1311, 1321, 1391, 1441]

    private func ids(_ values: [Int]) -> Set<AgentID> { Set(values.map(AgentID.init(_:))) }

    @Test func bundledCombatCoversEveryCatalogIdentity() {
        let catalog = PublicCatalog.bundled
        let combat = TeamCombatCatalog.bundled
        let profiled = combat.agents.filter { $0.value.role != .unknown && $0.value.fieldTime != .unknown }
        #expect(Set(catalog.agents.map(\.id)).subtracting(profiled.keys).isEmpty)
        for boss in catalog.endgame.bosses {
            #expect(combat.bosses[boss.name]?.weaknesses == Set(boss.weaknesses), "\(boss.name)")
            #expect(boss.shortName?.isEmpty == false, "\(boss.name)")
        }
    }

    private func encounters() throws -> [EndgameTeamAllocator.Encounter] {
        try names.map { name in .init(id: name, profile: try #require(engine.boss(named: name))) }
    }

    @Test func rankedRotationUsesOwnedModernCores() throws {
        let rooms = try encounters()
        let result = try EndgameTeamAllocator().allocate(roster: ids(modern), encounters: rooms, limit: 10)
        #expect(result.source == .strict)
        let options = result.options.map { $0.teams.map { Set($0.agents) } }
        let ranked = try #require(options.first)
        #expect(ids([1601, 1661]).isSubset(of: ranked[0]))
        #expect(ranked[1] == ids([1091, 1331, 1411]))
        #expect(ranked[2] == ids([1261, 1561, 1581]))
        #expect(options.prefix(3).contains { ids([1561, 1581]).isSubset(of: $0[1]) })
    }

    @Test func allocatorUsesSuppliedRotationAffinitiesForAllThreeCores() throws {
        let rooms = try encounters()
        let live = [
            EndgameTeamAllocator.Encounter(id: names[0], profile: rooms[0].profile.forRotation(
                weaknesses: [.fire], resistances: [.ice], suggestedSpecialty: .armorer)),
            EndgameTeamAllocator.Encounter(id: names[1], profile: rooms[1].profile.forRotation(
                weaknesses: [.wind], resistances: [], suggestedSpecialty: .anomaly)),
            EndgameTeamAllocator.Encounter(id: names[2], profile: rooms[2].profile.forRotation(
                weaknesses: [.ether], resistances: [.ice], suggestedSpecialty: .rupture)),
        ]
        let result = try EndgameTeamAllocator().allocate(roster: ids(modern), encounters: live)
        #expect(result.options.contains { option in
            let teams = option.teams.map { Set($0.agents) }
            return ids([1601, 1661]).isSubset(of: teams[0]) && teams[1] == ids([1561, 1581, 1261])
                && teams[2] == ids([1371, 1451, 1481])
        }, "\(result.options.map { $0.teams.map(\.agents) })")
    }

    @Test func matchingTrialStagesReservesNamedRoomsBeforeFillingMaskedOrUnresolvedSlots() throws {
        func stage(_ name: String, _ weakness: Attribute) -> DeadlyAssaultStageBrief {
            .init(mode: .trial, bossName: name, enemyLevel: 70, weaknesses: [weakness], resistances: [],
                  suggestedSpecialty: nil, stageMechanic: .init(paragraphs: []),
                  performanceRule: .init(paragraphs: []), targetScores: [])
        }
        let stages = [stage("Newborn Chain - Nameless Kelim", .fire), stage("Scorched Horizon", .wind),
                      stage("Etheric Other - Truvia", .fire)]
        let cycle = DeadlyAssaultCycleBrief(cycleId: "trial", startsAt: .distantPast, endsAt: .distantFuture,
                                           artworkURL: nil, selectableBuffs: [], stages: stages, savedAt: nil)
        let matches = cycle.matchingStages([("???", []), ("Untranslated", [.wind]), ("Blasphemer", [])],
                                           mode: .trial, catalog: PublicCatalog.bundled.endgame)
        #expect(matches.compactMap { $0 } == stages)
        #expect(engine.boss(for: try #require(matches[0])).openings.contains(.parries))
        let alias = cycle.matchingStages([("Newborn Chain - ???", [])], mode: .trial, catalog: PublicCatalog.bundled.endgame)
        #expect(alias.first == stages.first)
    }

    @Test func windOnlyRotationPrefersWindDamageWhileStrongIceStillClears() throws {
        let profile = try #require(engine.boss(named: "Scorched Horizon"))
        let boss = profile.forRotation(weaknesses: [.wind], resistances: [], suggestedSpecialty: .anomaly)
        let classic = engine.score(ids([1091, 1331, 1411]).sorted(), against: boss)
        let aligned = engine.score(ids([1561, 1581, 1261]).sorted(), against: boss)
        #expect(classic.grade == .excellent)
        #expect(classic.reasons.contains { $0.kind == .offElement })
        #expect(aligned.legality == .legal)
        #expect(aligned.score > classic.score)
    }

    @Test func lumifluxDamageFollowsDeploymentOrderAndAllocatorPreservesItsChoice() throws {
        let boss = BossMatchupProfile(weaknesses: [.wind], resistances: [.physical])
        let remielle = AgentID(1581), physicalDriver = AgentID(1261), velina = AgentID(1561)
        let resisted = engine.score([remielle, physicalDriver, velina], against: boss)
        let aligned = engine.score([remielle, velina, physicalDriver], against: boss)
        #expect(resisted.reasons.contains { $0.consumer == remielle && $0.kind == .resistedCarry })
        #expect(!aligned.reasons.contains { $0.consumer == remielle && $0.kind == .resistedCarry })
        #expect(aligned.score > resisted.score)
        let allocation = try EndgameTeamAllocator().allocate(roster: [remielle, physicalDriver, velina],
                                                            encounters: [.init(id: "wind", profile: boss)])
        let team = try #require(allocation.options.first?.teams.first)
        #expect(team.breakdown == engine.score(team.agents, against: boss))
        #expect(team.breakdown.score == aligned.score)
        let corpus = TeamScoreDelta.Matchup(boss: "Wind trial", teams: [[remielle, physicalDriver, velina], [remielle, velina, physicalDriver]])
        let deltas = TeamScoreDelta.compare([corpus], before: engine, after: .init(overrides: .init(bosses: ["Wind trial": boss])))
        #expect(Set(deltas.compactMap { $0.after?.breakdown.score }) == [resisted.score, aligned.score])
    }

    @Test func classicRosterStillFieldsThreeLegalTeams() throws {
        let rooms = try encounters()
        let owned = ids(modern.filter { $0 < 1551 })
        let result = try EndgameTeamAllocator().allocate(roster: owned, encounters: rooms)
        let teams = try #require(result.options.first?.teams)
        #expect(result.source == .strict)
        #expect(Set(teams.flatMap(\.agents)).count == 9)
        #expect(teams.allSatisfy { $0.breakdown.legality == .legal && Set($0.agents).isSubset(of: owned) })
    }

    @Test func matchedCarriesOutrankManatoWithTheSameTeammates() throws {
        let fire = try #require(engine.boss(named: "Newborn Chain"))
        let rupture = BossMatchupProfile(weaknesses: [.ether], shill: [.rupture: .favors])
        func score(_ team: [Int], _ boss: BossMatchupProfile) -> TeamScoreBreakdown {
            engine.score(team.map(AgentID.init(_:)), against: boss)
        }
        #expect(score([1601, 1661, 1101], fire).score > score([1441, 1661, 1101], fire).score)
        #expect(score([1371, 1451, 1481], rupture).score > score([1441, 1451, 1481], rupture).score)
    }

    @Test func roxyBuffsWindDamageAndArmorerLaceration() throws {
        let boss = BossMatchupProfile(weaknesses: [.wind, .electric])
        let roxy = AgentID(1621), velina = AgentID(1561), claret = AgentID(1611)
        let reasons = engine.score([roxy, velina, claret], against: boss).reasons
        #expect(reasons.contains { $0.supplier == roxy && $0.consumer == claret && $0.effects.contains(.laceration) })
        #expect(reasons.contains { $0.supplier == roxy && $0.consumer == velina && $0.effects.contains(.windDamage) })
    }

    @Test func liveAssaultUpdatesTheAdvisorsExistingBossIncludingResistance() throws {
        let owned = ids([1601, 1661])
        let candidates = ids([1101])
        let normal = try #require(RosterPullAdvisor().recommendations(for: owned, candidates: candidates).first)
        #expect(normal.openedMatchups.contains("Newborn Chain - Nameless Kelim"))
        let stage = DeadlyAssaultStageBrief(mode: .trial, bossName: "Newborn Chain", enemyLevel: 70,
                                          weaknesses: [.ether], resistances: [.fire], suggestedSpecialty: nil,
                                          stageMechanic: .init(paragraphs: []), performanceRule: .init(paragraphs: []), targetScores: [])
        let cycle = DeadlyAssaultCycleBrief(cycleId: "trial", startsAt: .distantPast, endsAt: .distantFuture,
                                           artworkURL: nil, selectableBuffs: [], stages: [stage], savedAt: nil)
        let live = try #require(RosterPullAdvisor(currentAssault: cycle).recommendations(for: owned, candidates: candidates).first)
        #expect(Set(normal.openedMatchups).subtracting(live.openedMatchups) == ["Newborn Chain - Nameless Kelim"])
        #expect(!live.openedMatchups.contains(stage.bossName))
    }

    @Test func thinRosterUsesAllAgentsAndRobinOpensARealArmorerTeam() throws {
        let owned = ids([1601, 1101])
        let result = try EndgameTeamAllocator().allocate(roster: owned, encounters: try encounters())
        #expect(result.source == .greedyFallback)
        #expect(result.options.first?.teams.flatMap(\.agents).sorted() == owned.sorted())
        let pick = try #require(RosterPullAdvisor().recommendations(for: owned, candidates: ids([1661])).first)
        #expect(pick.hasCombatProfile)
        #expect(pick.openedMatchups.contains("Newborn Chain - Nameless Kelim"))
    }
}
