import Testing
@testable import StationCore

struct SquadScoringAuditTests {
    private let scorer = TeamScoringEngine()

    private func score(_ team: [Int], _ boss: BossMatchupProfile) -> TeamScoreBreakdown {
        scorer.score(team.map(AgentID.init(_:)), against: boss)
    }

    private func boss(_ name: String) throws -> BossMatchupProfile { try #require(scorer.boss(named: name)) }

    private func stage(_ name: String, weak: [Attribute] = [], resist: [Attribute] = [],
                       suggests specialty: Specialty? = nil) -> DeadlyAssaultStageBrief {
        .init(mode: .trial, bossName: name, enemyLevel: 70, weaknesses: weak, resistances: resist,
              suggestedSpecialty: specialty, stageMechanic: .init(paragraphs: []),
              performanceRule: .init(paragraphs: []), targetScores: [])
    }

    @Test func equallyStrongCarriesLetTheSupportedOneLead() {
        // Robin's DEF and shields build Sunbringer. Ye Shunguang has no Ether Veil or stunner here, only a lower AgentID.
        let team = score([1431, 1601, 1661], .init())
        #expect(team.legality == .legal)
        #expect(team.primaryCarry == AgentID(1601), "\(team.score)")
        #expect(!team.reasons.contains { $0.kind == .missingEnabler || $0.kind == .stunnerless })
    }

    @Test func aSlightlyStrongerCarryTheTeamCannotSupportDoesNotLead() throws {
        // The Thrall favors Attack and opposes Anomaly, and Dialyn opens stun windows Billy uses and Piper cannot.
        let team = score([1081, 1281, 1481], try boss("Ye Shiyuan the Thrall"))
        #expect(team.legality == .legal)
        #expect(team.primaryCarry == AgentID(1081), "\(team.score)")
        #expect(team.grade == .good)
        #expect(team.score == team.reasons.map(\.points).reduce(0, +))
    }

    @Test func aResistedCarryNeverLeadsWhileAnotherCarryCanHitTheBoss() throws {
        for boss in scorer.bosses.values.map(\.profile) where !boss.resistances.isEmpty {
            for team in [[1091, 1431, 1411], [1321, 1371, 1311], [1191, 1241, 1031], [1261, 1561, 1581]] {
                let result = score(team, boss)
                let carries = team.map(AgentID.init(_:)).filter { TeamCombatCatalog.bundled.agents[$0]?.role == .carry }
                let resisted = Set(carries.filter { id in PublicCatalog.bundled.agent(id).map { boss.resistances.contains($0.attribute) } == true })
                guard let lead = result.primaryCarry, resisted.count < carries.count else { continue }
                #expect(!resisted.contains(lead), "\(team) against \(boss.resistances)")
            }
        }
    }

    @Test func velinaWithNoVortexPartnerTopsOutAtGreat() throws {
        // Roxy shares Velina's Wind, so her Additional Ability is active with no second Anomaly to trigger Vortex.
        let velina = AgentID(1561)
        let team = score([1561, 1611, 1621], try boss("Integrated - Phaethon of the Scorched Horizon"))
        #expect(team.legality == .legal && team.primaryCarry == AgentID(1611))
        let credit = try #require(team.reasons.first { $0.kind == .secondaryCarry && $0.consumer == velina })
        #expect(credit.points == 6)
        #expect(credit.text.contains("Vortex") && !credit.text.contains("Disorder"))
        #expect(team.grade == .great, "\(team.score)")
    }

    @Test(arguments: [(1171, "Disorder"), (1561, "Vortex"), (1581, "Refringe")])
    func aLoneAnomalyPartnerNamesTheReactionItIsMissing(partner: Int, reaction: String) throws {
        // Ye Shunguang leads and Sunna supports, so the partner is the only Anomaly agent.
        let team = score([1431, 1491, partner], .init())
        let credit = try #require(team.reasons.first { $0.kind == .secondaryCarry && $0.consumer == AgentID(partner) })
        #expect(credit.points == 6)
        #expect(credit.text.contains("trigger \(reaction) with"), "\(credit.text)")
    }

    @Test(arguments: [
        ([1171, 1411, 1641], "Etheric Other - Truvia", 1171),   // Burnice and Phoenix are both Fire.
        ([1331, 1411, 1501], "Discordant Solo - Vesper", 1331), // Vivian and Aria are both Ether.
    ])
    func twoAnomaliesOfOneElementCannotDisorderEachOther(team: [Int], bossName: String, partner: Int) throws {
        let result = score(team, try boss(bossName))
        #expect(result.legality == .legal)
        #expect(!result.reasons.contains { $0.effects.contains(.disorder) })
        let credit = try #require(result.reasons.first { $0.kind == .secondaryCarry && $0.consumer == AgentID(partner) })
        #expect(credit.points == 6, "\(credit.text)")
        #expect(result.grade == .great, "\(result.score)")
    }

    @Test func anomalyPairsThatCanReactKeepFullCredit() throws {
        let truvia = try boss("Etheric Other - Truvia")
        let mixed = score([1331, 1411, 1641], truvia)
        #expect(mixed.reasons.contains { $0.effects.contains(.disorder) } && mixed.grade == .excellent)
        #expect(mixed.score > score([1171, 1411, 1641], truvia).score)

        // Alice triggers Disorder with her own element, so Piper still counts as her partner.
        let physical = score([1281, 1401, 1411], try boss("Miasmic Fiend - Unfathomable"))
        let piper = try #require(physical.reasons.first { $0.kind == .secondaryCarry && $0.consumer == AgentID(1281) })
        #expect(piper.points == 11 && physical.grade == .excellent)

        // Kafka's kit is unpublished and lists no reaction, so there is none to miss.
        let kafka = try #require(score([1431, 1491, 1651], .init()).reasons.first { $0.kind == .secondaryCarry })
        #expect(kafka.points == 9 && kafka.text == "Kafka adds secondary damage.")

        // A third Anomaly agent of another element gives a same-element pair something to react with.
        let trio = score([1171, 1641, 1581], truvia)
        #expect(trio.reasons.filter { $0.kind == .secondaryCarry }.allSatisfy { $0.points > 6 })
    }

    @Test func aStageWithNoRecordedAffinitiesKeepsTheBossesKnownOnes() throws {
        let known = try boss("Sacrifice - Bringer")
        #expect(scorer.boss(for: stage("Sacrifice - Bringer")) == known)
        // A stage that records any affinity still replaces the stored set in full.
        let live = scorer.boss(for: stage("Sacrifice - Bringer", weak: [.fire]))
        #expect(live.weaknesses == [.fire] && live.resistances.isEmpty)
    }

    @Test func aShiyuHalfWithNoRecordedAffinitiesKeepsItsBossesKnownOnes() throws {
        func half(_ enemy: String) -> ShiyuHalfBrief {
            .init(enemyNames: [enemy], enemyLevel: 70, recommendedAttributes: [], weaknesses: [], resistances: [])
        }
        let frontier = ShiyuFrontierStage(number: 7, firstHalf: half("Infernal Revenant"), secondHalf: half("Training Trial"),
                                          targetSRankCondition: nil)
        let cycle = ShiyuCycleBrief(cycleId: "current", startsAt: .distantPast, endsAt: .distantFuture, buff: nil,
                                    stages: [frontier], savedAt: nil)
        // The Revenant is weak to Sigrid's Ice and resists Ye Shunguang's Physical.
        let sigrid = AgentID(1591), ye = AgentID(1431)
        let owned = [sigrid, ye] + [1141, 1131, 1341, 1481].map(AgentID.init(_:))
        let scan = try EndgameTeamAllocator(scorer: scorer).scan(shiyu: cycle, frontier: 7, roster: .owning(owned))
        let teams = try #require(scan.options.first?.teams)
        #expect(teams[0].agents.contains(sigrid) && !teams[0].agents.contains(ye), "\(teams.map(\.agents))")
        #expect(teams[1].agents.contains(ye))
    }

    @Test func aLiveSuggestedSpecialtyOverridesAStoredDisadvantage() throws {
        #expect(try boss("Miasma Priest").shill[.anomaly] == .opposes)
        let live = scorer.boss(for: stage("Miasma Priest", weak: [.ether], resist: [.ice], suggests: .anomaly))
        #expect(live.shill[.anomaly] == .favors)
        #expect(live.shill[.rupture] == .stronglyFavors)
        // The suggestion never lowers a stronger stored rating.
        let vesper = scorer.boss(for: stage("Discordant Solo - Vesper", weak: [.ether], suggests: .anomaly))
        #expect(vesper.shill[.anomaly] == .stronglyFavors)
    }
}

extension AgentRoster {
    static func owning(_ ids: [AgentID]) -> AgentRoster {
        var roster = AgentRoster()
        roster.recordAgents(ids.map {
            HoYoLABAgentSummary(id: $0, name: "", level: 60, mindscape: 0, rarity: nil, attribute: nil, specialty: nil)
        }, readAt: .distantPast)
        return roster
    }
}
