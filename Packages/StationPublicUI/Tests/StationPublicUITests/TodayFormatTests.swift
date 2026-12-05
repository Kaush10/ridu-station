import Foundation
import StationCore
import StationDesignKit
import Testing
@testable import StationPublicUI

struct TodayFormatTests {
    private let format = TodayFormat(zone: TimeZone(secondsFromGMT: -5 * 3600)!)

    @Test func headReadsBatteryWhileTheLipReportsAssault() async throws {
        let inputs = try await openScene(.today).inputs
        let instrument = try instrument(in: inputs)
        let head = format.batteryHead(instrument, in: inputs)
        #expect(head.quantity == "182")
        #expect(head.detail == "FULL 3:29 PM")
        #expect(head.reading?.state == .green)
        #expect(head.lip == .amber)

        let signedOut = try await openScene(.todaySignedOut).inputs
        let estimated = try self.instrument(in: signedOut)
        let estimatedHead = format.batteryHead(estimated, in: signedOut)
        #expect(estimatedHead.quantity == "≈214")
        #expect(estimatedHead.reading?.state == .amber)
    }

    @Test func headUsesCappedForecastOnlyWhenObserved() throws {
        let now = america(12, 4, 9, 41)
        let healthy = try inputs(battery: 182, fullAt: america(12, 4, 15, 27), readAt: now, now: now)
        let healthyHead = format.batteryHead(try instrument(in: healthy), in: healthy)
        #expect(healthyHead.quantity == "182")
        #expect(healthyHead.detail == "FULL 3:27 PM")
        #expect(healthyHead.lip == .green)

        let near = try inputs(battery: 218, fullAt: now.addingTimeInterval(132 * 60), readAt: now, now: now)
        let nearHead = format.batteryHead(try instrument(in: near), in: near)
        #expect(nearHead.quantity == "218")
        #expect(nearHead.detail == "FULL IN 2H12")
        #expect(nearHead.lip == .amber)

        let fullAt = now.addingTimeInterval(-432 * 60)
        let cobalt = try inputs(battery: 239, fullAt: fullAt, readAt: fullAt.addingTimeInterval(-360), now: now)
        let cobaltHead = format.batteryHead(try instrument(in: cobalt), in: cobalt)
        #expect(cobaltHead.quantity == nil)
        #expect(cobaltHead.detail == "BACKUP +24 EST")
        #expect(cobaltHead.lip == .cobalt)

        let longFullAt = now.addingTimeInterval(-52 * 3600)
        let crimson = try inputs(battery: 239, fullAt: longFullAt, readAt: longFullAt.addingTimeInterval(-360), now: now)
        let overdue = try instrument(in: crimson)
        let crimsonHead = format.batteryHead(overdue, in: crimson)
        #expect(crimsonHead.detail == "FULL 52H · +173 EST")
        #expect(crimsonHead.lip == .crimson)
        #expect(TodayFormat.cappedDuration(overdue) == "Full 52h")

        let firstReadAtCap = try inputs(battery: 240, fullAt: longFullAt, readAt: now, now: now)
        let unobserved = try instrument(in: firstReadAtCap)
        let unobservedHead = format.batteryHead(unobserved, in: firstReadAtCap)
        #expect(unobservedHead.detail == "FULL")
        #expect(unobservedHead.lip == .cobalt)
        #expect(TodayFormat.cappedDuration(unobserved) == "Full")
    }

    @Test func unlinkedHeadCanStillWarnAboutThePublicAssaultDeadline() throws {
        let now = america(12, 4, 9, 41)
        let opens = now.addingTimeInterval(-86_400)
        let closes = now.addingTimeInterval(19 * 3600)
        let endgame = CatalogEndgame(bosses: [], assaultLineups: [.init(opens: opens, closes: closes, bosses: [])], shiyuWindows: [])
        let catalog = try PublicCatalog(generatedAt: opens, agents: [], wEngines: [], bangboos: [], discSets: [], coming: [],
                                        codes: [], endgame: endgame)
        let cold = PublicInputs(now: now, catalog: catalog)
        let head = format.batteryHead(nil, in: cold)
        #expect(head.detail == "BATTERY UNAVAILABLE")
        #expect(head.lip == .amber)
        #expect(format.batteryHead(nil, in: PublicInputs(now: closes, catalog: catalog)).lip == .unlit)
        #expect(format.batteryHead(nil, in: PublicInputs(now: closes.addingTimeInterval(-86_400), catalog: catalog)).lip == .amber)
        #expect(format.batteryHead(nil, in: PublicInputs(now: closes.addingTimeInterval(-86_401), catalog: catalog)).lip == .unlit)
    }

