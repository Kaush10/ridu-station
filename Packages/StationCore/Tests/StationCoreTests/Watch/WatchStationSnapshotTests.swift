import Foundation
import StationCore
import Testing

struct WatchStationSnapshotTests {
    typealias Snapshot = WatchStationSnapshot

    private let readAt = Date(timeIntervalSince1970: 1_800_000_000)
    private func after(_ minutes: Double) -> Date { readAt.addingTimeInterval(minutes * 60) }

    /// 182/240 read at `readAt`: 58 charges of 6 minutes, full 348 minutes later.
    private var charging: Snapshot.Battery {
        .init(current: 182, max: 240, fullAt: after(348), observedAt: readAt)
    }

    @Test(arguments: [(-10.0, 182), (0, 182), (5.9, 182), (6, 183), (60, 192), (347.9, 239), (348, 240), (9_999, 240)])
    func offlineBatteryGainsOnePointEverySixMinutes(minutes: Double, value: Int) {
        #expect(charging.projectedBattery(at: after(minutes)) == value)
    }

    @Test func aReadAtCapKeepsItsValueAndSchedulesNothing() {
        let reading = BatteryReading(current: 252, max: 240, fullAt: readAt, provenance: .live(readAt: readAt))
        let capped = Snapshot.Battery(reading, observedAt: readAt)

        #expect(capped.fullAt == nil)
        #expect(capped.projectedBattery(at: after(600)) == 252)
        #expect(capped.bayFillFractions(at: after(600)) == [1, 1, 1, 1])
        #expect(capped.nextMilestoneDates(from: readAt, limit: 10) == [])
    }

    @Test func fourSixtyPointBaysFillInOrder() {
        #expect(charging.bayFillFractions(at: readAt) == [1, 1, 1, 2.0 / 60])
        let low = Snapshot.Battery(current: 90, max: 240, fullAt: after(900), observedAt: readAt)
        #expect(low.bayFillFractions(at: readAt) == [1, 0.5, 0, 0])
        #expect(low.bayFillFractions(at: after(180)) == [1, 1, 0, 0])
    }

    @Test func timelineDatesStepEveryChargeAndEndAtCap() {
        let nearly = Snapshot.Battery(current: 237, max: 240, fullAt: after(18), observedAt: readAt)

        #expect(nearly.nextMilestoneDates(from: readAt, limit: 10) == [after(6), after(12), after(18)])
        #expect(nearly.nextMilestoneDates(from: after(6), limit: 10) == [after(12), after(18)])
        #expect(nearly.nextMilestoneDates(from: after(18), limit: 10) == [])
        #expect(nearly.nextMilestoneDates(from: readAt, limit: 0) == [])
    }

    @Test func aShortTimelineThinsEvenlyAndStillReachesCap() {
        let dates = charging.nextMilestoneDates(from: readAt, limit: 4)

        #expect(dates == [after(78), after(168), after(258), after(348)])
    }

    @Test func nextMilestoneDatesGuardsAgainstExtremeAndNonFiniteFullAt() {
        let extremeDates: [Date] = [
            .distantFuture,
            Date(timeIntervalSinceReferenceDate: .infinity),
            Date(timeIntervalSinceReferenceDate: -.infinity),
            Date(timeIntervalSinceReferenceDate: .nan),
            Date(timeIntervalSinceReferenceDate: .greatestFiniteMagnitude),
            after(30 * 24 * 60),
        ]
        for fullAt in extremeDates {
            let battery = Snapshot.Battery(current: 182, max: 240, fullAt: fullAt, observedAt: readAt)
            #expect(battery.nextMilestoneDates(from: readAt, limit: 240) == [])
        }
        #expect(charging.nextMilestoneDates(from: Date(timeIntervalSinceReferenceDate: .nan), limit: 10) == [])
        #expect(charging.nextMilestoneDates(from: .distantPast, limit: 10) == [])
        #expect(charging.nextMilestoneDates(from: readAt, limit: -5) == [])
    }

    @Test func nextMilestoneDatesHandlesSubChargeTinyPositiveAndMultiDayHorizons() {
        let oneSecondLeft = Snapshot.Battery(current: 239, max: 240, fullAt: readAt.addingTimeInterval(1), observedAt: readAt)
        #expect(oneSecondLeft.nextMilestoneDates(from: readAt, limit: 1) == [readAt.addingTimeInterval(1)])

        let origin = Date(timeIntervalSinceReferenceDate: 0)
        let subnormal = Date(timeIntervalSinceReferenceDate: Double.leastNonzeroMagnitude)
        let tiny = Snapshot.Battery(current: 239, max: 240, fullAt: subnormal, observedAt: origin)
        #expect(tiny.nextMilestoneDates(from: origin, limit: 1) == [subnormal])

        let twoDays = Snapshot.Battery(current: 0, max: 480, fullAt: after(48 * 60), observedAt: readAt)
        #expect(twoDays.nextMilestoneDates(from: readAt, limit: 4) == [after(720), after(1440), after(2160), after(2880)])

        let nearly = Snapshot.Battery(current: 237, max: 240, fullAt: after(18), observedAt: readAt)
        #expect(nearly.nextMilestoneDates(from: readAt, limit: Int.max) == [after(6), after(12), after(18)])
    }

