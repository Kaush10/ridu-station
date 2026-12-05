import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct DomainsBoardTests {
    private func board(_ scene: PublicFixtureScene, scope: DomainsBoard.Scope? = nil) async throws -> DomainsBoard {
        let station = try await openScene(scene)
        await station.readAgents()
        return DomainsBoard(station.inputs, scope: scope)
    }

    @Test func starredAgentsRankTheDomains() async throws {
        let board = try await board(.agents)

        #expect(board.scope == .starred)
        #expect(board.starred.map(\.name) == ["Yixuan", "Miyabi", "\u{4a}ane"])
        let top = try #require(board.domains.first)
        #expect(top.of == 3)
        #expect(top.suits.map(\.agent.name) == ["Yixuan"])
        #expect(top.suits.map(\.set.name) == ["Yunkui Tales"])
        #expect(board.domains.count + board.unsuited.count == 16)
    }

    @Test func noStarsFallsBackToAgentsAtSixty() async throws {
        let board = try await board(.agentsEmptyStarred, scope: .starred)

        #expect(board.starred.isEmpty)
        #expect(board.scope == .sixty)
        #expect(board.atSixty.count == 17)
        #expect(board.domains.first?.of == 17)
    }

    @Test func monsterDuetResolvesAreaPatrolSetsAndDoubleDrops() async throws {
        let board = try await board(.agents)

        let monsterDuet = try #require(board.domains.first { $0.name == "Monster Duet" })
        #expect(monsterDuet.sets.map(\.name) == ["Branch & Blade Song", "Astral Voice"])
        #expect(!monsterDuet.sets.map(\.name).contains("Yunkui Tales"))
        #expect(board.doubleDropEnds != nil)
        #expect(AgentsFormat.domainDetail(nil, starred: 0).contains("Area Patrol"))
    }
}
