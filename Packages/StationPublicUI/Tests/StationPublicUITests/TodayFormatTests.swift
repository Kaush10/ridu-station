import Foundation
import StationCore
import StationDesignKit
import Testing
@testable import StationPublicUI

struct TodayFormatTests {
    private let format = TodayFormat(zone: TimeZone(secondsFromGMT: -5 * 3600)!)

    @Test func headReadsBatteryWhileTheLipReportsAssault() async throws {
        let station = try await openScene(.today)
        let head = try status(station.inputs)
        #expect(head.mode == .battery)
        #expect(head.fact == "FULL 3:29 PM")
        #expect(head.reading.value == 182)
        #expect(head.reading.state == .green)
        #expect(head.dailiesDone == 3)
        #expect(head.lip == .amber)
        #expect(try status(station.inputs, mode: .pass).mode == .pass)

        let estimated = try status(try await openScene(.todaySignedOut).inputs)
        #expect(estimated.reading.value == 214)
        #expect(estimated.reading.state == .amber)
    }

    @Test func headFactNamesEachBatteryState() throws {
        let now = america(12, 4, 9, 41)
        let healthy = try status(try inputs(battery: 128, fullAt: america(12, 4, 20, 51), readAt: now, now: now))
        #expect(healthy.fact == "FULL 8:51 PM")
        #expect(healthy.reading.state == .green)
        #expect(healthy.lip == .green)

        let near = try status(try inputs(battery: 218, fullAt: now.addingTimeInterval(132 * 60), readAt: now, now: now))
        #expect(near.fact == "FULL IN 2H12")
        #expect(near.lip == .amber)

        let cobalt = try status(try cappedInputs(hoursSinceFull: 7.2, now: now))
        #expect(cobalt.fact == "BACKUP +24 EST")
        #expect(cobalt.reading.state == .cobalt)
        #expect(cobalt.lip == .cobalt)

        let crimson = try status(try cappedInputs(hoursSinceFull: 52, now: now))
        #expect(crimson.fact == "BACKUP +173 EST")
        #expect(crimson.reading.state == .crimson)
        #expect(crimson.lip == .crimson)

        let unobserved = try status(try inputs(battery: 240, fullAt: now.addingTimeInterval(-52 * 3600), readAt: now, now: now))
        #expect(unobserved.fact == "FULL")
        #expect(unobserved.lip == .cobalt)
    }

    @Test func headFactDropsEstimateToHoldFifteenCharacters() throws {
        let now = america(12, 4, 9, 41)
        // Backup gains one every 18 minutes, up to 2,400.
        let threeDigits = try status(try cappedInputs(hoursSinceFull: 999 * 0.3 + 0.1, now: now))
        #expect(threeDigits.fact == "BACKUP +999 EST")
        #expect(threeDigits.fact.count == 15)
        let fourDigits = try status(try cappedInputs(hoursSinceFull: 1_000 * 0.3 + 0.1, now: now))
        #expect(fourDigits.fact == "BACKUP +1,000")
        let full = try status(try cappedInputs(hoursSinceFull: 3_000, now: now))
        #expect(full.fact == "BACKUP +2,400")
        #expect(full.fact.count == 13)
    }

    @Test func theDrawerNamesEachBatteryState() throws {
        let now = america(12, 4, 9, 41)
        func detail(_ inputs: PublicInputs) throws -> [String] {
            let lines = format.batteryDetail(try instrument(in: inputs))
            return [lines?.line, lines?.note].compactMap { $0 }
        }
        let healthy = try inputs(battery: 128, fullAt: america(12, 4, 20, 51), readAt: now, now: now)
        #expect(try detail(healthy) == ["Full at 8:51 PM"])

        let near = try inputs(battery: 218, fullAt: america(12, 4, 11, 53), readAt: now, now: now)
        #expect(try detail(near) == ["11:53 AM", "then 3× slower"])

        let cobalt = try cappedInputs(hoursSinceFull: 7.2, now: now)
        #expect(try detail(cobalt) == ["Backup +24 est."])
        #expect(TodayFormat.cappedDuration(try instrument(in: cobalt)) == "Full 7h 12m")

        let crimson = try cappedInputs(hoursSinceFull: 52, now: now)
        #expect(try detail(crimson) == ["Backup +173 est."])
        #expect(TodayFormat.cappedDuration(try instrument(in: crimson)) == "Full 52h")

        let unobserved = try inputs(battery: 240, fullAt: now.addingTimeInterval(-52 * 3600), readAt: now, now: now)
        #expect(try detail(unobserved) == [])
        #expect(TodayFormat.cappedDuration(try instrument(in: unobserved)) == "Full")
    }