    @Test func shiyuTurnsUrgentUnder48HoursUntilItIsCleared() {
        let closes = after(100 * 60)
        func shiyu(_ outcome: ShiyuCycle.Outcome?) -> Snapshot.Deadline {
            .init(kind: .shiyuDefense(outcome), title: "Shiyu Defense", closesAt: closes)
        }

        #expect(!shiyu(.notAttempted).isUrgent(at: after(52 * 60)))
        #expect(shiyu(.notAttempted).isUrgent(at: after(52 * 60 + 1)))
        #expect(shiyu(.reached(frontier: 4)).isUrgent(at: after(99 * 60)))
        #expect(!shiyu(.cleared(rating: .b, frontier: 7, score: nil)).isUrgent(at: after(99 * 60)))
        #expect(!shiyu(nil).isUrgent(at: after(99 * 60)))
        #expect(!shiyu(.notAttempted).isUrgent(at: closes))
    }

    @Test func timersAreSoonestFirstAndAtMostFive() {
        let rows = [7, 2, 9, 1, 5, 3, 8].map {
            Snapshot.Deadline(kind: .event, title: "Event \($0)", closesAt: after(Double($0) * 60))
        }
        let sent = snapshot(timers: rows)

        #expect(sent.timers.map(\.title) == ["Event 1", "Event 2", "Event 3", "Event 5", "Event 7"])
        #expect(sent.openTimers(at: after(150)).map(\.title) == ["Event 3", "Event 5", "Event 7"])
    }

    @Test func theLargestSnapshotFitsTheContextBudgetAndRoundTrips() throws {
        let sent = largest()

        let context = try WatchWire.applicationContext(sent)
        let bytes = try #require(context.values.first as? Data).count

        #expect(bytes < 5 * 1024, "\(bytes) bytes")
        #expect(try WatchWire.snapshot(in: context) == sent)
    }

    @Test func multiScalarNamesAndTitlesFitInThePublishedContext() throws {
        let family = "👨\u{200D}👩\u{200D}👧\u{200D}👦"
        let sent = largest(long: String(repeating: family, count: 48))
        let received = try WatchWire.snapshot(in: WatchWire.applicationContext(sent))

        #expect(received == sent)
        #expect(received.proxyName?.first == Character(family))
        #expect(received.timers.first?.title.first == Character(family))
    }

    @Test func aPayloadFromAnotherSchemaVersionIsRefused() throws {
        let context = try WatchWire.applicationContext(largest())
        let (key, value) = try #require(context.first)
        let data = try #require(value as? Data)
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["schemaVersion"] = 2
        let newer = [key: try JSONSerialization.data(withJSONObject: json)]

        #expect(throws: WatchPayloadError.unsupportedVersion(2)) { try WatchWire.snapshot(in: newer) }
        #expect(throws: WatchPayloadError.missing) { try WatchWire.snapshot(in: [:]) }
    }

