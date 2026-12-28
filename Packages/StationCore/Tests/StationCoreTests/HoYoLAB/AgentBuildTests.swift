import Foundation
import Testing
@testable import StationCore

struct AgentBuildTests {
    @Test func mixedKeySpellingsDoNotSilentlyDropNestedBuildData() async throws {
        let server = StubServer { _ in .json("""
        {"retcode":0,"data":{"avatar_list":[{"id":1261,"level":60,
         "skills":[{"skillType":0,"level":12}],"properties":[{"propertyId":1,"final":"10324"}],
         "equip":[{"equipmentType":1,"level":15,"equipSuit":{"suitId":32600},
                   "mainProperties":[{"propertyId":11103,"base":"2200"}]}]}]}}
        """) }
        let build = try await HoYoLABFixtures.client(server).agentBuild(AgentID(1261), for: HoYoLABFixtures.america)
        #expect(build.skills == [.basic: 12])
        #expect(build.stats[.hp] == 10324)
        #expect(build.disc(in: .one)?.setID == 32600)
    }

    @Test func corruptedSkillLevelsCannotDisplaceUsableReadings() async throws {
        let server = StubServer { _ in .json("""
        {"retcode":0,"data":{"avatar_list":[{"id":1261,"level":60,
         "skills":[{"skill_type":0,"level":-1},{"skill_type":0,"level":12},{"skill_type":5,"level":-1}]}]}}
        """) }
        let build = try await HoYoLABFixtures.client(server).agentBuild(AgentID(1261), for: HoYoLABFixtures.america)
        #expect(build.skills == [.basic: 12])
    }

    @Test func anInvalidDuplicateCannotHideTheRequestedBuild() async throws {
        let server = StubServer { _ in .json("""
        {"retcode":0,"message":"OK","data":{"avatar_list":[{"id":1261,"level":0},{"id":1261,"level":60}]}}
        """) }
        let build = try await HoYoLABFixtures.client(server).agentBuild(AgentID(1261), for: HoYoLABFixtures.america)
        #expect(build.level == 60)
    }

    @Test func localizedStatsAndPartialEquipmentKeepOnlyUsableValues() async throws {
        let server = StubServer { _ in .json("""
        {"retcode":0,"message":"OK","data":{"avatar_list":[{"id":1261,"level":60,
         "properties":[{"property_id":1,"final":"10,324"},{"property_id":5,"final":"17,5 %"},
                       {"property_id":11,"final":"1,14"},{"property_id":6,"final":"7%4"},
                       {"property_id":2,"final":"2.616,00"}],
         "weapon":{"id":14126,"level":60,"star":8},
         "equip":[{"equipment_type":1,"level":15,"equip_suit":{"suit_id":32600},
                   "main_properties":[{"property_id":99999,"base":"1"},{"property_id":11103,"base":"2,200"}],
                   "properties":[{"property_id":21103,"base":"9,6%","level":9}]}]
        }]}}
        """) }
        let build = try await HoYoLABFixtures.client(server).agentBuild(AgentID(1261), for: HoYoLABFixtures.america)
        #expect(build.stats == [.hp: 10_324, .atk: 2616, .critRate: 17.5, .energyRegen: 1.14])
        #expect(build.engine == nil)
        let disc = try #require(build.disc(in: .one))
        #expect(disc.main == StatAmount(.flatHP, 2200))
        #expect(disc.subs == [DiscSubstat(StatAmount(.critDMG, 9.6), rolls: .unknown)])
    }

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

