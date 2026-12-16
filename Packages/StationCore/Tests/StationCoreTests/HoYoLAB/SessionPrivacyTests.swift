import Foundation
import Testing
@testable import StationCore

/// The session cookie may leave the Keychain only inside a request to HoYoverse. It must not reach another host or the
/// URL cache on disk.
struct SessionPrivacyTests {
    /// `URLSession.shared` writes a stored request's headers to its cache on disk, the Cookie included. `no-store` is
    /// what keeps it from storing the request at all.
    @Test func everyRequestWithTheSessionOptsOutOfStorage() async throws {
        let server = StubServer { _ in HoYoLABFixtures.retcode(-100) }
        let client = HoYoLABFixtures.client(server)
        _ = try? await client.gameRoles()
        _ = try? await client.today(for: HoYoLABFixtures.america)
        _ = try? await client.signCheckIn()
        let code = try #require(CodeRedemption.Code(rawValue: "ZZZFIXTURE"))
        _ = await client.redeem(code, for: HoYoLABFixtures.america)

        #expect(Set(server.requests.map { $0.url.host() }) == [
            "api-account-os.hoyolab.com", "sg-act-public-api.hoyolab.com", "sg-public-api.hoyolab.com",
            "public-operation-nap.hoyoverse.com",
        ])
        for request in server.requests {
            #expect(request.header("Cookie") != nil)
            #expect(request.header("Cache-Control") == "no-store", "\(request.url.path())")
        }
    }

    @Test(arguments: ["https://example.com/note", "https://hoyolab.com.example.com/note", "https://nothoyolab.com/note",
                      "http://sg-act-public-api.hoyolab.com/note"])
    func aRedirectNeverCarriesTheSessionAwayFromHoYoverse(target: String) async throws {
        let server = StubServer { request in
            request.url.path().hasSuffix("/api/zzz/note") ? .redirect(to: target) : HoYoLABFixtures.json("note")
        }
        await #expect(throws: HoYoLABError.self) {
            try await HoYoLABFixtures.client(server).today(for: HoYoLABFixtures.america)
        }
        #expect(server.requests.map { $0.url.host() } == ["sg-act-public-api.hoyolab.com"])
    }

    @Test(arguments: ["https://sg-public-api.hoyolab.com/note", "https://public-operation-nap.hoyoverse.com/note"])
    func aRedirectBetweenHoYoverseHostsStillWorks(target: String) async throws {
        let server = StubServer { request in
            request.url.path().hasSuffix("/api/zzz/note") ? .redirect(to: target) : HoYoLABFixtures.json("note")
        }
        _ = try await HoYoLABFixtures.client(server).today(for: HoYoLABFixtures.america)
        #expect(server.requests.map(\.url.absoluteString).last == target)
    }
}
