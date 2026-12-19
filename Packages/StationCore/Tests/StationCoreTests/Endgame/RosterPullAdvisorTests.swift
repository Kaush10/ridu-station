import Foundation
import Testing
@testable import StationCore

struct RosterPullAdvisorTests {
    private let fire = AgentID(1041)
    private let ice = AgentID(1091)
    private let support = AgentID(1151)
    private let spareSupport = AgentID(1311)
    private let stun = AgentID(1161)
    private let future = AgentID(9999)

    @Test func emptyRosterShowsCoverageWithoutPromisingAFullTeam() throws {
        let advisor = try advisor()
        let picks = advisor.recommendations(for: AgentRoster(), candidates: [fire, stun, support])
        #expect(picks.map(\.agentID) == [fire, support, stun])
        #expect(picks.map(\.lift) == [.fillsGap, .fillsGap, .fillsGap])
        #expect(picks[0].gapsFilled == [.carryAttribute(.fire), .archetype(.attack), .role(.carry)])
        #expect(picks[1].gapsFilled == [.role(.support)])
        #expect(picks[2].gapsFilled == [.role(.stunner)])
        #expect(picks[2].rationale == "Fills the open stunner role.")
        #expect(picks.allSatisfy { $0.openedMatchups.isEmpty && $0.improvedMatchups.isEmpty })
    }

    @Test func independentPullsOnlyGetCreditForTeamsWithOwnedPartners() throws {
        let advisor = try advisor()
        let one = advisor.recommendations(for: [support], candidates: [ice, stun])
        #expect(one.map(\.lift) == [.fillsGap, .fillsGap])
        let two = advisor.recommendations(for: [support, stun], candidates: [ice, spareSupport, support, AgentID(-1)])
        #expect(two.map(\.agentID) == [ice, spareSupport])
        #expect(two.map(\.lift) == [.opensMatchups, .overlap])
        #expect(two[0].openedMatchups.contains("Ice Trial"))
        #expect(!two[0].openedMatchups.contains("Miasma Priest"))
        #expect(two[1].gapsFilled.isEmpty)
    }

    @Test func accountRosterUsesSavedBuildsUntilTheOwnedListIsAvailable() throws {
        var roster = AgentRoster()
        roster.recordBuild(try GradingFixtures.build(1371), readAt: StoreFixtures.now)
        let advisor = RosterPullAdvisor()
        let candidates: Set<AgentID> = [AgentID(1371), support]
        #expect(advisor.recommendations(for: roster, candidates: candidates).map(\.agentID) == [support])
        let agent = try #require(PublicCatalog.bundled.agent(support))
        roster.recordAgents([.init(id: support, name: agent.name, level: 60, mindscape: 0, rarity: agent.rarity,
                                   attribute: agent.attribute, specialty: agent.specialty)], readAt: StoreFixtures.now)
        #expect(advisor.recommendations(for: roster, candidates: candidates).map(\.agentID) == [AgentID(1371)])
    }

    @Test func aUsefulStunnerRaisesTheBestGradeAheadOfOverlappingSupport() throws {
        let advisor = try advisor()
        let picks = advisor.recommendations(for: [fire, support, spareSupport], candidates: [stun, AgentID(1131)])
        #expect(picks.map(\.agentID) == [stun, AgentID(1131)])
        #expect(picks.map(\.lift) == [.improvesTeams, .overlap])
        #expect(picks[0].improvedMatchups.contains("Practice Trial"))
        #expect(picks[0].gapsFilled == [.role(.stunner)])
        #expect(picks[0].rationale.contains("Raises your best team grade"))
    }

