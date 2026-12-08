import Foundation
import StationCore
import StationDesignKit
import Testing
@testable import StationPublicUI

struct AgentsBoardTests {
    private func board(_ scene: PublicFixtureScene) async throws -> AgentsBoard {
        let station = try await openScene(scene)
        await station.readAgents()
        return AgentsBoard(station.inputs)
    }

    @Test func theRosterHeadMatchesPaper() async throws {
        let board = try await board(.agents)

        #expect(board.count == 36)
        #expect(board.averageTier == .s)
        #expect([board.atSixty, board.fifties, board.underFifty] as [Int] == [17, 4, 15])
        let tiers: [BuildGrade.Tier] = [.zero, .god, .sss, .ss, .s, .a, .b]
        #expect(tiers.map { board.count(of: $0) } == [0, 0, 1, 4, 6, 4, 4])
        #expect(board.ungradedCount == 17)
        #expect([board.count(of: Rarity.s), board.count(of: Rarity.a)] as [Int] == [23, 13])
        #expect(board.bangboos.count == 14)
        #expect(board.bangboosAtSixty == 3)
        #expect(board.fullBuilds == 19)
        #expect(board.signatureEngines == AgentsBoard.Share(count: 14, of: 23))
        #expect(board.coreSkillF == AgentsBoard.Share(count: 16, of: 36))
        #expect(board.domain?.name == "Words and Weapons")
        #expect(board.domain?.suits.map(\.agent.name) == ["Yixuan"])
        #expect(board.domain?.suits.map(\.set.name) == ["Yunkui Tales"])
        #expect(board.coming.map(\.name) == ["Sunbringer", "Robin"])
        #expect(board.coming.map(\.opens) == [america(12, 12, 0, 0), america(12, 12, 0, 0)])
    }

    @Test func starredAgentsLeadAndLeaveTheirLevelSection() async throws {
        let board = try await board(.agents)
        let sections = board.sections(AgentsQuery())

        #expect(sections.map(\.kind) == [AgentsBoard.SectionKind.starred, .level60, .fifties, .underFifty])
        #expect(sections.map(\.agents.count) == [3, 14, 4, 15])
        #expect(sections[0].agents.map(\.name) == ["Yixuan", "Miyabi", "\u{4a}ane"])
        #expect(sections[0].agents.map { $0.tier } == [BuildGrade.Tier.sss, .s, .s])
    }

    @Test func rosterTileUsesTheFaceCardAndBuildUsesTheStandingPortrait() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        var inputs = station.inputs
        inputs.remoteArt = true
        let id = AgentID(rawValue: 1091)
        let agent = try #require(AgentsBoard(inputs).agent(id))
        let build = try #require(BuildBoard(inputs, agent: id))

        let portrait = AgentsTile(agent: agent).portrait
        #expect(portrait.art?.absoluteString == "https://art.fixture.invalid/role_square_avatar_1091.png")
        #expect(portrait.focus == .center)
        #expect(portrait.depth == .tile)
        #expect(build.agent.art?.absoluteString == "https://enka.network/ui/zzz/IconRole13.png")

        let fallbackAgent = try #require(AgentsBoard(inputs).agent(AgentID(rawValue: 1261)))
        let fallback = AgentsTile(agent: fallbackAgent).portrait
        #expect(fallback.art?.absoluteString == "https://enka.network/ui/zzz/IconRole24.png")
        #expect(fallback.focus == .top)

        inputs.remoteArt = false
        let offlineAgent = try #require(AgentsBoard(inputs).agent(id))
        #expect(AgentsTile(agent: offlineAgent).portrait.art == nil)
        #expect(BuildBoard(inputs, agent: id)?.agent.art == nil)
    }

    @Test func filterSubmenusSayWhatTheyLetThrough() {
        #expect(AgentsFormat.picked([]) == "All")
        #expect(AgentsFormat.picked(["Ice", "Fire"]) == "Ice and Fire")
        #expect(AgentsFormat.picked(["Ice", "Fire", "Ether"]) == "3 picked")
        #expect(AgentsFormat.rankSummary([]) == "S and A")
        #expect(AgentsFormat.rankSummary([.a]) == "A")
    }

    @Test func monogramsSkipPunctuationBetweenWords() {
        #expect(AgentsPortrait.monogram("Starlight - Billy") == "SB")
        #expect(AgentsPortrait.monogram("Ye Shunguang") == "YS")
        #expect(AgentsPortrait.monogram("Miyabi") == "Mi")
    }

    @Test func headStatusBuildsRosterSpectrumOnlyForUnfilteredAgents() async throws {
        let board = try await board(.agents)
        let status = try #require(AgentsFormat.headStatus(board, query: AgentsQuery(), list: .agents, selected: nil,
                                                          linked: true, reading: false))
        #expect(status.count == 36)
        #expect(status.tiers.count == 36)
        #expect(status.tiers.filter { $0 == .high }.count == 17)
        #expect(status.tiers.filter { $0 == .mid }.count == 4)
        #expect(status.tiers.filter { $0 == .low }.count == 15)
        #expect(status.averageGrade == "S")

        var filtered = AgentsQuery()
        filtered.text = "Miyabi"
        #expect(AgentsFormat.headStatus(board, query: filtered, list: .agents, selected: nil, linked: true, reading: false) == nil)
        #expect(AgentsFormat.headStatus(board, query: AgentsQuery(), list: .bangboos, selected: nil, linked: true, reading: false) == nil)
        #expect(AgentsFormat.headStatus(board, query: AgentsQuery(), list: .agents, selected: 2, linked: true, reading: false) == nil)
    }

    @Test func zeroGradeIsGoldAndSetApartFromGod() {
        #expect(AgentsStyle.tierCell(.zero) == AgentsStyle.gold)
        #expect(AgentsStyle.tierInk(.zero) == AgentsStyle.gold)
        #expect(AgentsStyle.tierCell(.zero) != AgentsStyle.tierCell(.god))
        #expect(AgentsStyle.tierInk(.zero) != AgentsStyle.tierInk(.god))
        #expect(AgentsStyle.tierInk(.sss) == PublicColor.text)
    }
}
