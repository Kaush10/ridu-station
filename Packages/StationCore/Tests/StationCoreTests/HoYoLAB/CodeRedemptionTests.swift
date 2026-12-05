import Foundation
import Testing
@testable import StationCore

struct CodeRedemptionTransitionTests {
    let now = HoYoLABFixtures.fixtureNow
    let linked = CodeRedemption(accountLinked: true)
    let unlinked = CodeRedemption(accountLinked: false)

    func after(_ events: [CodeRedemption.Event], from start: CodeRedemption) -> CodeRedemption {
        events.reduce(start) { $0.on($1) }
    }

    @Test func startsReadyOnlyWithALinkedAccount() {
        #expect(linked.phase == .ready)
        #expect(unlinked.phase == .unlinkedCopyOnly)
        #expect(linked.canSend)
        #expect(!unlinked.canSend)
    }

    @Test func youTapRedeemSendsOnlyFromReadyCaptchaOrFailed() {
        #expect(linked.on(.youTapRedeem).phase == .redeeming)
        #expect(unlinked.on(.youTapRedeem).phase == .unlinkedCopyOnly)
        #expect(after([.youTapRedeem, .youTapRedeem], from: linked).phase == .redeeming)
        let captcha = after([.youTapRedeem, .serverAnswered(.captchaRequired)], from: linked)
        #expect(captcha.phase == .captchaRequired)
        #expect(captcha.on(.youTapRedeem).phase == .redeeming)
        let failed = after([.youTapRedeem, .serverAnswered(.failed(.offline))], from: linked)
        #expect(failed.phase == .failed(.offline))
        #expect(failed.on(.youTapRedeem).phase == .redeeming)
    }

    @Test(arguments: [
        (CodeRedemption.Answer.redeemed, CodeRedemption.Phase.redeemed),
        (.alreadyRedeemed, .alreadyRedeemed),
        (.expired, .expired),
        (.invalid, .invalid),
        (.ineligible, .ineligible),
    ])
    func finalAnswersNeverChange(answer: CodeRedemption.Answer, phase: CodeRedemption.Phase) {
        let done = after([.youTapRedeem, .serverAnswered(answer)], from: linked)
        #expect(done.phase == phase)
        let poked = after([.youTapRedeem, .serverAnswered(.redeemed), .accountUnlinked, .accountLinked,
                           .clockTicked(now.addingTimeInterval(600))], from: done)
        #expect(poked.phase == phase)
        #expect(!poked.canSend)
    }

    @Test func cooldownBlocksRedeemUntilItEnds() {
        let until = now.addingTimeInterval(5)
        let cooling = after([.youTapRedeem, .serverAnswered(.rateLimited(until: until))], from: linked)
        #expect(cooling.phase == .rateLimited(until: until))
        #expect(cooling.on(.youTapRedeem).phase == .rateLimited(until: until))
        #expect(cooling.on(.clockTicked(now.addingTimeInterval(4))).phase == .rateLimited(until: until))
        #expect(cooling.on(.clockTicked(until)).phase == .ready)
    }

    @Test func sessionExpiryWaitsForANewLink() {
        let expired = after([.youTapRedeem, .serverAnswered(.sessionExpired)], from: linked)
        #expect(expired.phase == .sessionExpired)
        #expect(expired.on(.youTapRedeem).phase == .sessionExpired)
        #expect(expired.on(.accountLinked).phase == .ready)
    }

    @Test func unlinkingFallsBackToCopyOnlyEvenMidRequest() {
        #expect(linked.on(.accountUnlinked).phase == .unlinkedCopyOnly)
        let midRequest = after([.youTapRedeem, .accountUnlinked], from: linked)
        #expect(midRequest.phase == .redeeming)
        #expect(midRequest.on(.serverAnswered(.failed(.offline))).phase == .unlinkedCopyOnly)
        #expect(midRequest.on(.serverAnswered(.redeemed)).phase == .redeemed)
        #expect(unlinked.on(.accountLinked).phase == .ready)
    }
}

struct CodeRedemptionClientTests {
    let code = CodeRedemption.Code(rawValue: "  zzz2026fixture ")!

    @Test func codesAreTrimmedUppercasedAndValidated() {
        #expect(code.rawValue == "ZZZ2026FIXTURE")
        #expect(CodeRedemption.Code(rawValue: "AB") == nil)
        #expect(CodeRedemption.Code(rawValue: "ZZZ 2026") == nil)
        #expect(CodeRedemption.Code(rawValue: "ZZZ-2026") == nil)
    }

    @Test func sendsTheExactRedemptionQuery() async throws {
        let server = StubServer { _ in .json(#"{"retcode":0,"message":"OK","data":{"msg":"Redeemed successfully"}}"#) }
        let answer = await HoYoLABFixtures.client(server).redeem(code, for: HoYoLABFixtures.america)
        #expect(answer == .redeemed)
        let request = try #require(server.requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://public-operation-nap.hoyoverse.com/common/apicdkey/api/webExchangeCdkeyHyl"
            + "?cdkey=ZZZ2026FIXTURE&game_biz=nap_global&lang=en&region=prod_gf_us&t=1796395260000&uid=1000000042")
        #expect(request.header("Cookie")?.contains("cookie_token_v2=fixture-cookie-token") == true)
    }

    @Test(arguments: [
        (-2017, CodeRedemption.Answer.alreadyRedeemed),
        (-2018, .alreadyRedeemed),
        (-2001, .expired),
        (-2003, .invalid),
        (-2004, .invalid),
        (-2006, .invalid),
        (-2014, .invalid),
        (-1065, .invalid),
        (-2011, .ineligible),
        (-2021, .ineligible),
        (-2008, .ineligible),
        (-1073, .ineligible),
        (-2016, .rateLimited(until: HoYoLABFixtures.fixtureNow.addingTimeInterval(5))),
        (-110, .rateLimited(until: HoYoLABFixtures.fixtureNow.addingTimeInterval(60))),
        (-1071, .sessionExpired),
        (-100, .sessionExpired),
        (1034, .captchaRequired),
        (-9999, .failed(.decodeError)),
    ])
    func mapsRedemptionRetcodes(retcode: Int, answer: CodeRedemption.Answer) async {
        let server = StubServer { _ in HoYoLABFixtures.retcode(retcode) }
        #expect(await HoYoLABFixtures.client(server).redeem(code, for: HoYoLABFixtures.america) == answer)
    }

    @Test func offlineIsARetryableFailure() async {
        let server = StubServer { _ in .failure(.notConnectedToInternet) }
        #expect(await HoYoLABFixtures.client(server).redeem(code, for: HoYoLABFixtures.america) == .failed(.offline))
    }
}
