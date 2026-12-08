import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct BuildBoardTests {
    private func build(_ agent: Int, in scene: PublicFixtureScene = .agents) async throws -> BuildBoard {
        let station = try await openScene(scene)
        await station.readAgents()
        return try #require(BuildBoard(station.inputs, agent: AgentID(agent)))
    }

    @Test func yixuanGradesSSSFromEnkaExactRolls() async throws {
        let board = try await build(1371)
        let report = try #require(board.report)

        #expect(report.tier == .sss)
        #expect(report.precision == .exactEnka)
        #expect(report.ceilingLabel == "35.7 / 47.9 eff. rolls · Rupture ceiling")
        #expect(board.sets.map(\.name) == ["Yunkui Tales", "Branch & Blade Song"])
        #expect(board.sets.map(\.bonus) == ["4-piece on", "CRIT DMG +16%"])
        #expect(board.engine?.refinement == 2)
        #expect(board.engine?.isSignature == true)
        #expect(board.sinceBaseline.map { BuildFormat.delta($0.delta) } == "+3.3")
        let weakest = try #require(board.weakest)
        #expect(weakest.slot == .five)
        #expect(weakest.main == .etherDMG)
        #expect(weakest.wasted?.stat == .flatHP)
        #expect(weakest.wasted?.rolls == 3)
        #expect(BuildFormat.rolls(weakest.effectiveRolls) == "4.7")
        #expect(BuildFormat.rolls(weakest.headroom) == "3.5")
        #expect(board.agent.build?.value.skills[.core].map(BuildFormat.core) == "F")
        #expect(ShareWords.detail(board) == "60 · M0 · Qingming Birdcage · Refinement 2")
    }

    @Test func corinHasNoDiscsSoTheKitStandsIn() async throws {
        let board = try await build(1061, in: .agentsUnbuilt)
        #expect(board.state == .unbuilt(discs: 0))
        #expect(board.suggested?.fourPiece != nil)
    }

    @Test func threeDiscsReadAsPartialWithTwoMoreForTheFourPiece() async throws {
        let board = try await build(1371, in: .agentsPartial)
        #expect(board.state == .unbuilt(discs: 3))
        #expect(board.sets.map(\.bonus) == ["HP +10%", "1 of 2 on"])
        #expect(board.fourPieceShort?.name == "Yunkui Tales")
        #expect(board.fourPieceShort?.needs == 2)
    }

    @Test func anOffStepLineLeavesTheBuildUngraded() async throws {
        let board = try await build(1371, in: .agentsHoYoLABUngraded)
        #expect(board.state == .ungraded(offStep: 1))
        #expect(board.slots.filter(\.isOffStep).map(\.slot) == [.four])
    }
}
