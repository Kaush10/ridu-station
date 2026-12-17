import Foundation
@testable import StationCore

enum HoYoLABFixtures {
    static let fixtureNow = ISO8601DateFormatter().date(from: "2026-12-04T09:41:00-05:00")!
    static let america = GameRole(uid: GameUID(rawValue: "1000000042")!, region: .america, nickname: "Proxy", level: 60)
    static let jar = HoYoLABCookieJar(cookieHeader:
        "ltoken_v2=fixture-ltoken; ltuid_v2=200000042; cookie_token_v2=fixture-cookie-token; account_mid_v2=fixture-mid")!

    static func time(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    static func json(_ name: String) -> StubReply {
        .json(200, try! Fixture.data("HoYoLAB/\(name).json"))
    }

    static func retcode(_ code: Int, message: String = "fixture") -> StubReply {
        .json(#"{"retcode":\#(code),"message":"\#(message)","data":null}"#)
    }

    static func client(_ server: StubServer, now: Date = fixtureNow,
                       buildRequestPause: Duration = .zero,
                       retryPolicy: HTTPRetryPolicy = .none,
                       circuitBreaker: HostCircuitBreaker<HoYoLABError>? = nil) -> HoYoLABPublicClient {
        HoYoLABPublicClient(session: server.session, jar: jar, now: { now },
                            dynamicSecret: HoYoLABDynamicSecret(now: { now }, nonce: { 0x0A1B2C }),
                            buildRequestPause: buildRequestPause,
                            retryPolicy: retryPolicy,
                            circuitBreaker: circuitBreaker)
    }

    static func endpoint(_ request: RecordedRequest) -> String {
        request.url.host()! + request.url.path()
    }
}
