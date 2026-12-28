import Foundation
@testable import StationCore
import Testing

struct WatchTimelineTests {
    typealias Snapshot = WatchStationSnapshot
    private let now = WatchSamples.readAt
    private func after(_ minutes: Double) -> Date { WatchSamples.after(minutes: minutes) }

    @Test func offlineWeekliesExpireAtTheirOwnResetAndCountDownToNextMonday() throws {
        let clock = ServerRegion.europe.clock
        let monday = clock.start(of: try #require(GameDay(year: 2026, month: 12, day: 7)))
        let now = monday.addingTimeInterval(-1_200)
        let bountyReset = monday.addingTimeInterval(-600)
        let snapshot = Snapshot(syncedAt: now, proxyName: "Proxy", region: .europe, battery: nil, dailies: nil,
                                weeklies: .init(riduWeekly: .init(meter: .init(current: 1300, max: 1300), resetsAt: monday),
                                               lostVoidBounty: .init(meter: .init(current: 4, max: 4), resetsAt: bountyReset),
                                               notoriousHuntClears: 3, weeklyResetsAt: monday), timers: [])

        let priorWeek = snapshot.weeklies(at: bountyReset.addingTimeInterval(-7 * 86_400 - 1))
        #expect(priorWeek.riduWeekly == nil)
        #expect(priorWeek.lostVoidBounty == nil)
        #expect(priorWeek.notoriousHuntClears == nil)
        let early = snapshot.weeklies(at: now)
        #expect(early.lostVoidBounty?.meter.current == 4)
        #expect(early.notoriousHuntClears == 3)
        let bountyExpired = snapshot.weeklies(at: bountyReset)
        #expect(bountyExpired.lostVoidBounty == nil)
        #expect(bountyExpired.riduWeekly?.meter.current == 1300)
        #expect(bountyExpired.notoriousHuntClears == 3)
        let nextWeek = snapshot.weeklies(at: monday)
        #expect(nextWeek.riduWeekly == nil)
        #expect(nextWeek.notoriousHuntClears == nil)
        let nextReset = try #require(nextWeek.weeklyResetsAt)
        #expect(nextReset == monday.addingTimeInterval(7 * 86_400))
        #expect(WatchCountdown.precise(nextReset.timeIntervalSince(monday)) == "7d 0h")
    }

    @Test func batteryStepsEveryChargeUntilCapThenAsksAgain() {
        let plan = WatchTimeline.battery(WatchSamples.snapshot(battery: WatchSamples.nearlyFull), from: now)

        #expect(plan.dates == [now, after(6), after(12), after(18)])
        #expect(plan.reloadAt == after(18))
    }

    @Test func aFullRefillGetsOneEntryPerCharge() {
        let empty = Snapshot.Battery(current: 0, max: 240, fullAt: after(1440), observedAt: now)
        let plan = WatchTimeline.battery(WatchSamples.snapshot(battery: empty), from: now)

        #expect(plan.dates.count == 241)
        #expect(plan.dates[1] == after(6))
        #expect(plan.dates.last == after(1440))
    }

    @Test func aSavedSnapshotWithACappedOrMissingBatteryWaitsForTheApp() {
        let capped = Snapshot.Battery(current: 244, max: 240, fullAt: nil, observedAt: now)

        #expect(WatchTimeline.battery(WatchSamples.snapshot(battery: capped), from: now)
            == .init(dates: [now], reloadAt: nil))
        #expect(WatchTimeline.battery(WatchSamples.snapshot(battery: nil), from: now) == .init(dates: [now], reloadAt: nil))
    }

    @Test func batteryTimelineBoundsExtremeAndSkewedFullAtToRefillHorizon() {
        let horizonEnd = now.addingTimeInterval(WatchTimeline.batteryHorizon)
        for fullAt in [
            Date.distantFuture,
            Date(timeIntervalSinceReferenceDate: .infinity),
            Date(timeIntervalSinceReferenceDate: .greatestFiniteMagnitude),
            after(365 * 24 * 60),
        ] {
            let skewed = Snapshot.Battery(current: 100, max: 240, fullAt: fullAt, observedAt: now)
            let plan = WatchTimeline.battery(WatchSamples.snapshot(battery: skewed), from: now)
            #expect(plan == .init(dates: [now], reloadAt: horizonEnd))
        }

        let nanBattery = Snapshot.Battery(current: 100, max: 240, fullAt: Date(timeIntervalSinceReferenceDate: .nan),
                                          observedAt: now)
        #expect(WatchTimeline.battery(WatchSamples.snapshot(battery: nanBattery), from: now)
            == .init(dates: [now], reloadAt: nil))

        let twoDayRefill = Snapshot.Battery(current: 0, max: 480, fullAt: after(48 * 60), observedAt: now)
        let bounded = WatchTimeline.battery(WatchSamples.snapshot(battery: twoDayRefill), from: now)
        #expect(bounded.dates.count == 241)
        #expect(bounded.dates.first == now)
        #expect(bounded.dates[1] == after(6))
        #expect(bounded.dates.last == horizonEnd)
        #expect(bounded.dates.allSatisfy { $0 <= horizonEnd })
        #expect(bounded.reloadAt == horizonEnd)

