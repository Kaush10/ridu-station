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
        #expect(board.columns.map(CompareWords.detail) == ["60 · M0 · Rupture", "60 · M0 · Anomaly"])
        #expect(board.columns.map { $0.agent.report?.tier } == [.sss, .s])
        #expect(board.columns.map { $0.agent.report.map { BuildFormat.rolls($0.effectiveRolls) } } == ["35.7", "29.4"])
        #expect(board.stats == [.hp, .atk, .critRate, .critDMG, .anomalyProficiency, .anomalyMastery])
        let values = board.stats.map { stat in
            board.columns.map { $0.stats?[stat].map { BuildFormat.value($0, stat: stat) } ?? "" }
        }
        #expect(values == [["18,865", "10,670"], ["2,221", "2,474"], ["53.0%", "73.0%"], ["171.6%", "138.0%"], ["108", "247"], ["92", "150"]])
        let slotRolls = board.columns.map { column in
            column.slots.map { rolls in rolls.map { ($0 * 100).rounded() / 100 } }
        }
        #expect(slotRolls == [
            [6.70, 5.70, 6.90, 5.46, 4.69, 6.28],
            [5.10, 6.05, 6.15, 3.25, 3.00, 5.85],
        ])
        #expect(board.columns.map(\.weakest) == [.five, .five])
        let penalty = try #require(board.penalties.first)
        #expect(String(CompareWords.penalty(penalty).characters)
            == "Miyabi · Slot 6 Anomaly Mastery% is allowed, not optimal (−1.5)")
    }

    @Test func coreStatsMarkEachColumnByItsOwnAgent() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let board = try #require(CompareBoard(station.inputs, agents: [AgentID(1371), AgentID(1091)]))
        let flags = board.stats.map { stat in board.columns.map { CompareWords.core($0, stat) } }
        #expect(flags == [[true, false], [false, true], [true, true], [true, true], [false, true], [false, false]])
    }

    @Test func unbuiltAgentKeepsAnEmptyLaneBesideABuild() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let board = try #require(CompareBoard(station.inputs, agents: [AgentID(1371), AgentID(1061), AgentID(1061)]))

        #expect(board.columns.map(\.agent.name) == ["Yixuan", "Corin"])
        let unbuilt = try #require(board.columns.last)
        #expect(unbuilt.stats == nil)
        #expect(unbuilt.slots == [nil, nil, nil, nil, nil, nil])
        #expect(unbuilt.weakest == nil)
    }

    @Test func oneAgentIsNotAComparison() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        #expect(CompareBoard(station.inputs, agents: [AgentID(1371)]) == nil)
    }
}
