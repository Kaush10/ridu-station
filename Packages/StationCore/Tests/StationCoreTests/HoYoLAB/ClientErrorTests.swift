import Foundation
import Testing
@testable import StationCore

struct ClientErrorTests {
    @Test func invalidEnvelopeKeyCannotExpireTheSession() async {
        let body = Data(#"{"retcode":-100,""#.utf8) + Data([0xFF]) + Data(#"":0}"#.utf8)
        let server = StubServer { _ in .json(200, body) }
        await #expect(throws: HoYoLABError.decodeError) {
            try await HoYoLABFixtures.client(server).today(for: HoYoLABFixtures.america)
        }
    }

    @Test(arguments: [
        (-100, HoYoLABError.sessionExpired(retcode: -100)),
        (-101, .sessionExpired(retcode: -101)),
        (10001, .sessionExpired(retcode: 10001)),
        (10102, .chroniclePrivate(retcode: 10102)),
        (10104, .chroniclePrivate(retcode: 10104)),
        (1034, .captchaRequired(retcode: 1034)),
        (10035, .captchaRequired(retcode: 10035)),
        (-110, .rateLimited),
        (10101, .rateLimited),
        (10041, .rateLimited),
        (-1, .decodeError),
    ])
    func retcodesBecomeTypedErrors(retcode: Int, expected: HoYoLABError) async {
        let server = StubServer { _ in HoYoLABFixtures.retcode(retcode) }
        await #expect(throws: expected) {
            try await HoYoLABFixtures.client(server).today(for: HoYoLABFixtures.america)
        }
    }

    @Test(arguments: [
        (StubReply.json("{}", status: 429), HoYoLABError.rateLimited),
        (.json("{}", status: 503), .maintenance(endsAt: nil)),
        (.json("{}", status: 500), .httpError(500)),
        (.json("<html>not json</html>"), .decodeError),
        (.json(#"{"retcode":0,"message":"OK","data":{"energy":"surprise"}}"#), .decodeError),
        (.failure(.notConnectedToInternet), .offline),
        (.failure(.timedOut), .offline),
        (.failure(.cancelled), .cancelled),
        (.failure(.secureConnectionFailed), .httpError(URLError.Code.secureConnectionFailed.rawValue)),
    ])
    func transportFailuresBecomeTypedErrors(reply: StubReply, expected: HoYoLABError) async {
        let server = StubServer { _ in reply }
        await #expect(throws: expected) {
            try await HoYoLABFixtures.client(server).today(for: HoYoLABFixtures.america)
        }
    }

    @Test func everyReadCarriesTheSignedHoYoLABHeaders() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("note") }
        _ = try await HoYoLABFixtures.client(server).today(for: HoYoLABFixtures.america)
        let request = try #require(server.requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString ==
            "https://sg-act-public-api.hoyolab.com/event/game_record_zzz/api/zzz/note?role_id=1000000042&server=prod_gf_us")
        #expect(request.header("DS") == "1796395260,0a1b2c,b69ac2381695bc506210795a20d05bb0")
        #expect(request.header("x-rpc-app_version") == "1.5.0")
        #expect(request.header("x-rpc-client_type") == "5")
        #expect(request.header("x-rpc-language") == "en-us")
        #expect(request.header("Referer") == "https://act.hoyolab.com/")
        #expect(request.header("Origin") == "https://act.hoyolab.com")
        #expect(request.header("Cookie") ==
            "ltoken_v2=fixture-ltoken; ltuid_v2=200000042; cookie_token_v2=fixture-cookie-token; account_mid_v2=fixture-mid")
        #expect(request.header("x-rpc-signgame") == nil)
    }
}