        let offsetRefill = Snapshot.Battery(current: 0, max: 480, fullAt: after(48 * 60 + 3), observedAt: now)
        let offsetPlan = WatchTimeline.battery(WatchSamples.snapshot(battery: offsetRefill), from: now)
        #expect(offsetPlan.dates.count == 241)
        #expect(offsetPlan.dates[1] == after(3))
        #expect(offsetPlan.dates.last == after(24 * 60 - 3))
        #expect(offsetPlan.reloadAt == horizonEnd)
    }

    @Test func smartStackHandlesExtremeBatteryAndDeadlineDatesWithoutTrapping() {
        let battery = Snapshot.Battery(current: 120, max: 240, fullAt: .distantFuture, observedAt: now)
        let timers: [Snapshot.Deadline] = [
            .init(kind: .event, title: "Distant", closesAt: .distantFuture),
            .init(kind: .event, title: "Infinite", closesAt: Date(timeIntervalSinceReferenceDate: .infinity)),
            .init(kind: .shiyuDefense(.notAttempted), title: "NaN", closesAt: Date(timeIntervalSinceReferenceDate: .nan)),
        ]
        let plan = WatchTimeline.smartStack(WatchSamples.snapshot(battery: battery, dailies: nil, timers: timers), from: now)
        let horizonEnd = now.addingTimeInterval(WatchTimeline.smartStackHorizon)

        #expect(plan.dates.first == now)
        #expect(plan.dates == plan.dates.sorted())
        #expect(plan.dates.allSatisfy { $0 <= horizonEnd })
        #expect(plan.reloadAt == horizonEnd)
    }

    @Test func smartStackRedrawsForChargesResetsAndEachDeadlineCountdown() {
        let shiyu = Snapshot.Deadline(kind: .shiyuDefense(.notAttempted), title: "Shiyu Defense",
                                      closesAt: after(50 * 60 + 30))
        let snapshot = WatchSamples.snapshot(dailies: WatchSamples.dailies(signed: true, canClaim: false,
                                                                           resetsAt: after(600)),
                                             timers: [shiyu])

        let plan = WatchTimeline.smartStack(snapshot, from: now)

        #expect(plan.dates.first == now)
        #expect(plan.dates == plan.dates.sorted())
        #expect(Set(plan.dates).count == plan.dates.count)
        for charge in [after(6), after(12), after(18)] { #expect(plan.dates.contains(charge)) }
        #expect(plan.dates.contains(after(600)), "dailies go stale at the reset")
        #expect(plan.dates.contains(after(2 * 60 + 30)), "Shiyu turns urgent 48 hours before it closes")
        #expect(plan.dates.contains(after(30)) && plan.dates.contains(after(23 * 60 + 30)),
                "the countdown steps every hour")
        #expect(plan.dates.allSatisfy { $0 <= after(24 * 60) })
        #expect(plan.reloadAt == after(24 * 60))
    }

    @Test func smartStackPromotesShiyuJustInsideTheStrictUrgencyWindow() {
        let event = Snapshot.Deadline(kind: .event, title: "Event", closesAt: after(600))
        let shiyu = Snapshot.Deadline(kind: .shiyuDefense(.notAttempted), title: "Shiyu", closesAt: after(49 * 60))
        let snapshot = WatchSamples.snapshot(battery: nil, dailies: nil, timers: [event, shiyu])
        let plan = WatchTimeline.smartStack(snapshot, from: now)
        let firstUrgent = plan.dates.first { snapshot.leadTimer(at: $0) == shiyu }
        #expect(firstUrgent == after(60).addingTimeInterval(1))
    }

    @Test func longEventCountdownOnlyGeneratesTheNextDayOfMarks() {
        let close = after(30 * 24 * 60 + 15)
        let marks = WatchTimeline.countdown(to: close, from: now)
        #expect(marks.count == 24)
        let expected = (0..<24).map { after(Double($0 * 60 + 15)) }
        #expect(marks.sorted().prefix(24) == expected[...])
        let event = Snapshot.Deadline(kind: .event, title: "Season", closesAt: close)
        let plan = WatchTimeline.smartStack(WatchSamples.snapshot(battery: nil, dailies: nil, timers: [event]), from: now)
        #expect(plan.dates == [now] + expected)
    }

    @Test func smartStackCountsTheLastHourInMinutes() {
        let event = Snapshot.Deadline(kind: .event, title: "Event", closesAt: after(90))
        let plan = WatchTimeline.smartStack(WatchSamples.snapshot(battery: nil, dailies: nil, timers: [event]), from: now)

        #expect(plan.dates == [now, after(30)] + (31...90).map { after(Double($0)) })
    }

    @Test func missingSnapshotSchedulesAnotherReadForBothComplications() {
        let retry = WatchTimeline.Plan(dates: [now], reloadAt: after(60))
        #expect(WatchTimeline.battery(nil, from: now) == retry)
        #expect(WatchTimeline.smartStack(nil, from: now) == retry)
    }

    @Test func theSmartStackLeadsWithAnUrgentShiyuThenTheSoonestDeadline() {
        let event = Snapshot.Deadline(kind: .event, title: "Event", closesAt: after(600))
        let shiyu = Snapshot.Deadline(kind: .shiyuDefense(.notAttempted), title: "Shiyu Defense", closesAt: after(49 * 60))
        let snapshot = WatchSamples.snapshot(timers: [event, shiyu])

        #expect(snapshot.leadTimer(at: now)?.title == "Event")
        #expect(snapshot.leadTimer(at: after(61))?.title == "Shiyu Defense", "urgent from 60 minutes in")
        #expect(snapshot.leadTimer(at: after(49 * 60)) == nil)
    }

    @Test(arguments: [
        (0, "0m", "0m"), (59, "1m", "1m"), (60 * 42.5, "43m", "43m"), (3600, "1h 0m", "1h"),
        (3600 * 2 + 60 * 18, "2h 18m", "3h"), (3600 * 4 + 1, "4h 1m", "5h"), (3600 * 24, "1d 0h", "1d 0h"),
        (3600 * 27 + 600, "1d 4h", "1d 4h"), (-30, "0m", "0m"),
    ] as [(TimeInterval, String, String)])
    func countdownsRoundUpSoADeadlineNeverLooksCloser(seconds: TimeInterval, precise: String, coarse: String) {
        #expect(WatchCountdown.precise(seconds) == precise)
        #expect(WatchCountdown.coarse(seconds) == coarse)
    }

    @Test(arguments: [
        (.nan, "0m", "0m"),
        (-.infinity, "0m", "0m"),
        (-Double.greatestFiniteMagnitude, "0m", "0m"),
        (-0.0, "0m", "0m"),
        (Double.leastNonzeroMagnitude, "0m", "0m"),
        (0.001, "1m", "1m"),
        (3541, "1h 0m", "1h"),
        (23 * 3600 + 59 * 60, "23h 59m", "1d 0h"),
        (24 * 3600 - 1, "1d 0h", "1d 0h"),
        (999 * 86_400 + 23 * 3600, "999d 23h", "999d 23h"),
        (999 * 86_400 + 23 * 3600 + 1, "999d+", "999d+"),
        (Date.distantFuture.timeIntervalSince(WatchSamples.readAt), "999d+", "999d+"),
        (Double(Int.max) * 3600, "999d+", "999d+"),
        (Double.greatestFiniteMagnitude, "999d+", "999d+"),
        (.infinity, "999d+", "999d+"),
    ] as [(TimeInterval, String, String)])
    func countdownGuardsAgainstNonFiniteNegativeAndExtremeIntervals(seconds: TimeInterval, precise: String, coarse: String) {
        #expect(WatchCountdown.precise(seconds) == precise)
        #expect(WatchCountdown.coarse(seconds) == coarse)
    }
}

