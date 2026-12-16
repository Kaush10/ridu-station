import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct PullAdvisorBoardTests {
    private let fire = AgentID(1041)
    private let ice = AgentID(1091)
    private let support = AgentID(1151)
    private let spareSupport = AgentID(1311)
    private let helper = AgentID(1131)
    private let stun = AgentID(1161)
    private let remielleID = AgentID(1581)

    @Test func guestAndEmptyRostersPromptInsteadOfRecommending() throws {
        let catalog = try catalog()
        let guest = PullAdvisorContext(catalog: catalog, roster: nil)
        let empty = PullAdvisorContext(catalog: catalog, roster: AgentRoster())
        let linked = try PullAdvisorContext(catalog: catalog, roster: roster([support]))
        #expect(PullAdvisorBoard(context: guest) == .guest)
        #expect(PullAdvisorBoard(context: empty) == .noAgents)
        #expect([guest, empty, linked].map(PullAdvisorBoard.prompt) == [.guest, .noAgents, nil])
    }

    @Test func aShowcaseAloneCannotIdentifyUnownedAgents() async throws {
        let station = try await openScene(.agentsEnkaOnly)
        await station.refreshShowcase()
        let inputs = station.inputs
        let roster = try #require(inputs.roster)
        #expect(!roster.builtAgents.isEmpty && roster.agents == nil)
        let context = PullAdvisorContext(catalog: inputs.catalog, roster: roster)
        #expect(PullAdvisorBoard.prompt(for: context) == .noAgents)
        #expect(PullAdvisorBoard(context: context) == .noAgents)
    }

    @Test func candidatesGroupByLiftInImpactOrder() throws {
        let advice = try advice(owning: [support, stun])
        let top = advice.sections(.topImpact)
        #expect(top.map(\.title) == ["Opens new boss teams", "Fills a roster gap"])
        // Miyabi's S-rank Ice team opens fewer bosses than Soldier 11 but at higher grades.
        #expect(top.map { $0.candidates.map(\.face.name) } == [["Miyabi", "Soldier 11"], ["Remielle"]])
        let all = advice.sections(.allUnowned)
        #expect(all.map(\.title) == ["Opens new boss teams", "Fills a roster gap", "Overlaps your roster"])
        // Equal-impact overlaps fall back to meta tier.
        #expect(all.last?.candidates.map(\.face.name) == ["Astra Yao", "Soukaku"])
    }

    @Test func candidatesCarryCalmGapTagsMatchupsAndRationale() throws {
        let advice = try advice(owning: [support, stun])
        let soldier = try #require(advice.candidates.first { $0.face.id == fire.rawValue })
        #expect(soldier.kindLine == "Fire · Attack")
        #expect(soldier.moreGapTags == ["Attack teams", "Main damage"])
        #expect(soldier.openedBosses.contains("Practice Trial"))
        #expect(!soldier.openedBosses.contains("Newborn Chain - Nameless Kelim"))
        #expect(soldier.matchupLine == "New teams against \(soldier.openedBosses.count) bosses")
        #expect(soldier.rationale.hasPrefix("You can field a full team against "))
        #expect(soldier.accessibilityLabel.hasPrefix("Soldier 11, S-rank Fire Attack. You can field a full team against "))

        let remielle = try #require(advice.candidates.first { $0.face.id == remielleID.rawValue })
        #expect(remielle.lift == .fillsGap)
        #expect(remielle.matchupLine == nil)
        #expect(remielle.moreGapTags.contains("Sub damage"))
        #expect(remielle.rationale == "Adds damage coverage for Anomaly teams.")
    }

    @Test func aGradeRaiseNamesTheBossesItLifts() throws {
        let advice = try advice(owning: [fire, support, spareSupport])
        let raise = try #require(advice.sections(.topImpact).first { $0.title == "Raises team grades" })
        #expect(raise.title == "Raises team grades")
        let lighter = try #require(raise.candidates.first)
        #expect(lighter.face.name == "Lighter")
        #expect(lighter.improvedBosses.contains("Practice Trial"))
        #expect(lighter.matchupLine == "Better grades against \(lighter.improvedBosses.count) bosses")
        #expect(lighter.moreGapTags.isEmpty)
        #expect(lighter.rationale.hasSuffix("Fills the open stunner role."))
    }

    @Test func coverageSummarizesMissingRolesAndReachableBosses() throws {
        let advice = try advice(owning: [support, stun])
        let coverage = advice.coverage
        #expect(coverage.ownedLine == "2 agents")
        #expect(coverage.headline == "3 of 5 unowned agents lift your roster")
        #expect(coverage.detail == "3 S-rank")
        #expect(coverage.missing == ["Main damage", "Sub damage", "Fire damage", "Ice damage", "Anomaly teams", "Attack teams"])
        #expect(coverage.openableBossCount == Set(advice.candidates.flatMap(\.openedBosses)).count)
        #expect(coverage.improvableBossCount == 0)
        #expect(coverage.matchupLine == "One pull can open new teams against \(coverage.openableBossCount) bosses")
    }

    @Test func aCompleteRosterSaysSoWithoutListingAnyone() throws {
        let everyone = try advice(owning: [fire, ice, support, spareSupport, helper, stun, remielleID])
        #expect(everyone.candidates.isEmpty)
        #expect(everyone.sections(.allUnowned).isEmpty)
        #expect(everyone.coverage.headline == "You own every agent in the catalog")
        #expect(everyone.coverage.matchupLine == nil)

        let overlapOnly = try advice(owning: [fire, ice, support, spareSupport, stun, remielleID])
        #expect(overlapOnly.sections(.topImpact).isEmpty)
        #expect(overlapOnly.sections(.allUnowned).map(\.title) == ["Overlaps your roster"])
        #expect(overlapOnly.coverage.headline == "No single pull adds new coverage")
        #expect(overlapOnly.coverage.detail == "Your roster already covers every role, element and boss team the catalog offers.")
        #expect(overlapOnly.coverage.missing.isEmpty)
    }

    @Test func savedShiyuEnemiesJoinTheBossPool() throws {
        let monster = ShiyuCycle.Monster(id: 1, name: "Frontier Guardian", level: 70, affinities: [.ice: .weakness, .fire: .resistance])
        let node = ShiyuCycle.Node(score: nil, clearSeconds: nil, team: EndgameTeam(agents: [], bangboo: nil), monsters: [monster])
        let frontier = ShiyuCycle.Frontier(number: 7, isCritical: true, rating: nil, clearedAt: nil, nodes: [node])
        let cycle = ShiyuCycle(id: 1, opens: .distantPast, closes: .distantPast, outcome: .notAttempted, frontiers: [frontier])
        let context = try PullAdvisorContext(catalog: catalog(), roster: roster([fire, support, stun]), shiyuHistory: [cycle])
        guard case .advice(let advice) = PullAdvisorBoard(context: context) else { Issue.record("Expected advice"); return }
        let miyabi = try #require(advice.candidates.first { $0.face.id == ice.rawValue })
        #expect(miyabi.openedBosses.contains("Frontier Guardian"))
    }

    @Test func noVisibleCopyLeaksSolverScores() throws {
        let boards = try [advice(owning: [support, stun]), advice(owning: [fire, support, spareSupport]),
                          advice(owning: [fire, ice, support, spareSupport, stun, remielleID])]
        let text = boards.flatMap { advice -> [String] in
            let coverage = advice.coverage
            let header = [coverage.ownedLine, coverage.headline, coverage.detail, coverage.matchupLine ?? ""] + coverage.missing
            let rows = advice.candidates.flatMap { row in
                [row.face.name, row.kindLine, row.rationale, row.matchupLine ?? "", row.accessibilityLabel]
                    + row.moreGapTags + row.openedBosses + row.improvedBosses
            }
            return header + rows + advice.sections(.allUnowned).map(\.title)
        }
        #expect(text.count > 40)
        for line in text {
            #expect(line.range(of: #"score|point|pts|%|\d{3,}"#, options: [.regularExpression, .caseInsensitive]) == nil, "\(line)")
        }
    }

    @Test func linkedFixtureWeighsTheSyncedRosterOffTheMainActor() async throws {
        let station = try await openScene(.endgame)
        let context = PullAdvisorContext(inputs: station.inputs)
        let board = await PullAdvisorBoard.load(context)
        #expect(board == PullAdvisorBoard(context: context))
        guard case .advice(let advice) = board else { Issue.record("Expected advice"); return }
        #expect(advice.coverage.ownedLine == "14 agents")
        #expect(advice.coverage.unownedCount == advice.candidates.count)
        #expect(advice.sections(.allUnowned).flatMap(\.candidates).count == advice.candidates.count)

        let guest = try await openScene(.endgameUnlinked)
        #expect(await PullAdvisorBoard.load(PullAdvisorContext(inputs: guest.inputs)) == .guest)
    }

    private func advice(owning owned: [AgentID]) throws -> PullAdvisorAdvice {
        let context = try PullAdvisorContext(catalog: catalog(), roster: roster(owned))
        guard case .advice(let advice) = PullAdvisorBoard(context: context) else {
            throw AdviceMissing()
        }
        return advice
    }

    private struct AdviceMissing: Error {}

    private func roster(_ owned: [AgentID]) throws -> AgentRoster {
        var archive = RosterArchive()
        let agents = try owned.map { id in
            let agent = try #require(PublicCatalog.bundled.agent(id))
            return HoYoLABAgentSummary(id: id, name: agent.name, level: 60, mindscape: 0, rarity: agent.rarity,
                                       attribute: agent.attribute, specialty: agent.specialty)
        }
        archive.recordAgents(agents, for: fixtureRole.uid, readAt: .distantPast)
        return archive[fixtureRole.uid]
    }

    private func catalog() throws -> PublicCatalog {
        let helperProfile = AgentCombatProfile(role: .support, fieldTime: .offField, supplies: [.damage])
        let profiles: [AgentID: AgentCombatProfile] = [
            fire: .init(role: .carry, archetype: .attack, fieldTime: .onField, needs: [.damage, .stunWindow, .daze]),
            ice: .init(role: .carry, archetype: .anomaly, fieldTime: .onField, needs: [.damage]),
            support: helperProfile, spareSupport: helperProfile, helper: helperProfile,
            stun: .init(role: .stunner, fieldTime: .quickSwap, supplies: [.stunWindow, .daze]),
        ]
        let endgame = CatalogEndgame(bosses: [.init(name: "Ice Trial", weaknesses: [.ice])], assaultLineups: [], shiyuWindows: [])
        let combat = TeamCombatCatalog(agents: profiles, bosses: ["Practice Trial": .init()])
        let ids = Set(profiles.keys).union([remielleID])
        let base = PublicCatalog.bundled
        return try PublicCatalog(generatedAt: base.generatedAt, agents: base.agents.filter { ids.contains($0.id) },
                                 wEngines: [], bangboos: [], discSets: [], coming: [], codes: [], endgame: endgame,
                                 teamCombat: combat)
    }
}