    @Test func passClaimsAreShownOnlyOnTheObservedGameDay() throws {
        let now = america(12, 4, 9, 41)
        let expires = now.addingTimeInterval(18 * 86_400)
        for (claimed, label) in [(true, "Claimed today"), (false, "Unclaimed today")] {
            var inputs = try inputs(battery: 182, fullAt: now.addingTimeInterval(20_880), readAt: now, now: now,
                                    pass: .active(expiresAt: expires), claimed: claimed)
            let snapshot = try #require(inputs.today)
            let observed = try #require(TodayFormat.memberCard(snapshot, in: inputs))
            #expect(observed.days == "18 days left")
            #expect(observed.claim == label)
            inputs.now = now.addingTimeInterval(86_400)
            let expiredClaim = try #require(TodayFormat.memberCard(snapshot, in: inputs))
            #expect(expiredClaim.days == "17 days left")
            #expect(expiredClaim.claim == nil)
            inputs.now = expires
            #expect(TodayFormat.memberCard(snapshot, in: inputs) == nil)
        }
        let inactive = try inputs(battery: 182, fullAt: now.addingTimeInterval(20_880), readAt: now, now: now)
        #expect(TodayFormat.memberCard(try #require(inactive.today), in: inactive) == nil)
    }

    @Test func theReadoutLightsPipsOnlyOnAFreshRead() async throws {
        let fresh = TodayBoard(try await openScene(.today).inputs)
        #expect(TodayFormat.readout(fresh.readout) == "BAT 182/240")
        #expect(TodayFormat.pips(fresh.readout) == PublicReadoutPips(dailies: [true, true, true, false],
                                                                     weeklies: [true, false, false]))

        let signedOut = TodayBoard(try await openScene(.todaySignedOut).inputs)
        #expect(TodayFormat.readout(signedOut.readout) == "BAT ≈214/240")
        #expect(TodayFormat.pips(signedOut.readout) == nil)

        let coldStart = TodayBoard(try await openScene(.todayColdStart).inputs)
        #expect(TodayFormat.readout(coldStart.readout) == "BATTERY UNAVAILABLE")
        #expect(TodayFormat.pips(coldStart.readout) == nil)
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
        let full = now.addingTimeInterval(725)
        let next = now.addingTimeInterval(5)
        #expect(TodayFormat.nextCharge(next: next, full: full, now: now) == "+1 in 0:05")
        #expect(TodayFormat.nextCharge(next: next, full: full, now: now.addingTimeInterval(6)) == "+1 in 5:59")
        #expect(TodayFormat.nextCharge(next: next, full: full, now: full) == "Full")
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

    private func instrument(in inputs: PublicInputs) throws -> TodayBatteryInstrument {
        let source = try #require(inputs.today?.battery)
        let battery = try #require(TodayBoard(inputs).battery)
        return TodayBatteryInstrument(battery, source: source, now: inputs.now)
    }

    private func inputs(battery: Int, fullAt: Date, readAt: Date, now: Date, pass: TodaySnapshot.InterKnotPass = .inactive,
                        claimed: Bool? = nil) throws -> PublicInputs {
        var archive = PublicArchive()
        archive.profiles.upsert(fixtureRole, linkedAccount: fixtureAccount)
        try archive.recordToday(TodaySnapshot(
            uid: fixtureRole.uid, readAt: readAt,
            battery: BatteryReading(current: battery, max: 240, fullAt: fullAt, provenance: .live(readAt: readAt)),
            engagement: .init(current: 400, max: 400), scratchCard: .scratched, videoStore: .running,
            interKnotPass: pass, riduWeekly: nil, lostVoidBounty: nil, memberCardClaimedToday: claimed))
        return PublicInputs(now: now, account: .hoyolab(fixtureRole, fixtureAccount), archive: archive)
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

    @Test func withoutAnAccountTheKeyCopiesInsteadOfRedeeming() async throws {
        let codes = EventsBoard.codes(try await openScene(.todayColdStart).inputs)
        let card = try #require(TodayCodesCard(codes))
        #expect(card.key == .copy)
        #expect(card.codes == ["FINALITY34", "NEWERIDU34"])
        #expect(card.sendable.isEmpty)
        #expect(card.outcome == .none)

        let single = EventsBoard.Codes(new: Array(codes.new.prefix(1)), redeemed: [], expired: [],
                                       newPolychromes: 200, checkedAt: codes.checkedAt, uid: nil,
                                       region: codes.region, canRedeem: false)
        let oneCard = try #require(TodayCodesCard(single))
        #expect(oneCard.key == .copy)
        #expect(oneCard.codes == ["FINALITY34"])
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
