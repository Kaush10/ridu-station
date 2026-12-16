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
    @Test func theCardGoesFromCodesToClaimToWhatTheyPaid() async throws {
        let station = try await openScene(.today)
        let codes = EventsBoard.codes(station.inputs)
        let card = try #require(TodayCodesCard(codes))
        #expect(card.status == .ready)
        #expect(card.polychromes == 300)
        #expect("\(card.titleCount) \(card.title)" == "2 new codes")
        #expect(card.detail == "Ready to redeem")

        station.redeemQueue.spacing = .zero
        await station.redeemQueue.runCeremony(codes: codes.sendableEntries, version: nil, with: station)

        let settled = try #require(TodayCodesCard(EventsBoard.codes(station.inputs)))
        let receipt = try CodeReceipt(#require(station.redeemQueue.ceremony))
        #expect(receipt.model.tickets.map(receipt.status) == ["Redeemed", "Already used"])
        #expect(settled.polychromes == receipt.amount)
        #expect(settled.status == .done(redeemed: 1))
        #expect(settled.polychromes == 200)
        #expect("\(settled.titleCount) \(settled.title)" == "1 code redeemed")
        #expect(TodayBoard(station.inputs).activeNow.codes == nil)
    }

    @Test func withoutAnAccountTheCardOffersCopying() async throws {
        let codes = EventsBoard.codes(try await openScene(.todayColdStart).inputs)
        let card = try #require(TodayCodesCard(codes))
        #expect(card.count == 2)
        #expect(card.status == .copy)
        #expect(card.detail == "Ready to copy")
    }

    @Test func eachAnswerFromHoYoLABReadsOnTheCard() throws {
        let until = america(12, 4, 9, 42)
        let fresh = CodeRedemption(accountLinked: true)
        func card(_ phases: [CodeRedemption], running: Bool = false) throws -> TodayCodesCard {
            let codes = phases.enumerated().map { index, redemption in
                EventsBoard.Code(code: "CODE\(index)", rewards: [PublicReward("Polychrome ×\(100 * (index + 1))")],
                                 expires: nil, status: .new(redemption))
            }
            return try #require(TodayCodesCard(EventsBoard.Codes(
                new: codes, redeemed: [], expired: [], newPolychromes: 0,
                uid: fixtureRole.uid, region: .america, canRedeem: true), running: running))
        }
        func answered(_ answer: CodeRedemption.Answer) -> CodeRedemption {
            fresh.on(.youTapRedeem).on(.serverAnswered(answer))
        }

        #expect(try card([fresh.on(.youTapRedeem), fresh]).status == .redeeming)
        // Between two codes, only the queue knows the run is still going.
        let cooling = try card([answered(.redeemed), fresh], running: true)
        #expect(cooling.status == .redeeming)
        #expect(cooling.count == 1 && cooling.polychromes == 200)
        #expect(try card([answered(.rateLimited(until: until)), answered(.redeemed)]).status == .paused)
        #expect(try card([answered(.rateLimited(until: until)), fresh]).status == .ready)
        #expect(try card([answered(.captchaRequired)]).status == .retry)
        #expect(try card([answered(.failed(.offline)), fresh]).status == .retry)
        #expect(try card([answered(.sessionExpired), answered(.redeemed)]).status == .signIn)

        let mixed = try card([answered(.redeemed), answered(.alreadyRedeemed)])
        #expect(mixed.status == .done(redeemed: 1))
        #expect(mixed.polychromes == 100)
        #expect("\(mixed.titleCount) \(mixed.title)" == "1 code redeemed")
        let used = try card([answered(.alreadyRedeemed), answered(.expired)])
        #expect(used.status == .done(redeemed: 0))
        #expect(used.polychromes == 0)
        #expect(used.detail == "Nothing new to claim")
    }
    @Test func aClosedRunLeavesItsReceiptOnTheCardUntilItIsCleared() async throws {
        let station = try await EventsRedeemTests.station { _ in EventsRedeemTests.retcode(0) }
        #expect(TodayCodesCard(runOn: station) == nil)
        let queue = station.redeemQueue
        queue.spacing = .zero
        await queue.runCeremony(codes: EventsBoard.codes(station.inputs).sendableEntries, version: nil, with: station)

        let card = try #require(TodayCodesCard(runOn: station))
        #expect(card.hasReceipt)
        #expect(card.status == .done(redeemed: 2))
        #expect(card.polychromes == 300)
        #expect("\(card.titleCount) \(card.title)" == "2 codes redeemed")

        queue.clearCeremony()
        #expect(TodayCodesCard(runOn: station) == nil)
        let cleared = try #require(TodayCodesCard.resolve(board: TodayBoard(station.inputs), inputs: station.inputs))
        #expect(!cleared.hasReceipt)
    }

    @Test func aManualCodeKeepsItsRunAndReceiptOnTodayWithNothingElseAvailable() async throws {
        let station = try await openScene(.todayCalm)
        #expect(TodayCodesCard.resolve(board: TodayBoard(station.inputs), inputs: station.inputs) == nil)
        let manual = EventsBoard.Code(code: "MYCODE", rewards: [], expires: nil,
                                      status: .new(CodeRedemption(accountLinked: true)))
        var during: TodayCodesCard?
        await station.redeemQueue.runCeremony(codes: [manual], version: nil, now: station.now) { _ in
            during = TodayCodesCard(runOn: station)
            return .redeemed
        }

        let running = try #require(during)
        #expect(running.status == .redeeming)
        #expect(running.count == 1)
        #expect(!running.hasReceipt)
        let card = try #require(TodayCodesCard(runOn: station))
        #expect(card.hasReceipt)
        #expect(card.polychromes == 0)
        #expect("\(card.titleCount) \(card.title)" == "1 code redeemed")
        #expect(card.detail == "Check in-game Mail")
    }

    @Test func aFinishedWaitDoesNotLeaveTodayPaused() async throws {
        let station = try await openScene(.events)
        let queue = station.redeemQueue
        let until = station.inputs.now.addingTimeInterval(60)
        await queue.runCeremony(codes: station.eventsBoard.codes.waiting, version: nil, now: station.now) { _ in
            .rateLimited(until: until)
        }
        #expect(TodayCodesCard(runOn: station)?.status == .paused)
        station.inputs.now = until
        #expect(TodayCodesCard(runOn: station)?.status == .ready)
        #expect(TodayCodesCard(runOn: station)?.hasReceipt == true)
    }

    @Test func aStoppedRunShowsWhatItEarnedAndWhatIsLeft() async throws {
        let station = try await EventsRedeemTests.station { code in
            EventsRedeemTests.retcode(code == "FINALITY34" ? 0 : 10035)
        }
        let queue = station.redeemQueue
        queue.spacing = .zero
        await queue.runCeremony(codes: EventsBoard.codes(station.inputs).sendableEntries, version: nil, with: station)

        let card = try #require(TodayCodesCard(runOn: station))
        #expect(card.hasReceipt)
        #expect(card.status == .partial(redeemed: 1, left: 1))
        #expect(card.polychromes == 200)
        #expect("\(card.titleCount) \(card.title)" == "1 code redeemed")
        #expect(card.detail == "1 code left")
    }

    @Test func aStoppedManualCodeStaysOnTodayAfterItsReceiptIsCleared() async throws {
        let station = try await EventsRedeemTests.station { code in
            EventsRedeemTests.retcode(code == "MYCODE" ? 10035 : 0)
        }
        let queue = station.redeemQueue
        queue.spacing = .zero
        await queue.runCeremony(codes: EventsBoard.codes(station.inputs).sendableEntries, version: nil, with: station)
        queue.clearCeremony()
        let manual = EventsBoard.Code(code: "MYCODE", rewards: [], expires: nil,
                                      status: .new(CodeRedemption(accountLinked: true)))
        await queue.runCeremony(codes: [manual], version: nil, with: station)

        let stopped = try #require(TodayCodesCard(runOn: station))
        #expect(stopped.hasReceipt)
        #expect(stopped.status == .retry)
        #expect("\(stopped.titleCount) \(stopped.title)" == "1 new code")

        queue.clearCeremony()
        let cleared = try #require(TodayCodesCard.resolve(board: TodayBoard(station.inputs), inputs: station.inputs))
        #expect(cleared.status == .retry)
        #expect(cleared.count == 1)
        #expect(!cleared.hasReceipt)
    }
}
