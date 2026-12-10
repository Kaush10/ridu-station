import Foundation
import Testing
@testable import StationCore

struct BuildComparisonTests {
    @Test func alignsRowsWithSelectionAndKeepsUnbuiltLanesEmpty() throws {
        let yixuan = try GradingFixtures.build(1371)
        let miyabi = try GradingFixtures.build(1091)
        let unbuilt = try #require(AgentBuild(agentID: AgentID(1011), source: .hoyolab, level: 20, mindscape: 0,
                                             engine: miyabi.engine, discs: [], skills: [:], stats: [.atk: 180]))
        let missing = AgentID(1031)
        var roster = AgentRoster()
        for build in [yixuan, miyabi, unbuilt] {
            roster.recordBuild(build, readAt: StoreFixtures.now)
        }
        let selection = [miyabi.agentID, unbuilt.agentID, yixuan.agentID, missing]
        let comparison = BuildComparison(agents: selection, roster: roster, catalog: .bundled)

        #expect(comparison.lanes.map(\.id) == selection)
        #expect(comparison.lanes[1].state == .empty(.unbuilt(discCount: 0, agentLevel: 20)))
        #expect(comparison.lanes[3].state == .empty(.noBuild))
        #expect(comparison.statRows.first { $0.id == .atk }?.values == [2474, nil, 2221, nil])
        #expect(comparison.statRows.first { $0.id == .iceDMG }?.values == [30, nil, nil, nil])
        #expect(comparison.grades.map { $0?.tier } == [.s, nil, .sss, nil])
        #expect(comparison.engines.map { $0?.id } == [14109, nil, 14137, nil])
        #expect(comparison.discRows.map(\.id) == [.one, .two, .three, .four, .five, .six])
        #expect(comparison.discRows.first?.values.map { $0?.disc.setID } == [31000, nil, 33100, nil])
        #expect(comparison.discRows.first?.values.map { $0?.grade?.slot } == [.one, nil, .one, nil])
    }

    @Test func distinguishesUngradedAndMissingProfileFromAnObservedZero() throws {
        let valid = try GradingFixtures.build(1091)
        let slotOne = try #require(valid.disc(in: .one))
        let badDisc = try #require(DriveDisc(slot: .one, setID: slotOne.setID, rarity: nil, level: 15,
                                            main: slotOne.main, subs: slotOne.subs))
        let ungraded = try #require(AgentBuild(agentID: AgentID(1371), source: .hoyolab, level: 60, mindscape: 0,
                                               engine: valid.engine, discs: [badDisc] + valid.discs.dropFirst(),
                                               skills: [:], stats: [.critRate: 25]))
        let noProfile = try #require(AgentBuild(agentID: AgentID(9991), source: .enka, level: 60, mindscape: 0,
                                                engine: valid.engine, discs: valid.discs, skills: [:], stats: [.critRate: 30]))
        let zero = try #require(GradingFixtures.replacing(valid, with: [], stats: [.critRate: 0]))
        var roster = AgentRoster()
        for build in [ungraded, noProfile, zero] {
            roster.recordBuild(build, readAt: StoreFixtures.now)
        }
        let comparison = BuildComparison(agents: [ungraded.agentID, noProfile.agentID, zero.agentID, zero.agentID],
                                         roster: roster, catalog: .bundled)

        guard case .empty(.ungraded(let readings)) = comparison.lanes[0].state else {
            Issue.record("Expected an ungraded lane")
            return
        }
        #expect(readings[.one]?.precision == .ungradedHoYoLABOnly)
        #expect(comparison.lanes[1].state == .empty(.noProfile))
        #expect(comparison.lanes.map(\.id) == [AgentID(1371), AgentID(9991), AgentID(1091)])
        #expect(comparison.statRows.first?.id == .critRate)
        #expect(comparison.statRows.first?.values == [nil, nil, 0])
        #expect(comparison.engines.map { $0?.id } == [nil, nil, 14109])
    }

    @Test func emptySelectionHasNoLanesOrRows() {
        let comparison = BuildComparison(agents: [], roster: AgentRoster(), catalog: .bundled)
        #expect(comparison.lanes.isEmpty)
        #expect(comparison.statRows.isEmpty)
        #expect(comparison.discRows.isEmpty)
    }
}
