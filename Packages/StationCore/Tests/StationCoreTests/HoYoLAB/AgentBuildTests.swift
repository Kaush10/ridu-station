import Foundation
import Testing
@testable import StationCore

struct AgentBuildTests {
    @Test func janeCarriesExactRollsAndTheReportedStats() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("avatar-info-1261") }
        let build = try await HoYoLABFixtures.client(server).agentBuild(AgentID(1261), for: HoYoLABFixtures.america)

        #expect(build.agentID == AgentID(1261))
        #expect(build.source == .hoyolab)
        #expect(build.level == 60)
        #expect(build.mindscape == 1)
        #expect(build.engine == EquippedEngine(id: 14126, rarity: .s, level: 60, modification: 5, refinement: 3))
        #expect(build.skills == [.basic: 12, .special: 10, .dodge: 8, .chain: 8, .core: 7, .assist: 10])
        #expect(build.discs.map(\.slot) == DiscSlot.allCases)
        let slotOne = try #require(build.disc(in: .one))
        #expect(slotOne.setID == 32600)
        #expect(slotOne.level == 15)
        #expect(slotOne.main == StatAmount(.flatHP, 2200))
        #expect(slotOne.subs == [
            DiscSubstat(StatAmount(.critDMG, 9.6), rolls: .exact(2)),
            DiscSubstat(StatAmount(.anomalyProficiency, 18), rolls: .exact(2)),
            DiscSubstat(StatAmount(.atkPercent, 6), rolls: .exact(2)),
            DiscSubstat(StatAmount(.flatATK, 38), rolls: .exact(2)),
        ])
        #expect(build.stats[.hp] == 10_324)
        #expect(build.stats[.atk] == 2_616)
        #expect(build.stats[.critRate] == 17)
        #expect(build.stats[.critDMG] == 74)
        #expect(build.stats[.energyRegen] == 1.2)
        #expect(build.stats[.anomalyProficiency] == 395)
        #expect(build.stats[.physicalDMG] == 40)

        let request = try #require(server.requests.first)
        #expect(request.url.path() == "/event/game_record_zzz/api/zzz/avatar/info")
        #expect(request.query("id_list[]") == "1261")
        #expect(request.query("role_id") == "1000000042")
        #expect(request.query("server") == "prod_gf_us")
    }

    @Test func discsWithoutARollCountStayUnknown() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("avatar-info-1411") }
        let build = try await HoYoLABFixtures.client(server).agentBuild(AgentID(1411), for: HoYoLABFixtures.america)
        let slotOne = try #require(build.disc(in: .one))
        #expect(slotOne.subs.map(\.rolls) == [.unknown, .unknown, .unknown, .unknown])
        #expect(slotOne.subs.first == DiscSubstat(StatAmount(.critDMG, 4.8), rolls: .unknown))
        #expect(build.stats[.hp] == 11_783)
        #expect(build.stats[.pen] == 45)
        #expect(build.engine == EquippedEngine(id: 13115, rarity: .a, level: 60, modification: 5, refinement: 5))
    }

    @Test func ruptureAndWindTotalsSurviveTheRead() async throws {
        var payload = try #require(try JSONSerialization.jsonObject(with: Fixture.data("HoYoLAB/avatar-info-1411.json"))
            as? [String: Any])
        var data = try #require(payload["data"] as? [String: Any])
        var agents = try #require(data["avatar_list"] as? [[String: Any]])
        var properties = try #require(agents[0]["properties"] as? [[String: Any]])
        properties.append(["property_name": "Sheer Force", "property_id": 19, "base": "1028", "add": "0", "final": "1,128"])
        properties.append(["property_name": "Wind DMG Bonus", "property_id": 323, "base": "", "add": "", "final": "30.0%"])
        agents[0]["properties"] = properties
        data["avatar_list"] = agents
        payload["data"] = data
        let body = try JSONSerialization.data(withJSONObject: payload)
        let server = StubServer { _ in .json(200, body) }

        let build = try await HoYoLABFixtures.client(server).agentBuild(AgentID(1411), for: HoYoLABFixtures.america)

        #expect(build.stats[.sheerForce] == 1_128)
        #expect(build.stats[.windDMG] == 30)
    }

    @Test func refusesAPayloadForADifferentAgent() async {
        let server = StubServer { _ in HoYoLABFixtures.json("avatar-info-1411") }
        await #expect(throws: HoYoLABError.decodeError) {
            try await HoYoLABFixtures.client(server).agentBuild(AgentID(1261), for: HoYoLABFixtures.america)
        }
    }

    @Test func batchesBuildReadsTenAgentsARequest() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("avatar-info-1261") }
        let agents = (0..<12).map { AgentID(1261 + $0 * 10) }
        let builds = try await HoYoLABFixtures.client(server).agentBuilds(agents, for: HoYoLABFixtures.america)

        #expect(builds.map(\.agentID) == [AgentID(1261)])
        #expect(server.requests.count == 2)
        let lists = server.requests.map { request in
            URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems?
                .filter { $0.name == "id_list[]" }.compactMap(\.value) ?? []
        }
        #expect(lists.map(\.count) == [10, 2])
        #expect(lists.first?.first == "1261")
        #expect(lists.last == ["1361", "1371"])
    }
}
