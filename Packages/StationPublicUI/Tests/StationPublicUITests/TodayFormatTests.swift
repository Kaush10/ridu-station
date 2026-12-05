import Foundation
import StationCore
import StationDesignKit
import Testing
@testable import StationPublicUI

struct TodayFormatTests {
    private let format = TodayFormat(zone: TimeZone(secondsFromGMT: -5 * 3600)!)

    @Test func theReadoutLightsPipsOnlyOnAFreshRead() async throws {
        let fresh = TodayBoard(try await openScene(.today).inputs)
        #expect(TodayFormat.readout(fresh.readout) == "BAT 182/240")
        #expect(TodayFormat.pips(fresh.readout) == PublicReadoutPips(dailies: [true, true, true, false],
                                                                     weeklies: [true, false, false]))

        let signedOut = TodayBoard(try await openScene(.todaySignedOut).inputs)
        #expect(TodayFormat.readout(signedOut.readout) == "BAT ≈214/240")
        #expect(TodayFormat.pips(signedOut.readout) == nil)

        let coldStart = TodayBoard(try await openScene(.todayColdStart).inputs)
        #expect(TodayFormat.readout(coldStart.readout) == "6 EVENTS · 2 CODES")
        #expect(TodayFormat.pips(coldStart.readout) == nil)
        #expect(TodayFormat.readout(.catalog(events: 1, codes: 0)) == "1 EVENT")
    }

    @Test func clockTimesReadAsPaperDrawsThem() {
        #expect(format.time(america(12, 4, 15, 29)) == "3:29 PM")
        #expect(format.time(america(12, 5, 0, 5)) == "12:05 AM")
        #expect(format.hour(america(12, 5, 4, 0)) == "4 AM")
        #expect(format.hour(america(12, 5, 4, 30)) == "4:30 AM")
        #expect(format.weekdayTime(america(12, 7, 4, 0)) == "Mon 4:00 AM")
        #expect(format.weekdayMonthDay(america(1, 8, 2, 59, 59, year: 2027)) == "Fri Jan 8")
        #expect(format.monthDay(america(12, 2, 15, 0)) == "Dec 2")
        #expect(TodayFormat.title(of: day("2026-12-01")) == "Tuesday, Dec 1")
    }

    @Test func spansReadAsPaperDrawsThem() {
        let now = america(12, 4, 9, 41)
        #expect(TodayFormat.ticker(america(12, 4, 9, 47).timeIntervalSince(now)) == "6:00")
        #expect(TodayFormat.ticker(41.2) == "0:42")
        #expect(TodayFormat.ticker(3_725) == "1:02:05")
        #expect(TodayFormat.span(america(12, 7, 4, 0).timeIntervalSince(now)) == "2d 18h")
        #expect(TodayFormat.span(20 * 60) == "20m")
        #expect(TodayFormat.closesIn(america(12, 5, 4, 0).timeIntervalSince(now)) == ("19", " h"))
        #expect(TodayFormat.closesIn(america(12, 4, 10, 29).timeIntervalSince(now)) == ("48", " m"))
        #expect(TodayFormat.hoursMinutes(america(12, 4, 14, 41).timeIntervalSince(now)) == ("5", "0"))
        #expect(TodayFormat.cappedFor(48 * 60) == "48 min")
        #expect(TodayFormat.cappedFor(72 * 60) == "1 h 12 min")
        #expect(TodayFormat.left(america(12, 8, 3, 59, 59).timeIntervalSince(now)) == "3d")
    }

    @Test func eventCardsLeadWithACountedReward() async throws {
        let inputs = try await openScene(.today).inputs
        let rail = TodayBoard(inputs).activeNow.rail
        #expect(rail.map { TodayFormat.cardDetail($0, now: inputs.now) } == [
            "34d left · 4 rewards", "4d left · 10 Master Tapes", "34d left · 3 rewards", "34d left · 3 rewards",
            "11d left · Claimed", "18d left · Claimed",
        ])
    }

    @Test func theStripFilesEachWeekUnderItsSunday() async throws {
        let activity = try #require(TodayBoard(try await openScene(.today).inputs).activity)
        let months = TodayFormat.months(activity.weeks(18), style: .strip)

        #expect(months.map(\.name) == ["Aug", "Sep", "Oct", "Nov", "Dec"])
        #expect(months.map(\.columns.count) == [4, 4, 4, 5, 1])
        let thisWeek = try #require(months.last?.columns.first)
        #expect(thisWeek.map { $0?.id } == ["2026-11-30", "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", nil, nil])
        #expect(thisWeek[1] == ActivityDay(id: "2026-12-01", level: .full, milestone: true))
        #expect(thisWeek[4]?.isToday == true)
        let november = months[3].columns.flatMap { $0 }.compactMap { $0 }
        #expect(november.first { $0.id == "2026-11-28" }?.level == .unobserved)
        #expect(november.first { $0.id == "2026-11-25" }?.level == .partial)
    }

    @Test func theCalendarSplitsAWeekAtTheFirst() async throws {
        let activity = try #require(TodayBoard(try await openScene(.today).inputs).activity)
        let months = TodayFormat.months(activity.weeks(27), style: .calendar)

        #expect(months.map(\.name) == ["Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"])
        #expect(months.map(\.columns.count) == [5, 5, 6, 5, 5, 6, 1])
        #expect(months[0].columns[4].map { $0?.id } == ["2026-06-29", "2026-06-30", nil, nil, nil, nil, nil])
        #expect(months[1].columns[0].map { $0?.id } == [nil, nil, "2026-07-01", "2026-07-02", "2026-07-03", "2026-07-04",
                                                        "2026-07-05"])
    }
}

