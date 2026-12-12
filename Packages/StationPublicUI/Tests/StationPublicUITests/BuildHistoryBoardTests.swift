import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct BuildHistoryBoardTests {
    private func history(_ scene: PublicFixtureScene) async throws -> (BuildHistoryBoard, EventsFormat) {
        let station = try await openScene(scene)
        await station.readAgents()
        let board = try #require(BuildHistoryBoard(station.inputs, agent: AgentID(1371)))
        return (board, EventsFormat(region: station.inputs.region))
    }

    private func rows(_ board: BuildHistoryBoard) -> [String] {
        board.statChanges.map { change in
            let sign = change.delta >= 0 ? "+" : "−"
            return "\(BuildFormat.statName(change.stat)) \(sign)\(BuildFormat.value(change.delta.magnitude, stat: change.stat))"
        }
    }

    @Test func yixuanClimbsFromSToSSSAgainstThePinnedBaseline() async throws {
        let (board, format) = try await history(.agents)

        #expect(board.isPinned)
        #expect(board.baseline.map { format.day($0.takenAt) } == "Nov 18")
        #expect(board.snapshots.map { format.day($0.takenAt) } == ["Dec 3", "Nov 18", "Nov 2", "Oct 20"])
        #expect(board.baseline?.numbers?.tier == .s)
        #expect(board.compared?.numbers?.tier == .sss)
        #expect(board.delta.map(BuildFormat.delta) == "+3.3")
        #expect(rows(board) == ["CRIT Rate +2.4%", "CRIT DMG +4.8%", "HP% +13.5%", "ATK% −6.0%"])
        #expect(board.slots.map(\.change.slot) == [.three, .six])
        #expect(board.slots.map(\.change.kind) == [.swapped, .leveled])
        #expect(board.slots.compactMap(\.change.effectiveRollsDelta).map(BuildFormat.delta) == ["+2.3", "+1.0"])
        #expect(board.slots.map(\.beforeSet) == ["Yunkui Tales", "Yunkui Tales"])
        #expect(board.slots.first?.afterSet == "Branch & Blade Song")
        #expect(board.slots.last?.newRollOn == .critDMG)
        #expect(HistoryWords.unchanged(board.unchanged) == "Slots 1, 2, 4 and 5 unchanged")
    }

    @Test func aDiscMiyabiTookBreaksFourPieceAndDocksYixuanToA() async throws {
        let (board, format) = try await history(.agentsDiffRegression)

        #expect(board.baseline.map { format.day($0.takenAt) } == "Dec 3")
        #expect(board.compared?.numbers?.tier == .a)
        #expect(board.delta.map(BuildFormat.delta) == "−3.1")
        let story = try #require(board.slots.first)
        #expect(board.slots.count == 1)
        #expect(story.change.slot == .six)
        #expect(story.movedTo?.name == "Miyabi")
        #expect(story.movedTo.map { format.day($0.at) } == "Dec 4")
        #expect(story.afterSet == "Woodpecker Electro")
        #expect(HistoryWords.unchanged(board.unchanged) == "Slots 1 to 5 unchanged")
    }

    @Test func aSingleSnapshotStartsTheHistory() async throws {
        let scene = try #require(PublicFixtureScene(rawValue: "agents-diff-first"))
        let agent = AgentID(1371)
        #expect(scene.link.sheet == .buildHistory(agent))
        let station = try PublicStation(services: PublicFixture.services(for: scene))
        await station.openArchiveIfNeeded()
        let board = try #require(BuildHistoryBoard(station.inputs, agent: agent))
        let format = EventsFormat(region: station.inputs.region)

        #expect(board.isFirst)
        #expect(board.snapshots.map { format.day($0.takenAt) } == ["Dec 3"])
        #expect(board.compared?.numbers?.tier == .sss)
        #expect(board.slots.isEmpty)

        await station.start()
        await station.readAgents()
        #expect(BuildHistoryBoard(station.inputs, agent: agent)?.snapshots == board.snapshots)
    }

    @Test func comparingToAnOlderSnapshotDiffsThatDay() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let first = try #require(BuildHistoryBoard(station.inputs, agent: AgentID(1371)))
        let nov2 = try #require(first.snapshots.first { EventsFormat(region: station.inputs.region).day($0.takenAt) == "Nov 2" })
        let board = try #require(BuildHistoryBoard(station.inputs, agent: AgentID(1371), comparedTo: nov2.takenAt))

        #expect(board.compared == nov2)
        #expect(board.compared?.numbers?.tier == .s)
    }
}
