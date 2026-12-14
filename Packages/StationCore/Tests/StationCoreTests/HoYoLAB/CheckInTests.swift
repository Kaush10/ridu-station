import Foundation
import Testing
@testable import StationCore

struct CheckInTests {
    @Test func readsTodaysCheckInWithItsRewards() async throws {
        let server = StubServer { request in
            request.url.path().hasSuffix("/info") ? HoYoLABFixtures.json("checkin-info") : HoYoLABFixtures.json("checkin-home")
        }
        let checkIn = try await HoYoLABFixtures.client(server).checkIn()
        #expect(checkIn.signedToday == false)
        #expect(checkIn.totalDays == 3)
        #expect(checkIn.rewards.count == 5)
        #expect(checkIn.todaysReward == CheckIn.Reward(name: "W-Engine Power Supply", count: 3))
        #expect(server.requests.map(\.url.absoluteString) == [
            "https://sg-public-api.hoyolab.com/event/luna/zzz/os/info?act_id=e202406031448091&lang=en-us",
            "https://sg-public-api.hoyolab.com/event/luna/zzz/os/home?act_id=e202406031448091&lang=en-us",
        ])
        #expect(server.requests.allSatisfy { $0.header("x-rpc-signgame") == "zzz" })
    }

    @Test func artworkAndMissedRewardsComeFromTheCalendar() async throws {
        let icon = "https://act-webstatic.hoyoverse.com/reward.png"
        let item = #"{"name":"Dennies","cnt":3000,"icon":"\#(icon)"}"#
        let awards = Array(repeating: item, count: 30) + [#"{"name":"Logs","cnt":2,"icon":"http://example.org/log.png"}"#]
        let list = awards.joined(separator: ",")
        for makeup in [true, false] {
            let server = StubServer { request in
                if request.url.path().hasSuffix("/info") {
                    return .json(#"{"retcode":0,"message":"OK","data":{"total_sign_day":24,"today":"2026-12-30","is_sign":false}}"#)
                }
                return .json(#"{"retcode":0,"message":"OK","data":{"month":12,"resign":\#(makeup),"awards":[\#(list)]}}"#)
            }
            let checkIn = try await HoYoLABFixtures.client(server).checkIn()
            #expect(checkIn.todaysReward?.icon?.absoluteString == icon)
            #expect(checkIn.rewards.last == .init(name: "Logs", count: 2))
            #expect(checkIn.lastReachableDay == (makeup ? nil : 26))
        }
    }

    @Test func rewardsCachedBeforeArtworkStillDecode() throws {
        let data = Data(#"{"name":"Polychromes","count":20}"#.utf8)
        #expect(try JSONDecoder().decode(CheckIn.Reward.self, from: data) == .init(name: "Polychromes", count: 20))
    }

    @Test func checkInStillReadsWhenRewardsAreMissing() async throws {
        let server = StubServer { request in
            request.url.path().hasSuffix("/info") ? HoYoLABFixtures.json("checkin-info") : HoYoLABFixtures.retcode(-1)
        }
        let checkIn = try await HoYoLABFixtures.client(server).checkIn()
        #expect(checkIn.totalDays == 3)
        #expect(checkIn.rewards.isEmpty)
        #expect(checkIn.todaysReward == nil)
    }

    @Test func signPostsTheActivityAndReportsTheOutcome() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("checkin-sign") }
        #expect(try await HoYoLABFixtures.client(server).signCheckIn() == .signed)
        let request = try #require(server.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://sg-public-api.hoyolab.com/event/luna/zzz/os/sign?lang=en-us")
        #expect(String(decoding: request.body, as: UTF8.self) == #"{"act_id":"e202406031448091"}"#)
        #expect(request.header("x-rpc-signgame") == "zzz")
        #expect(request.header("DS") != nil)
    }

    @Test func signRecognisesAlreadySignedAndCaptcha() async throws {
        let signed = StubServer { _ in HoYoLABFixtures.retcode(-5003) }
        #expect(try await HoYoLABFixtures.client(signed).signCheckIn() == .alreadySigned)
        let risky = StubServer { _ in HoYoLABFixtures.json("checkin-sign-captcha") }
        await #expect(throws: HoYoLABError.captchaRequired(retcode: 5001)) {
            try await HoYoLABFixtures.client(risky).signCheckIn()
        }
        let expired = StubServer { _ in HoYoLABFixtures.retcode(-100) }
        await #expect(throws: HoYoLABError.sessionExpired(retcode: -100)) {
            try await HoYoLABFixtures.client(expired).signCheckIn()
        }
    }
}