struct WatchBatteryLevelTests {
    private func after(_ minutes: Double) -> Date { WatchSamples.after(minutes: minutes) }

    @Test func theBatteryWarnsInTheLastHourAndOnceItStopsCharging() {
        let charging = WatchStationSnapshot.Battery(current: 182, max: 240, fullAt: after(348),
                                                    observedAt: WatchSamples.readAt)
        let overflowing = WatchStationSnapshot.Battery(current: 252, max: 240, fullAt: nil, observedAt: WatchSamples.readAt)

        #expect(charging.level(at: after(0)) == .charging)
        #expect(charging.level(at: after(287)) == .charging)
        #expect(charging.level(at: after(288)) == .nearCap)
        #expect(charging.level(at: after(348)) == .full)
        #expect(charging.level(at: after(9_999)) == .full)
        #expect(overflowing.level(at: after(0)) == .overflow(12))
    }
}

struct WatchRitualTests {
    @Test func eachDailyRitualSaysWhetherItIsDoneOrWaiting() {
        let fresh = WatchSamples.dailies(signed: false, canClaim: true)
        let done = WatchStationSnapshot.Dailies(
            engagementCurrent: 400, engagementMax: 400, scratchCard: .scratched, videoStore: .revenueReady,
            checkInSignedToday: true, canClaimCheckIn: false, interKnotDaysLeft: nil, interKnotClaimedToday: nil,
            resetsAt: WatchSamples.after(minutes: 600))
        let unread = WatchStationSnapshot.Dailies(
            engagementCurrent: 0, engagementMax: 400, scratchCard: .available, videoStore: nil,
            checkInSignedToday: nil, canClaimCheckIn: false, interKnotDaysLeft: nil, interKnotClaimedToday: nil,
            resetsAt: WatchSamples.after(minutes: 600))

        #expect(WatchStationSnapshot.Dailies.Ritual.allCases.map(fresh.state) == [.open, .open, .done, .open])
        #expect(WatchStationSnapshot.Dailies.Ritual.allCases.map(done.state) == [.done, .done, .ready, .done])
        #expect(WatchStationSnapshot.Dailies.Ritual.allCases.map(unread.state) == [.open, .open, .unknown, .unknown])
    }
}