    @Test func archivedShiyuAddsDistinctEnemiesAndUsesTheirNewestKnownAffinities() throws {
        let newest = shiyu(id: 2, affinities: [.ice: .weakness, .fire: .resistance])
        let older = shiyu(id: 1, affinities: [.fire: .weakness, .ice: .resistance])
        let roster: Set<AgentID> = [fire, support, stun]
        let catalog = try catalog()
        let scorer = TeamScoringEngine(catalog: catalog)
        let plain = RosterPullAdvisor(scorer: scorer).recommendations(for: roster, candidates: [ice])
        let advisor = RosterPullAdvisor(scorer: scorer, shiyuHistory: [older, newest, newest])
        let picks = advisor.recommendations(for: roster, candidates: [ice])
        #expect(plain[0].openedMatchups.contains("Ice Trial"))
        #expect(!plain[0].openedMatchups.contains("Frontier Guardian"))
        #expect(picks[0].openedMatchups == (plain[0].openedMatchups + ["Frontier Guardian"]).sorted())
        let reordered = RosterPullAdvisor(scorer: scorer, shiyuHistory: [newest, older])
        #expect(reordered.recommendations(for: roster, candidates: [ice]) == picks)
        #expect(try JSONDecoder().decode([PullRecommendation].self, from: JSONEncoder().encode(picks)) == picks)
    }

    @Test func otaProfilesAndCatalogAliasesUpdateTheSameMatchup() throws {
        let missing = try advisor().recommendations(for: [support, stun], candidates: [future])
        #expect(missing[0].hasCombatProfile == false)
        #expect(missing[0].gapsFilled.contains(.carryAttribute(Attribute(rawValue: "Lumiflux"))))
        #expect(missing[0].rationale.contains("need a combat profile"))
        #expect(missing[0].openedMatchups.isEmpty)

        let updated = try catalog(futureProfile: .init(role: .stunner, fieldTime: .quickSwap))
        let ready = try PublicCatalog.decode(CatalogJSON.encoder.encode(updated))
        let scorer = TeamScoringEngine(catalog: ready)
        #expect(scorer.boss(named: "Ice Trial")?.resistances == [.fire])
        #expect(scorer.boss(named: "Trial Alias") == scorer.boss(named: "Ice Trial"))
        let picks = RosterPullAdvisor(scorer: scorer).recommendations(for: [ice, support], candidates: [future])
        #expect(picks[0].hasCombatProfile)
        #expect(picks[0].gapsFilled == [.role(.stunner)])
        #expect(picks[0].openedMatchups.contains("Ice Trial"))
        #expect(!picks[0].openedMatchups.contains("Trial Alias"))
    }

