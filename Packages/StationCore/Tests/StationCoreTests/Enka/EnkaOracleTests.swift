import Foundation
import Testing
@testable import StationCore

struct EnkaOracleTests {
    static let totalsThePersonalServerNeverPrinted: [Int: StatSheet] = [1561: [.windDMG: 10]]

    @Test(arguments: [1091, 1261, 1371, 1561, 1581, 1611])
    func reproducesEveryCapturedTotal(agent: Int) async throws {
        let showcase = try await EnkaFixtures.showcase("showcase-oracle.json")
        let expected = try JSONDecoder().decode([String: StatSheet].self,
                                                from: Fixture.data("Enka/oracle-expected.json"))
        let build = try #require(showcase.builds.first { $0.agentID == AgentID(agent) })
        let captured = try #require(expected[String(agent)])
        let uncaptured = Self.totalsThePersonalServerNeverPrinted[agent, default: [:]]
        #expect(build.stats.filter { $0.value != 0 } == captured.merging(uncaptured) { first, _ in first })
    }

    @Test func velinaShowsTheWutheringSalonWindBonusTheCaptureLeftOut() async throws {
        let showcase = try await EnkaFixtures.showcase("showcase-oracle.json")
        let velina = try #require(showcase.builds.first { $0.agentID == AgentID(1561) })
        #expect(velina.discs.filter { $0.setID == 33900 }.count == 4)
        #expect(velina.stats[.windDMG] == 10)
        #expect(velina.stats[.energyRegen] == 2.88)
    }

    @Test func yixuanSheerForceMatchesTheCapture() async throws {
        let showcase = try await EnkaFixtures.showcase("showcase-oracle.json")
        let yixuan = try #require(showcase.builds.first { $0.agentID == AgentID(1371) })
        #expect(yixuan.stats[.sheerForce] == 2552)
        #expect(yixuan.stats[.hp] == 18865)
        #expect(yixuan.stats[.atk] == 2221)
    }

    @Test func everyOracleAgentResolves() async throws {
        let showcase = try await EnkaFixtures.showcase("showcase-oracle.json")
        #expect(showcase.builds.map(\.agentID.rawValue) == [1091, 1261, 1371, 1561, 1581, 1611])
        #expect(showcase.unresolvedAgents.isEmpty)
    }
}
