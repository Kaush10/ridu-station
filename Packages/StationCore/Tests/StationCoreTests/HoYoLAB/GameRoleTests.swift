import Foundation
import Testing
@testable import StationCore

struct GameRoleTests {
    @Test func mainlandUIDIsExcludedEvenIfTheRoleSaysAmerica() async throws {
        let server = StubServer { _ in
            .json(200, Data("""
            {"retcode":0,"data":{"list":[
                {"game_biz":"nap_global","region":"prod_gf_us","game_uid":"10000042","nickname":"CN","level":60},
                {"game_biz":"nap_global","region":"prod_gf_us","game_uid":"1000000042","nickname":"US","level":60}
            ]}}
            """.utf8))
        }
        let roles = try await HoYoLABFixtures.client(server).gameRoles()
        #expect(roles.map(\.nickname) == ["US"])
    }

    @Test func discoversEveryZZZServerRoleAndSkipsUnknownRegions() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("game-roles") }
        let roles = try await HoYoLABFixtures.client(server).gameRoles()
        #expect(roles.map(\.uid.rawValue) == ["1000000042", "1300000042"])
        #expect(roles.map(\.region) == [.america, .asia])
        #expect(roles.map(\.nickname) == ["Proxy", "Proxy"])
        #expect(roles.map(\.level) == [60, 38])
        #expect(server.requests.map(\.url.absoluteString) ==
            ["https://api-account-os.hoyolab.com/binding/api/getUserGameRolesByCookie?game_biz=nap_global"])
    }
}