    @Test func everyRosterSubsetMatchesAFullBeforeAndAfterAllocation() throws {
        let scorer = try TeamScoringEngine(catalog: catalog())
        let allocator = EndgameTeamAllocator(scorer: scorer)
        let advisor = RosterPullAdvisor(scorer: scorer)
        let ids = [fire, ice, support, stun, spareSupport]
        for name in ["Practice Trial", "Ice Trial", "Typhon Slugger"] {
            let room = EndgameTeamAllocator.Encounter(id: name, profile: try #require(scorer.boss(named: name)))
            var best: [Int: TeamScoreBreakdown.Grade] = [:]
            for mask in 0..<(1 << ids.count) {
                let owned = Set(ids.indices.filter { mask & (1 << $0) != 0 }.map { ids[$0] })
                let result = try allocator.allocate(roster: owned, encounters: [room], limit: 1)
                if result.source == .strict { best[mask] = result.options.first?.teams.first?.breakdown.grade }
            }
            for mask in 0..<(1 << ids.count) {
                let owned = Set(ids.indices.filter { mask & (1 << $0) != 0 }.map { ids[$0] })
                let picks = advisor.recommendations(for: owned, candidates: Set(ids))
                #expect(Set(picks.map(\.agentID)) == Set(ids).subtracting(owned))
                for pick in picks {
                    let index = try #require(ids.firstIndex(of: pick.agentID))
                    let before = best[mask]
                    let after = best[mask | (1 << index)]
                    #expect(pick.openedMatchups.contains(name) == (before == nil && after != nil))
                    #expect(pick.improvedMatchups.contains(name) == (before != nil && before != after))
                }
            }
        }
    }

    @Test func deepRosterOrderingIsIndependentOfCatalogAndCandidateOrder() throws {
        let base = PublicCatalog.bundled
        let owned = Set([1011, 1041, 1051, 1071, 1091, 1131, 1141, 1151, 1161, 1191, 1221, 1251,
                         1311, 1321, 1371, 1391, 1401, 1411, 1451, 1481].map(AgentID.init(_:)))
        let reversed = try PublicCatalog(generatedAt: base.generatedAt, agents: base.agents.reversed(),
                                         wEngines: [], bangboos: [], discSets: [], coming: [], codes: [],
                                         endgame: base.endgame, standardPool: base.standardPool, teamCombat: base.teamCombat)
        let picks = RosterPullAdvisor().recommendations(for: owned)
        let again = RosterPullAdvisor(scorer: .init(catalog: reversed)).recommendations(for: Set(owned.sorted().reversed()))
        #expect(picks == again)
        let limited = Set(base.agents.filter {
            $0.rarity == .s
                && !base.standardPool.agents.contains($0.id)
                && !TeamCombatCatalog.nonBannerAgents.contains($0.id)
        }.map(\.id))
        #expect(Set(picks.map(\.agentID)) == limited.subtracting(owned))
        let remaining: Set<AgentID> = [AgentID(1431), AgentID(1601), AgentID(1661)]
        let subset = RosterPullAdvisor().recommendations(for: owned.union([AgentID(-1)]), candidates: remaining)
        #expect(subset == picks.filter { remaining.contains($0.agentID) })
        #expect(RosterPullAdvisor().recommendations(for: Set(base.agents.map(\.id))).isEmpty)
    }

    private func advisor() throws -> RosterPullAdvisor {
        try RosterPullAdvisor(scorer: TeamScoringEngine(catalog: catalog()))
    }

    private func catalog(futureProfile: AgentCombatProfile? = nil) throws -> PublicCatalog {
        let helper = AgentCombatProfile(role: .support, fieldTime: .offField, supplies: [.damage], scoringTier: .standard)
        var profiles: [AgentID: AgentCombatProfile] = [
            fire: .init(role: .carry, archetype: .attack, fieldTime: .onField, needs: [.damage, .stunWindow, .daze], scoringTier: .standard),
            ice: .init(role: .carry, archetype: .anomaly, fieldTime: .onField, needs: [.damage], scoringTier: .standard),
            support: helper, spareSupport: helper, AgentID(1131): helper,
            stun: .init(role: .stunner, fieldTime: .quickSwap, supplies: [.stunWindow, .daze], scoringTier: .standard),
        ]
        profiles[future] = futureProfile
        let endgame = CatalogEndgame(bosses: [.init(name: "Ice Trial", weaknesses: [.ice], aliases: ["Trial Alias"])],
                                     assaultLineups: [], shiyuWindows: [])
        let combat = TeamCombatCatalog(agents: profiles, bosses: ["Practice Trial": .init(),
                                                                  "Trial Alias": .init(weaknesses: [.ice], resistances: [.fire])])
        let ids = Set(profiles.keys)
        let art = URL(string: "https://example.test/agent.png")!
        let upcoming = CatalogAgent(id: future, name: "Upcoming", fullName: "Upcoming", pronoun: nil, rarity: .s, specialty: .anomaly,
                                    attribute: .lumiflux, subAttribute: nil, faction: nil, portrait: art, circleIcon: art)
        let agents = PublicCatalog.bundled.agents.filter { ids.contains($0.id) } + [upcoming]
        return try PublicCatalog(generatedAt: StoreFixtures.now, agents: agents,
                                 wEngines: [], bangboos: [], discSets: [], coming: [], codes: [], endgame: endgame, teamCombat: combat)
    }

    private func shiyu(id: Int, affinities: [Attribute: ElementalAffinity]) -> ShiyuCycle {
        let monster = ShiyuCycle.Monster(id: 1, name: "Frontier Guardian", level: 70, affinities: affinities)
        let node = ShiyuCycle.PreClearNode(layerID: 1, maxScore: nil, buffs: [], monsters: [monster, monster])
        let frontier = ShiyuCycle.Frontier(number: 7, isCritical: true, rating: nil, clearedAt: nil, nodes: [], preClearNodes: [node])
        let opens = Date(timeIntervalSinceReferenceDate: Double(id))
        return ShiyuCycle(id: id, opens: opens, closes: opens.addingTimeInterval(1), outcome: .notAttempted, frontiers: [frontier])
    }
}
