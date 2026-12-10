import Foundation
import Testing
@testable import StationCore

struct CodexWearerTests {
    private let engineID = 14101
    private let setID = 31000
    private let now = Date(timeIntervalSince1970: 100)

    @Test func engineWearersUseThePreferredBuildsEngineLevelAndRefinement() throws {
        var roster = AgentRoster()
        roster.recordBuild(try build(1371, refinement: 5, level: 60), readAt: now)
        roster.recordBuild(try build(1011, refinement: 2, level: 40), readAt: now)
        roster.recordBuild(try build(1091, refinement: 3, level: 50), readAt: now)
        roster.recordBuild(try build(1091, source: .hoyolab, engineID: 14102, refinement: 1, level: 60),
                           readAt: now.addingTimeInterval(1))
        roster.recordBuild(try build(1561, refinement: 0, level: 20), readAt: now)

        let wearers = CodexInventory.wEngineWearers(for: engineID, in: roster)
        #expect(wearers.map(\.agentID) == [1011, 1371, 1561].map { AgentID($0) })
        #expect(wearers.map(\.refinement) == [2, 5, 1])
        #expect(wearers.map(\.level) == [40, 60, 20])
        #expect(CodexInventory.wEngineWearers(for: 14102, in: roster).map(\.agentID) == [AgentID(1091)])
    }

    @Test func discSetWearersRankActiveFourPieceBonusesFirstThenSortByAgentID() throws {
        var roster = AgentRoster()
        for (agentID, count) in [(1371, 5), (1011, 2), (1261, 3), (1091, 4), (1581, 1), (1561, 4)] {
            roster.recordBuild(try build(agentID, pieces: count), readAt: now)
        }
        roster.recordBuild(try build(1561, source: .hoyolab, pieces: 0), readAt: now.addingTimeInterval(1))

        let wearers = CodexInventory.discSetWearers(for: setID, in: roster)
        #expect(wearers.map(\.agentID) == [1091, 1371, 1011, 1261].map { AgentID($0) })
        #expect(wearers.map(\.pieceCount) == [4, 5, 2, 3])
        #expect(CodexInventory.discSetWearers(for: 31001, in: roster).isEmpty)
    }

    private func build(_ agentID: Int, source: BuildSource = .enka, engineID: Int? = nil,
                       refinement: Int = 1, level: Int = 40, pieces: Int = 0) throws -> AgentBuild {
        let engine = EquippedEngine(id: engineID ?? self.engineID, rarity: .s, level: level,
                                    modification: 4, refinement: refinement)
        let mains: [StatKind] = [.flatHP, .flatATK, .flatDEF, .critRate, .fireDMG, .atkPercent]
        let discs = try zip(DiscSlot.allCases, mains).prefix(pieces).map { slot, main in
            try #require(GradingFixtures.disc(slot, set: setID, main: main, []))
        }
        return try #require(AgentBuild(agentID: AgentID(agentID), source: source, level: 60, mindscape: 0,
                                       engine: engine, discs: discs, skills: [:], stats: [:]))
    }
}
