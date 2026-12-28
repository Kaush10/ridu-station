import Foundation
import Testing
@testable import StationCore

struct RosterTests {
    @Test func conflictingDuplicateAgentsCannotOverwriteTheRoster() async throws {
        let fixture = try Fixture.text("HoYoLAB/avatar-basic.json")
        let payload = fixture.replacingOccurrences(of: #""id":1011"#, with: #""id":1261"#)
        let server = StubServer { _ in .json(payload) }
        await #expect(throws: HoYoLABError.decodeError) {
            try await HoYoLABFixtures.client(server).agents(for: HoYoLABFixtures.america)
        }
    }

    @Test func anInvalidRosterLevelCannotPenalizeEverySquadMember() async throws {
        let fixture = try Fixture.text("HoYoLAB/avatar-basic.json")
        let payload = fixture.replacingOccurrences(of: #""level":1,"#, with: #""level":999,"#)
        let server = StubServer { _ in .json(payload) }
        let agents = try await HoYoLABFixtures.client(server).agents(for: HoYoLABFixtures.america)
        var roster = AgentRoster()
        roster.recordAgents(agents, readAt: StoreFixtures.now)
        let restored = try JSONDecoder().decode(AgentRoster.self, from: JSONEncoder().encode(roster))
        let room = EndgameTeamAllocator.Encounter(id: "1", profile: .init())
        let result = try EndgameTeamAllocator().allocate(roster: restored, encounters: [room])
        let team = try #require(result.options.first?.teams.first)
        #expect(team.breakdown.reasons.filter { $0.kind == .underleveled }.map(\.points) == [-40])
    }

    @Test func readsTheAgentRoster() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("avatar-basic") }
        let agents = try await HoYoLABFixtures.client(server).agents(for: HoYoLABFixtures.america)
        #expect(agents == [
            HoYoLABAgentSummary(id: AgentID(1261), name: "\u{4a}ane", level: 60, mindscape: 1, rarity: .s,
                                attribute: .physical, specialty: .anomaly),
            HoYoLABAgentSummary(id: AgentID(1011), name: "Anby", level: 20, mindscape: 0, rarity: .a,
                                attribute: .electric, specialty: .stun),
            HoYoLABAgentSummary(id: AgentID(1999), name: "Newcomer", level: 1, mindscape: 0, rarity: .s,
                                attribute: nil, specialty: nil),
        ])
        #expect(server.requests.map(\.url.absoluteString) == [
            "https://sg-act-public-api.hoyolab.com/event/game_record_zzz/api/zzz/avatar/basic?role_id=1000000042&server=prod_gf_us",
        ])
    }

    @Test func readsBangboos() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("buddy-info") }
        let bangboos = try await HoYoLABFixtures.client(server).bangboos(for: HoYoLABFixtures.america)
        #expect(bangboos == [
            HoYoLABBangboo(id: 53001, name: "Penguinboo", rarity: .a, level: 60, rank: 5),
            HoYoLABBangboo(id: 54013, name: "Plugboo", rarity: .s, level: 60, rank: 1),
        ])
        #expect(server.requests.first?.url.path() == "/event/game_record_zzz/api/zzz/buddy/info")
    }

    @Test func readsTheStatsCard() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("index") }
        let stats = try await HoYoLABFixtures.client(server).accountStats(for: HoYoLABFixtures.america)
        #expect(stats == HoYoLABAccountStats(activeDays: 540, agentsOwned: 36, bangboosOwned: 24, achievements: 812,
                                             shiyuFrontiers: 7, reputation: "Lv. 60"))
    }

    @Test func preservesTheIndexAvatarAcrossArchiveEncoding() async throws {
        let avatar = "https://art.fixture.invalid/profile.png"
        let server = StubServer { _ in
            let fixture = try! Fixture.data("HoYoLAB/index.json")
            let response = String(decoding: fixture, as: UTF8.self)
                .replacingOccurrences(of: #""cur_head_icon_url":"""#, with: #""cur_head_icon_url":"\#(avatar)""#)
            return .json(response)
        }
        let stats = try await HoYoLABFixtures.client(server).accountStats(for: HoYoLABFixtures.america)
        let encoded = try JSONEncoder().encode(stats)
        let archived = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(archived["avatarURL"] as? String == avatar)
        #expect(try JSONDecoder().decode(HoYoLABAccountStats.self, from: encoded) == stats)
    }
}