    @Test func cancellationWhileDeliveringTheLastBatchKeepsBuildsWithoutReportingCompletion() async {
        let server = StubServer { _ in HoYoLABFixtures.json("avatar-info-1261") }
        let client = HoYoLABFixtures.client(server)
        let result = await Task {
            await client.readAgentBuilds([AgentID(1261)], for: HoYoLABFixtures.america) { _ in
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }.value
        #expect(result.builds.map(\.agentID) == [AgentID(1261)])
        #expect(result.error == .cancelled)
    }

    @Test func omittedRequestedBuildKeepsTheBatchPartial() async {
        let server = StubServer { _ in HoYoLABFixtures.json("avatar-info-1261") }
        let result = await HoYoLABFixtures.client(server).readAgentBuilds(
            [AgentID(1261), AgentID(1411)], for: HoYoLABFixtures.america)
        #expect(result.builds.map(\.agentID) == [AgentID(1261)])
        #expect(result.error == .decodeError)
        #expect(server.requests.count == 1)
    }

    @Test func malformedAgentAndUnknownSubstatDoNotDiscardOtherBuilds() async throws {
        var payload = try #require(try JSONSerialization.jsonObject(with: Fixture.data("HoYoLAB/avatar-info-1261.json"))
            as? [String: Any])
        var data = try #require(payload["data"] as? [String: Any])
        let validAgent = try #require((data["avatar_list"] as? [[String: Any]])?.first)

        // Agent 2: missing/empty weapon object and an unknown substat property_id on slot 1.
        var tolerantAgent = validAgent
        tolerantAgent["id"] = 1411
        tolerantAgent["weapon"] = [String: Any]()
        var equip = try #require(tolerantAgent["equip"] as? [[String: Any]])
        var firstDisc = equip[0]
        var props = try #require(firstDisc["properties"] as? [[String: Any]])
        props[0] = ["property_name": "Future Stat", "property_id": 99999, "base": "12%", "level": 1]
        firstDisc["properties"] = props
        equip[0] = firstDisc
        tolerantAgent["equip"] = equip

        // Agent 3: unbuilt agent with null weapon and null equip.
        let unbuiltAgent: [String: Any] = [
            "id": 1011,
            "level": 20,
            "rank": 0,
            "equip": NSNull(),
            "weapon": NSNull(),
            "properties": [["property_id": 1, "base": "4200", "final": "4200"]],
            "skills": NSNull(),
        ]

        // Agent 4: malformed object that cannot decode as an Agent.
        let brokenAgent: [String: Any] = ["id": "not-an-int", "level": NSNull()]

        data["avatar_list"] = [brokenAgent, validAgent, tolerantAgent, unbuiltAgent]
        payload["data"] = data
        let body = try JSONSerialization.data(withJSONObject: payload)
        let server = StubServer { _ in .json(200, body) }

        let builds = try await HoYoLABFixtures.client(server).agentBuilds(
            [AgentID(1261), AgentID(1411), AgentID(1011)],
            for: HoYoLABFixtures.america
        )

        #expect(builds.map(\.agentID) == [AgentID(1261), AgentID(1411), AgentID(1011)])
        let tolerant = try #require(builds.first { $0.agentID == AgentID(1411) })
        #expect(tolerant.engine == nil)
        #expect(tolerant.discs.count == 6)
        #expect(tolerant.disc(in: .one)?.subs.count == 3)
        let unbuilt = try #require(builds.first { $0.agentID == AgentID(1011) })
        #expect(unbuilt.engine == nil)
        #expect(unbuilt.discs.isEmpty)
        #expect(unbuilt.stats[.hp] == 4200)
    }

    @Test func levelZeroWeaponStillDecodesAsEquipped() async throws {
        var payload = try #require(try JSONSerialization.jsonObject(with: Fixture.data("HoYoLAB/avatar-info-1411.json"))
            as? [String: Any])
        var data = try #require(payload["data"] as? [String: Any])
        var agents = try #require(data["avatar_list"] as? [[String: Any]])
        agents[0]["weapon"] = ["id": 14121, "level": 0, "star": 1, "rarity": "S"]
        data["avatar_list"] = agents
        payload["data"] = data
        let body = try JSONSerialization.data(withJSONObject: payload)
        let server = StubServer { _ in .json(200, body) }

