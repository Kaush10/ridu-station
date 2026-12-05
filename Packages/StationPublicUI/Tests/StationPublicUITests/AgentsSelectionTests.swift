import StationCore
import Testing
@testable import StationPublicUI

struct AgentsSelectionTests {
    let yixuan = AgentID(1371), miyabi = AgentID(1091), ellen = AgentID(1191), lighter = AgentID(1161), ratThiren = AgentID(1261)

    @Test func toggleKeepsPickOrderAndStopsAtFour() {
        var selection = AgentsSelection()
        for agent in [yixuan, miyabi, ellen, lighter, ratThiren] { selection.toggle(agent) }
        #expect(selection.agents == [yixuan, miyabi, ellen, lighter])

        selection.toggle(miyabi)
        selection.toggle(ratThiren)
        #expect(selection.agents == [yixuan, ellen, lighter, ratThiren])
    }

    @Test func aLinkSelectionKeepsTheFirstFourAgentsOnce() {
        #expect(AgentsSelection([yixuan, yixuan, miyabi, ellen, lighter, ratThiren]).agents == [yixuan, miyabi, ellen, lighter])
        #expect(AgentsSelection([]).agents == [])
    }

    @Test func comparingNeedsTwoAgents() {
        #expect(!AgentsSelection([yixuan]).canCompare)
        #expect(AgentsSelection([yixuan, miyabi]).canCompare)
    }

    @Test func onlyAgentsOutsideAStartedPickAreLeftOut() {
        #expect(!AgentsSelection().leavesOut(yixuan))
        #expect(!AgentsSelection([yixuan]).leavesOut(yixuan))
        #expect(AgentsSelection([yixuan]).leavesOut(miyabi))
    }
}
