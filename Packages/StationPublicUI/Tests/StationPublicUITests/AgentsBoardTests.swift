import Foundation
import StationCore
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
        let tiers: [BuildGrade.Tier] = [.god, .sss, .ss, .s, .a, .b]
        #expect(tiers.map { board.count(of: $0) } == [1, 3, 8, 1, 3, 3])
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
        #expect(sections[0].agents.map { $0.tier } == [BuildGrade.Tier.sss, .s, .ss])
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
}