        let build = try await HoYoLABFixtures.client(server).agentBuild(AgentID(1411), for: HoYoLABFixtures.america)
        #expect(build.engine == EquippedEngine(id: 14121, rarity: .s, level: 0, modification: 0, refinement: 1))
    }

    @Test func batchFailureFallsBackToSmallerChunksAndKeepsSuccessfulBuilds() async throws {
        let ratThiren = try Fixture.data("HoYoLAB/avatar-info-1261.json")
        let yuzuha = try Fixture.data("HoYoLAB/avatar-info-1411.json")
        let server = StubServer { request in
            let ids = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems?
                .filter { $0.name == "id_list[]" }.compactMap(\.value) ?? []
            // Simulate HoYoLAB rejecting multi-ID batches and failing one specific agent.
            if ids.count > 1 { return HoYoLABFixtures.retcode(-1) }
            switch ids.first {
            case "1261": return .json(200, ratThiren)
            case "1411": return .json(200, yuzuha)
            default: return HoYoLABFixtures.retcode(-1)
            }
        }

        let builds = try await HoYoLABFixtures.client(server).agentBuilds(
            [AgentID(1261), AgentID(1999), AgentID(1411)],
            for: HoYoLABFixtures.america
        )

        #expect(builds.map(\.agentID) == [AgentID(1261), AgentID(1411)])

        let read = await HoYoLABFixtures.client(server).readAgentBuilds(
            [AgentID(1261), AgentID(1999), AgentID(1411)],
            for: HoYoLABFixtures.america
        )
        #expect(read.builds.map(\.agentID) == [AgentID(1261), AgentID(1411)])
        #expect(read.error == .decodeError)
        #expect(!read.isComplete)
    }

    @Test func globalFailureHaltsImmediatelyWhilePreservingEarlierBatches() async throws {
        let ratThiren = try Fixture.data("HoYoLAB/avatar-info-1261.json")
        let server = StubServer { request in
            let ids = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems?
                .filter { $0.name == "id_list[]" }.compactMap(\.value) ?? []
            if ids.contains("1261") { return .json(200, ratThiren) }
            return HoYoLABFixtures.retcode(1034)
        }
        let agents = (0..<22).map { AgentID(1261 + $0 * 10) }

        let read = await HoYoLABFixtures.client(server).readAgentBuilds(agents, for: HoYoLABFixtures.america)

        #expect(read.builds.map(\.agentID) == [AgentID(1261)])
        #expect(read.error == .captchaRequired(retcode: 1034))
        // Batch 1 succeeded, batch 2 hit 1034 and stopped before batch 3.
        #expect(server.requests.count == 2)
    }

    @Test func rejectingMultiIDBatchesShrinksToSingleAgentReadsWithNoError() async throws {
        let ratThiren = try Fixture.data("HoYoLAB/avatar-info-1261.json")
        let yuzuha = try Fixture.data("HoYoLAB/avatar-info-1411.json")
        let server = StubServer { request in
            let ids = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems?
                .filter { $0.name == "id_list[]" }.compactMap(\.value) ?? []
            if ids.count > 1 { return HoYoLABFixtures.retcode(-1) }
            if ids == ["1261"] { return .json(200, ratThiren) }
            if ids == ["1411"] { return .json(200, yuzuha) }
            var body = try! JSONSerialization.jsonObject(with: yuzuha) as! [String: Any]
            var data = body["data"] as! [String: Any]
            var list = data["avatar_list"] as! [[String: Any]]
            list[0]["id"] = Int(ids[0])!
            data["avatar_list"] = list
            body["data"] = data
            return .json(200, try! JSONSerialization.data(withJSONObject: body))
        }
        let agents = [AgentID(1261), AgentID(1411), AgentID(1011), AgentID(1021), AgentID(1031)]

        let read = await HoYoLABFixtures.client(server).readAgentBuilds(agents, for: HoYoLABFixtures.america)

        #expect(read.builds.map(\.agentID) == agents)
        #expect(read.error == nil)
        #expect(read.isComplete)
        // [5] fails -> [2] fails -> [1] ok, [1] ok -> effectiveBatchSize drops to 1, so [3] splits directly into 3 single requests (no size-3 failure!).
        let sizes = server.requests.map { request in
            URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems?
                .filter { $0.name == "id_list[]" }.count ?? 0
        }
        #expect(sizes == [5, 2, 1, 1, 1, 1, 1])
    }
}
