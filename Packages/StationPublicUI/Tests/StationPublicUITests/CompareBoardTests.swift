import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct CompareBoardTests {
    @Test func yixuanAgainstMiyabiReadsThePaperTable() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let board = try #require(CompareBoard(station.inputs, agents: [AgentID(1371), AgentID(1091)]))

        #expect(board.columns.map(\.agent.name) == ["Yixuan", "Miyabi"])
        #expect(board.columns.map(CompareWords.detail) == ["60 · M0 · Rupture", "60 · M0 · CRIT DPS"])
        #expect(board.columns.map { $0.agent.report?.tier } == [.sss, .s])
        #expect(board.columns.map { $0.agent.report.map { BuildFormat.rolls($0.effectiveRolls) } } == ["35.8", "29.3"])
        #expect(board.stats == [.hp, .atk, .critRate, .critDMG])
        let values = board.stats.map { stat in
            board.columns.map { $0.stats?[stat].map { BuildFormat.value($0, percent: stat.isPercent) } ?? "" }
        }
        #expect(values == [["18,865", "10,670"], ["2,221", "2,474"], ["53.0%", "73.0%"], ["171.6%", "138.0%"]])
        #expect(board.columns.map { $0.slots.map { $0.map(BuildFormat.rolls) ?? "" } } == [
            ["6.5", "6.0", "6.8", "5.8", "4.5", "6.3"],
            ["4.5", "6.3", "6.4", "3.3", "3.0", "6.0"],
        ])
        #expect(board.columns.map(\.weakest) == [.five, .five])
        let penalty = try #require(board.penalties.first)
        #expect(String(CompareWords.penalty(penalty).characters)
            == "Miyabi · Slot 6 Anomaly Mastery% is allowed, not optimal (−1.1)")
    }

    @Test func oneAgentIsNotAComparison() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        #expect(CompareBoard(station.inputs, agents: [AgentID(1371)]) == nil)
    }
}
