import Foundation
import Testing
@testable import StationCore

struct GameRoleTests {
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