    @Test func anUnknownThemeAccentFallsBackToPhosphorGreen() throws {
        let accent = try JSONDecoder().decode(WatchThemeAccent.self, from: Data(#""ultraviolet""#.utf8))

        #expect(accent == .phosphorGreen)
    }

    @Test func commandsAndResultsCrossTheWire() throws {
        let claim = WatchCommand.claimDailyCheckIn(uid: WatchSamples.uid)
        let message = WatchWire.message(claim)
        #expect(WatchWire.command(in: message) == claim)
        #expect(message["ridu.watch.command"] as? String != "claimDailyCheckIn")
        #expect(WatchWire.command(in: ["ridu.watch.command": "claimDailyCheckInForUID"]) == nil)
        #expect(WatchWire.command(in: ["ridu.watch.command": "claimDailyCheckIn"]) == .legacyClaimDailyCheckIn)
        #expect(WatchWire.command(in: ["ridu.watch.command": "formatPhone"]) == nil)
        let results: [WatchCommandResult] = [
            .claimed(largest()), .alreadyClaimed(largest()), .requiresPhone(reason: "Sign in on iPhone"),
            .accountMismatch, .failed(message: "Try again"),
        ]
        for result in results {
            #expect(try WatchWire.result(in: WatchWire.reply(result)) == result)
        }
    }

    @Test func aLegacyCacheStillDecodesAndCannotOfferAnUnboundClaim() throws {
        let data = Data("""
            {"schemaVersion":1,"syncedAt":0,"proxyName":"Proxy","region":"prod_gf_us","themeAccent":"phosphorGreen",
             "dailies":{"engagementCurrent":0,"engagementMax":400,"scratchCard":"available",
                        "checkInSignedToday":false,"canClaimCheckIn":true,"resetsAt":3600},
             "weeklies":{"notoriousHuntMax":3},"timers":[]}
            """.utf8)
        let snapshot = try WatchWire.snapshot(in: ["ridu.watch.snapshot": data])
        let state = WatchStationState(snapshot: snapshot)

        #expect(snapshot.proxyName == "Proxy")
        #expect(snapshot.uid == nil)
        #expect(snapshot.revision == nil)
        #expect(!state.offersClaim(at: snapshot.syncedAt))
    }

    @Test func aNewSyncTimeAloneIsNotNewContent() {
        let first = snapshot(timers: [])
        var later = first
        later.syncedAt = after(1)
        later.revision = 2

        #expect(first != later)
        #expect(first.hasSameContent(as: later))
        #expect(!first.hasSameContent(as: snapshot(timers: [.init(kind: .event, title: "New", closesAt: after(60))])))
    }

    @Test func unreadEventsAndCheckInCarryOverFromTheLastSend() {
        let event = Snapshot.Deadline(kind: .event, title: "Running", closesAt: after(600))
        let over = Snapshot.Deadline(kind: .doubleDrop, title: "Over", closesAt: after(-1))
        let assault = Snapshot.Deadline(kind: .deadlyAssault(stars: 6, maxStars: 9), title: "Deadly Assault",
                                        closesAt: after(900))
        let previous = snapshot(dailies: dailies(signed: true, canClaim: false), timers: [event, over])
        let fresh = snapshot(dailies: dailies(signed: nil, canClaim: true), timers: [assault])

        let kept = fresh.keepingUnread(from: previous, eventsKnown: false)
        #expect(kept.timers.map(\.title) == ["Running", "Deadly Assault"])
        #expect(kept.dailies?.checkInSignedToday == true)
        #expect(kept.dailies?.canClaimCheckIn == false)

        let answered = fresh.keepingUnread(from: previous, eventsKnown: true)
        #expect(answered.timers.map(\.title) == ["Deadly Assault"])
    }

    @Test func aSignedCheckInCannotCarryOverToAnotherUIDWithTheSameName() throws {
        let signed = snapshot(dailies: dailies(signed: true, canClaim: false), timers: [])
        let other = try #require(GameUID(rawValue: "1000000002"))
        let unsigned = snapshot(dailies: dailies(signed: nil, canClaim: true), timers: [], uid: other)

        let next = unsigned.keepingUnread(from: signed, eventsKnown: true)

        #expect(next.dailies?.checkInSignedToday == nil)
        #expect(next.dailies?.canClaimCheckIn == true)
    }

    private func dailies(signed: Bool?, canClaim: Bool) -> Snapshot.Dailies {
        .init(engagementCurrent: 400, engagementMax: 400, scratchCard: .available, videoStore: .revenueReady,
              checkInSignedToday: signed, canClaimCheckIn: canClaim, interKnotDaysLeft: 29,
              interKnotClaimedToday: false, resetsAt: after(600))
    }

    private func snapshot(dailies: Snapshot.Dailies? = nil, timers: [Snapshot.Deadline],
                          uid: GameUID = WatchSamples.uid) -> Snapshot {
        .init(syncedAt: readAt, proxyName: "Proxy", region: .america, battery: charging, dailies: dailies,
              weeklies: .init(riduWeekly: nil, lostVoidBounty: nil, notoriousHuntClears: nil, weeklyResetsAt: nil),
              timers: timers, uid: uid)
    }

    /// Every optional present, and the longest text, written in four-byte characters.
    private func largest(long: String = String(repeating: "𓀀", count: 500)) -> Snapshot {
        let weekly = TodaySnapshot.Weekly(meter: .init(current: 99_999, max: 99_999), resetsAt: after(0.123456))
        let rows = (0..<8).map {
            Snapshot.Deadline(kind: .shiyuDefense(.cleared(rating: .sPlus, frontier: 7, score: 999_999)), title: long,
                              closesAt: after(Double($0) + 0.123456))
        }
        return .init(syncedAt: after(0.123456), proxyName: long, region: .twHKMO, battery: charging,
                     dailies: dailies(signed: false, canClaim: true),
                     weeklies: .init(riduWeekly: weekly, lostVoidBounty: weekly, notoriousHuntClears: 3,
                                     weeklyResetsAt: after(1)),
                     timers: rows, uid: WatchSamples.uid, revision: UInt64.max)
    }

    @Test func withoutArtworkDropsCheckedInBytesWhilePreservingState() {
        var snapshot = WatchSamples.snapshot()
        snapshot.checkedInArt = Data(repeating: 0xAA, count: 1024)
        let stripped = snapshot.withoutArtwork
        #expect(stripped.checkedInArt == nil)
        #expect(stripped.battery == snapshot.battery)
        #expect(stripped.dailies == snapshot.dailies)
        #expect(stripped.timers == snapshot.timers)
        #expect(stripped.uid == snapshot.uid)
    }
}