struct TodayCodesCardTests {
    @Test func redeemSendsEachCodeAndTheResultLandsOnTheCard() async throws {
        let station = try await openScene(.today)
        let card = try #require(TodayCodesCard(EventsBoard.codes(station.inputs)))
        #expect(card.count == 2)
        #expect(card.polychromes == 300)
        #expect(card.key == .redeem)
        #expect(card.outcome == .none)
        #expect(card.sendable.map(\.rawValue) == ["FINALITY34", "NEWERIDU34"])

        for code in card.sendable { await station.redeem(code) }

        let settled = try #require(TodayCodesCard(EventsBoard.codes(station.inputs)))
        #expect(settled.count == 2)
        #expect(settled.key == .done(redeemed: 2))
        #expect(settled.outcome == .success)
        #expect(settled.sendable.isEmpty)
        #expect(TodayBoard(station.inputs).activeNow.codes == nil)
    }

    @Test func withoutAnAccountTheKeySendsNothing() async throws {
        let card = try #require(TodayCodesCard(EventsBoard.codes(try await openScene(.todayColdStart).inputs)))
        #expect(card.key == .redeem)
        #expect(card.sendable.isEmpty)
    }

    @Test func aPauseFromHoYoLABChangesTheKey() throws {
        let until = america(12, 4, 9, 42)
        let sent = CodeRedemption(accountLinked: true).on(.youTapRedeem)
        func card(_ answers: [CodeRedemption.Answer?]) throws -> TodayCodesCard {
            let codes = answers.enumerated().map { index, answer in
                EventsBoard.Code(code: "CODE\(index)", rewards: [], expires: nil,
                                 status: .new(answer.map { sent.on(.serverAnswered($0)) } ?? sent))
            }
            return try #require(TodayCodesCard(EventsBoard.Codes(
                new: codes, redeemed: [], expired: [], newPolychromes: 0, checkedAt: until,
                uid: fixtureRole.uid, region: .america, canRedeem: true)))
        }

        #expect(try card([nil, .redeemed]).key == .redeeming)
        #expect(try card([.rateLimited(until: until), .redeemed]).key == .wait(until: until))
        #expect(try card([.rateLimited(until: until), .redeemed]).outcome == .warning)
        #expect(try card([.captchaRequired]).key == .retry)
        #expect(try card([.captchaRequired]).outcome == .error)
        #expect(try card([.sessionExpired, .redeemed]).key == .signIn)
        #expect(try card([.alreadyRedeemed, .expired]).key == .done(redeemed: 1))
        #expect(try card([.alreadyRedeemed, .expired]).outcome == .warning)
    }
}