    @Test func headHistoryMapsTheLastTenGameDays() throws {
        let now = america(12, 14, 9, 41)
        // Dec 5 through Dec 13: nil leaves the day unobserved. Dec 8 pulls an S rank.
        let past: [Int?] = [400, 260, 0, 400, 260, nil, 400, 400, 400]
        var archive = try archive(past: past, today: 120, now: now)
        _ = archive.pulls.merge([pull(1, at: america(12, 8, 12, 0)), pull(2, at: america(12, 10, 12, 0))], for: fixtureRole.uid)
        let open = try status(PublicInputs(now: now, account: .hoyolab(fixtureRole, fixtureAccount), archive: archive))
        #expect(open.history == [.full, .partial, .unobserved, .milestone, .partial, .milestone, .full, .full, .full,
                                 .inProgress])

        archive = try self.archive(past: past, today: 400, now: now)
        let done = try status(PublicInputs(now: now, account: .hoyolab(fixtureRole, fixtureAccount), archive: archive))
        #expect(done.history.last == .full)

        _ = archive.pulls.merge([pull(3, at: america(12, 14, 8, 0))], for: fixtureRole.uid)
        let pulled = try status(PublicInputs(now: now, account: .hoyolab(fixtureRole, fixtureAccount), archive: archive))
        #expect(pulled.history.last == .milestone)

        archive = try self.archive(past: past, today: 120, now: now)
        _ = archive.pulls.merge([pull(3, at: america(12, 14, 8, 0))], for: fixtureRole.uid)
        let openPull = try status(PublicInputs(now: now, account: .hoyolab(fixtureRole, fixtureAccount), archive: archive))
        #expect(openPull.history.last == .inProgress)
    }

    @Test func headCountsTheDailiesDone() throws {
        let now = america(12, 4, 9, 41)
        for (engagement, scratched, done) in [(400, true, 3), (120, true, 2), (120, false, 1)] {
            var archive = PublicArchive()
            archive.profiles.upsert(fixtureRole, linkedAccount: fixtureAccount)
            try archive.recordToday(TodaySnapshot(
                uid: fixtureRole.uid, readAt: now,
                battery: BatteryReading(current: 128, max: 240, fullAt: now.addingTimeInterval(40_320),
                                        provenance: .live(readAt: now)),
                engagement: .init(current: engagement, max: 400), scratchCard: scratched ? .scratched : .available,
                videoStore: .running, interKnotPass: .inactive, riduWeekly: nil, lostVoidBounty: nil))
            let head = try status(PublicInputs(now: now, account: .hoyolab(fixtureRole, fixtureAccount), archive: archive))
            #expect(head.dailiesDone == done)
        }
    }

    @Test func unlinkedHeadCanStillWarnAboutThePublicAssaultDeadline() throws {
        let now = america(12, 4, 9, 41)
        let opens = now.addingTimeInterval(-86_400)
        let closes = now.addingTimeInterval(19 * 3600)
        let endgame = CatalogEndgame(bosses: [], assaultLineups: [.init(opens: opens, closes: closes, bosses: [])], shiyuWindows: [])
        let catalog = try PublicCatalog(generatedAt: opens, agents: [], wEngines: [], bangboos: [], discSets: [], coming: [],
                                        codes: [], endgame: endgame)
        func head(at date: Date) throws -> PublicHeadBatteryStatus {
            let inputs = PublicInputs(now: date, catalog: catalog)
            let readout = format.headReadout(TodayBoard(inputs), mode: .battery, in: inputs)
            guard case .battery(let status) = readout else { throw HeadMismatch(readout: readout) }
            return status
        }
        let cold = try head(at: now)
        #expect(cold.reading == nil)
        #expect(cold.quantity == nil)
        #expect(cold.detail == "BATTERY UNAVAILABLE")
        #expect(cold.lip == .amber)
        #expect(try head(at: closes).lip == .unlit)
        #expect(try head(at: closes.addingTimeInterval(-86_400)).lip == .amber)
        #expect(try head(at: closes.addingTimeInterval(-86_401)).lip == .unlit)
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

    private struct HeadMismatch: Error {
        let readout: PublicHeadReadout
    }

    private func status(_ inputs: PublicInputs, mode: PublicHeadTodayStatus.Mode = .battery) throws -> PublicHeadTodayStatus {
        let readout = format.headReadout(TodayBoard(inputs), mode: mode, in: inputs)
        guard case .today(let status) = readout else { throw HeadMismatch(readout: readout) }
        return status
    }

    private func instrument(in inputs: PublicInputs) throws -> TodayBatteryInstrument {
        try #require(TodayBatteryInstrument(TodayBoard(inputs), in: inputs))
    }

    private func pull(_ id: UInt64, at time: Date) -> PullRecord {
        PullRecord(id: PullID(rawValue: id), channel: .exclusive, itemID: 1091, name: "Ellen", kind: .agent, rarity: .s,
                   time: time)
    }

    /// A read taken just before the battery filled, `hoursSinceFull` ago.
    private func cappedInputs(hoursSinceFull: Double, now: Date) throws -> PublicInputs {
        let fullAt = now.addingTimeInterval(-hoursSinceFull * 3600)
        return try inputs(battery: 239, fullAt: fullAt, readAt: fullAt.addingTimeInterval(-360), now: now)
    }

    private func archive(past: [Int?], today: Int, now: Date) throws -> PublicArchive {
        var archive = PublicArchive()
        archive.profiles.upsert(fixtureRole, linkedAccount: fixtureAccount)
        for (index, engagement) in (past + [today]).enumerated() {
            guard let engagement else { continue }
            let readAt = now.addingTimeInterval(Double(index - past.count) * 86_400)
            try archive.recordToday(TodaySnapshot(
                uid: fixtureRole.uid, readAt: readAt,
                battery: BatteryReading(current: 128, max: 240, fullAt: readAt.addingTimeInterval(40_320),
                                        provenance: .live(readAt: readAt)),
                engagement: .init(current: engagement, max: 400), scratchCard: .scratched, videoStore: .running,
                interKnotPass: .inactive, riduWeekly: nil, lostVoidBounty: nil))
        }
        return archive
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
