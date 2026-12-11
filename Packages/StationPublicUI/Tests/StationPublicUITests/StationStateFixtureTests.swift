#if DEBUG
import StationCore
import Testing
@testable import StationPublicUI

struct StationStateFixtureTests {
    @Test func launchArgumentSelectsFixtureAndRealDrawerRoute() throws {
        #expect(StationStateFixture(arguments: ["-stationState"]) == nil)
        #expect(StationStateFixture(arguments: ["-stationState", "unknown"]) == nil)
        for state in StationStateFixture.allCases {
            let launch = try #require(StationStateFixture(arguments: ["app", "-stationState", state.rawValue]))
            #expect(launch == state)
            if state.rawValue.hasPrefix("build.") {
                #expect(launch.link.sheet == .build(AgentID(1371), .overview))
            }
        }
        #expect(StationStateFixture(arguments: ["-stationState", "agents.enkaOnly"])?.scene == .agentsEnkaOnly)
        #expect(StationStateFixture.retry.link.codexSheet == .wEngine(id: 14137, name: "Qingming Birdcage"))
        #expect(StationStateFixture.offline.link.codexSheet == nil)
    }
}
#endif
