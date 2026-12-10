import Testing
@testable import StationCore

struct AgentsGradeOverviewTests {
    @Test func summarizesGradedBuildsAndRanksTheThreeClosestUpgrades() {
        let overview = AgentsGradeOverview(grades: [
            AgentID(1371): grade(7),
            AgentID(1261): grade(5),
            AgentID(1581): grade(9),
            AgentID(1091): grade(6, weakest: .one),
            AgentID(1011): grade(5),
            AgentID(1561): grade(3),
            AgentID(1021): .unbuilt(discCount: 2, agentLevel: 60),
            AgentID(1031): .ungraded([.one: .ungraded(.missingSubstats)]),
            AgentID(1041): .noProfile,
        ])

        #expect(overview.gradedCount == 6)
        #expect(isClose(overview.averageScore, 35.0 / 60))
        #expect(overview.averageTier == .s)
        #expect(isClose(overview.averageEffectiveRolls, 35.0 / 6))
        #expect(overview.histogram.map(\.tier) == [.b, .a, .s, .ss, .sss, .god, .zero])
        #expect(overview.histogram.map(\.count) == [1, 2, 1, 1, 0, 0, 1])
        #expect(overview.upgradeNext.map(\.agentID) == [1371, 1011, 1091].map { AgentID($0) })
        #expect(overview.upgradeNext.map(\.currentTier) == [.ss, .a, .s])
        #expect(overview.upgradeNext.map(\.weakestSlot) == [.two, .two, .one])
        #expect(overview.upgradeNext.map { Int(($0.rollsToNextTier * 10).rounded()) } == [1, 2, 2])
    }

    @Test func noGradedBuildsHaveNoAverageOrUpgradeCandidates() {
        let overview = AgentsGradeOverview(grades: [AgentID(1011): .noProfile])

        #expect(overview.gradedCount == 0)
        #expect(overview.averageScore == nil)
        #expect(overview.averageTier == nil)
        #expect(overview.averageEffectiveRolls == nil)
        #expect(overview.histogram.map(\.count) == [0, 0, 0, 0, 0, 0, 0])
        #expect(overview.upgradeNext.isEmpty)
    }

    private func grade(_ rolls: Double, weakest: DiscSlot = .two) -> BuildGrade {
        let strongerRolls = min(5, rolls)
        let slots = [DiscSlot.one, .two].map { slot in
            BuildGrade.Slot(slot: slot, main: StatAmount(slot == .one ? .flatHP : .flatATK, 1),
                            reading: .exact([:]), effectiveRolls: slot == weakest ? rolls - strongerRolls : strongerRolls,
                            theoreticalMaxWeightedRolls: 5)
        }
        return .graded(.init(roleClass: .critDPS, slots: slots, adjustments: [], diagnostics: []))
    }
}
