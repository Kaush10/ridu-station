import Foundation
import Testing
@testable import StationCore

struct PolychromeLedgerTests {
    @Test func readsTheMonthWithItsSources() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("ledger-month-info") }
        let ledger = await HoYoLABFixtures.client(server).polychromeLedger(for: HoYoLABFixtures.america)
        let december = try #require(PolychromeLedger.MonthID(year: 2026, month: 12))
        #expect(ledger == .available(.init(
            month: december, polychromes: 3140, masterTapes: 4, boopons: 12,
            sources: [
                .init(kind: .dailyActivity, amount: 1120, percent: 36),
                .init(kind: .events, amount: 980, percent: 31.21),
                .init(kind: .shiyu, amount: 540, percent: 17),
                .init(kind: .mail, amount: 500, percent: 16),
            ],
            availableMonths: [PolychromeLedger.MonthID(year: 2026, month: 10)!, PolychromeLedger.MonthID(year: 2026, month: 11)!,
                              december])))
        let request = try #require(server.requests.first)
        #expect(request.url.absoluteString ==
            "https://sg-public-api.hoyolab.com/event/nap_ledger/month_info?uid=1000000042&region=prod_gf_us&month=")
    }

    @Test func asksForAChosenMonth() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("ledger-month-info") }
        _ = await HoYoLABFixtures.client(server).polychromeLedger(for: HoYoLABFixtures.america,
                                                                  month: PolychromeLedger.MonthID(year: 2026, month: 11))
        #expect(server.requests.first?.query("month") == "202611")
    }

    @Test(arguments: [
        (StubReply.json(#"{"retcode":0,"message":"OK","data":null}"#), PolychromeLedger.unavailable(.noData)),
        (.json(#"{"retcode":-1,"message":"activity not open","data":null}"#), .unavailable(.notOffered(retcode: -1))),
        (.json(#"{"retcode":-100,"message":"Please login","data":null}"#), .unavailable(.request(.sessionExpired(retcode: -100)))),
        (.failure(.notConnectedToInternet), .unavailable(.request(.offline))),
        (.json("{}", status: 502), .unavailable(.request(.httpError(502)))),
    ])
    func failsHonestly(reply: StubReply, expected: PolychromeLedger) async {
        let server = StubServer { _ in reply }
        #expect(await HoYoLABFixtures.client(server).polychromeLedger(for: HoYoLABFixtures.america) == expected)
    }
}
