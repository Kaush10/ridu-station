import Foundation
import Testing
@testable import StationCore

@Suite("DST, Timezone & Calendar Boundary Fuzz")
struct CalendarBoundaryFuzzTests {
    /// Fixed UTC offsets spanning the entire civil range from UTC-12 to UTC+14, including half/quarter-hour zones
    /// and every game server region.
    private static let offsetSeconds: [Int] = [
        -12 * 3600,         // UTC-12 (Baker Island / AoE)
        -11 * 3600,         // UTC-11
        -5 * 3600,          // America server (EST fixed)
        -3 * 3600 - 1800,   // UTC-3:30
        0,                  // UTC+0
        1 * 3600,           // Europe server (CET fixed)
        5 * 3600 + 1800,    // UTC+5:30
        5 * 3600 + 2700,    // UTC+5:45
        8 * 3600,           // Asia & TW/HK/MO servers (UTC+8 fixed)
        12 * 3600 + 2700,   // UTC+12:45
        13 * 3600,          // UTC+13
        14 * 3600,          // UTC+14 (Line Islands)
    ]

    /// Critical civil calendar dates: US/EU/SH DST spring-forward & fall-back, leap days, non-leap centuries,
    /// year rollovers, and near-calendar extremes.
    private static let boundaryDates: [String] = [
        "0001-01-02",
        "1900-02-28",
        "1900-03-01",
        "1970-01-01",
        "2000-02-29",
        "2024-02-29",
        "2026-03-08", // US spring-forward
        "2026-03-29", // EU spring-forward
        "2026-04-05", // Southern Hemisphere fall-back
        "2026-10-04", // Southern Hemisphere spring-forward
        "2026-10-25", // EU fall-back
        "2026-11-01", // US fall-back
        "2026-12-31",
        "2027-01-01",
        "2028-02-28",
        "2028-02-29", // Leap day
        "2028-03-01",
        "2028-03-12", // US spring-forward
        "2028-03-26", // EU spring-forward
        "2028-10-29", // EU fall-back
        "2028-11-05", // US fall-back
        "2028-12-31",
        "2029-01-01",
        "2100-02-28", // Non-leap century
        "2100-03-01",
        "2400-02-29", // Leap 400-year century
        "9999-12-30",
    ]

    @Test func serverResetAndCalendarInvariantsHoldAcrossExtremeOffsetsAndDSTBoundaries() throws {
        var rng = SplitMix64(seed: 0xCA1E_4DA2)

        for offset in Self.offsetSeconds {
            let clock = GameClock(utcOffsetSeconds: offset)
            for dateText in Self.boundaryDates {
                let day = try #require(GameDay(dateText))
                #expect(day.description == dateText)
                #expect(GameDay(year: day.year, month: day.month, day: day.day) == day)

                let reset = clock.start(of: day)
                let nextReset = clock.start(of: day.adding(days: 1))
                // Fixed server offset means every game day is ALWAYS strictly 86,400 seconds regardless of civil DST.
                #expect(nextReset.timeIntervalSince(reset) == 86_400)
                #expect(clock.day(containing: reset) == day)
                #expect(clock.day(containing: reset.addingTimeInterval(-1)) == day.adding(days: -1))
                #expect(clock.day(containing: reset.addingTimeInterval(-0.001)) == day.adding(days: -1))
                #expect(clock.day(containing: nextReset.addingTimeInterval(-1)) == day)
                #expect(clock.day(containing: nextReset) == day.adding(days: 1))

                // Week rollover is strictly 7 * 86,400 seconds and Monday always has weekdayFromMonday == 0.
                let week = clock.week(containing: reset)
                #expect(week.monday.weekdayFromMonday == 0)
                #expect(week.days.count == 7 && week.days.contains(day))
                #expect(clock.start(of: week.next).timeIntervalSince(clock.start(of: week)) == 7 * 86_400)

                // Seeded intraday probes.
                for _ in 0..<4 {
                    let delta = Double(rng.index(172_800)) - 86_400
                    let probe = reset.addingTimeInterval(delta)
                    let resolved = clock.day(containing: probe)
                    #expect(resolved == (delta < 0 ? day.adding(days: -1) : day))
                    let upcoming = clock.nextDailyReset(after: probe)
                    #expect(upcoming > probe && upcoming <= probe.addingTimeInterval(86_400))
                }
            }
        }

        // Invalid leap days in non-leap years must always be rejected.
        for badDate in ["1900-02-29", "2025-02-29", "2026-02-29", "2027-02-29", "2100-02-29",
                        "2028-02-30", "2028-04-31", "0000-01-01", "10000-01-01"] {
            #expect(GameDay(badDate) == nil, "should reject \(badDate)")
        }
    }

    @Test func notoriousHuntWeekRolloverAcrossDSTLeapDayAndExtremeOffsets() throws {
        var rng = SplitMix64(seed: 0x4047_0001)
        // Mondays spanning US/EU DST weekends, leap-day week, and year rollover.
        let mondays = ["2026-03-09", "2026-03-30", "2026-11-02", "2027-01-04", "2028-02-28", "2028-03-06", "2028-03-13"]

        for offset in [-12 * 3600, -5 * 3600, 1 * 3600, 8 * 3600, 14 * 3600] {
            let clock = GameClock(utcOffsetSeconds: offset)
            for mondayText in mondays {
                let monday = try #require(GameDay(mondayText))
                #expect(monday.weekdayFromMonday == 0)
                let weekStart = clock.start(of: monday)
                let nextWeekStart = clock.start(of: monday.adding(days: 7))

                var hunt = NotoriousHuntWeek.fresh(at: weekStart, clock: clock)
                #expect(hunt.week.monday == monday && hunt.clears == 0)

                // Confirm 3 clears at random instants throughout the week; clears saturate at 3.
                for step in 1...4 {
                    let moment = weekStart.addingTimeInterval(Double(rng.index(7 * 86_400 - 1)))
                    hunt = hunt.confirmingClear(at: moment, clock: clock)
                    #expect(hunt.week.monday == monday)
                    #expect(hunt.clears == min(step, NotoriousHuntWeek.weeklyRewardedClears))
                }

                // 1 second before Monday 04:00 reset: clears are still intact.
                let justBeforeReset = hunt.rolled(to: nextWeekStart.addingTimeInterval(-1), clock: clock)
                #expect(justBeforeReset.week.monday == monday && justBeforeReset.clears == 3)

                // Exactly at Monday 04:00 reset: resets to 0 clears in the new week.
                let atReset = hunt.rolled(to: nextWeekStart, clock: clock)
                #expect(atReset.week.monday == monday.adding(days: 7) && atReset.clears == 0)

                // Undoing below 0 stays clamped at 0.
                #expect(atReset.undoingClear(at: nextWeekStart.addingTimeInterval(60), clock: clock).clears == 0)
            }
        }
    }

    @Test func endgameCyclesDecodeExactServerWindowsAcrossDSTAndLeapDay() async throws {
        struct WindowCase: Sendable {
            let begin: (Int, Int, Int, Int, Int, Int)
            let end: (Int, Int, Int, Int, Int, Int)
            let challenge: (Int, Int, Int, Int, Int, Int)
        }
        let cases: [WindowCase] = [
            // Leap day 2028-02-29 across US spring-forward 2028-03-12
            WindowCase(begin: (2028, 2, 29, 4, 0, 0), end: (2028, 3, 14, 3, 59, 59), challenge: (2028, 3, 12, 2, 30, 0)),
            // Fall-back 2026-11-01 across 01:30 ambiguous civil hour
            WindowCase(begin: (2026, 10, 30, 4, 0, 0), end: (2026, 11, 13, 3, 59, 59), challenge: (2026, 11, 1, 1, 30, 0)),
            // Year rollover 2028-12-31 -> 2029-01-01
            WindowCase(begin: (2028, 12, 29, 4, 0, 0), end: (2029, 1, 12, 3, 59, 59), challenge: (2029, 1, 1, 0, 0, 1)),
        ]
        func jsonTime(_ t: (Int, Int, Int, Int, Int, Int)) -> String {
            #"{"year":\#(t.0),"month":\#(t.1),"day":\#(t.2),"hour":\#(t.3),"minute":\#(t.4),"second":\#(t.5)}"#
        }

        for region in ServerRegion.allCases {
            let role = GameRole(uid: StoreFixtures.uid, region: region, nickname: "Proxy", level: 60)
            for sample in cases {
                let expectedOpens = try #require(EventTime.WallClock(
                    year: sample.begin.0, month: sample.begin.1, day: sample.begin.2,
                    hour: sample.begin.3, minute: sample.begin.4, second: sample.begin.5
                )).instant(atUTCOffset: region.utcOffsetSeconds)
                let expectedCloses = try #require(EventTime.WallClock(
                    year: sample.end.0, month: sample.end.1, day: sample.end.2,
                    hour: sample.end.3, minute: sample.end.4, second: sample.end.5
                )).instant(atUTCOffset: region.utcOffsetSeconds)
                let expectedChallenge = try #require(EventTime.WallClock(
                    year: sample.challenge.0, month: sample.challenge.1, day: sample.challenge.2,
                    hour: sample.challenge.3, minute: sample.challenge.4, second: sample.challenge.5
                )).instant(atUTCOffset: region.utcOffsetSeconds)

                let assaultBody = """
                {"retcode":0,"data":{
                 "zone_id":2001,
                 "start_time":\(jsonTime(sample.begin)),
                 "end_time":\(jsonTime(sample.end)),
                 "total_score":20000,"total_star":9,
                 "list":[{"score":20000,"star":3,"boss":[{"name":"Boss"}],"challenge_time":\(jsonTime(sample.challenge))}]
                }}
                """
                let assault = try #require(try await HoYoLABFixtures.client(StubServer { _ in .json(assaultBody) })
                    .assaultCycle(for: role))
                #expect(assault.opens == expectedOpens)
                #expect(assault.closes == expectedCloses)
                #expect(assault.runs.first?.challengedAt == expectedChallenge)
                // Always 14 * 86400 - 1 seconds regardless of DST transitions inside the window!
                #expect(assault.closes.timeIntervalSince(assault.opens) == 14 * 86_400 - 1)
            }

            // Invalid non-leap Feb 29 in start_time yields nil cycle.
            let nonLeapBody = """
            {"retcode":0,"data":{
             "zone_id":2002,
             "start_time":{"year":2026,"month":2,"day":29,"hour":4,"minute":0,"second":0},
             "end_time":{"year":2026,"month":3,"day":14,"hour":3,"minute":59,"second":59},
             "list":[]
            }}
            """
            #expect(try await HoYoLABFixtures.client(StubServer { _ in .json(nonLeapBody) }).assaultCycle(for: role) == nil)
        }
    }

    @Test func playActivityMatrixStreaksIgnoreCivilDSTAndSurviveLeapDayAndExtremeOffsets() throws {
        let uid = StoreFixtures.uid
        // 15-day windows spanning leap day 2028-02-29 + US spring-forward 2028-03-12, and year rollover 2026-12-31.
        let windows: [(String, Int)] = [
            ("2028-02-27", 16), // covers 2028-02-29 AND 2028-03-12
            ("2026-10-24", 12), // covers EU & US fall-back
            ("2026-12-28", 8),  // covers 2026 -> 2027 rollover
        ]
        for offset in [-12 * 3600, -5 * 3600, 1 * 3600, 8 * 3600, 14 * 3600] {
            let clock = GameClock(utcOffsetSeconds: offset)
            for (startText, length) in windows {
                let first = try #require(GameDay(startText))
                let last = first.adding(days: length - 1)
                var matrix = PlayActivityMatrix()

                for i in 0..<length {
                    let day = first.adding(days: i)
                    let reset = clock.start(of: day)
                    // Alternate recording right at 04:00:00 and right before next reset (03:59:59 of next civil day).
                    let stamp = i.isMultiple(of: 2) ? reset : reset.addingTimeInterval(86_399)
                    matrix.record(StoreFixtures.today(uid, engagement: 400, at: stamp), clock: clock)
                }

                let summary = matrix.summary(of: uid, from: first, through: last)
                #expect(summary.days == length)
                #expect(summary.observedDays == length)
                #expect(summary.unobservedDays == 0)
                #expect(summary.activeDays == length)
                #expect(summary.dailiesCompleteDays == length)
                #expect(summary.currentStreak == length)
                #expect(summary.longestStreak == length)
            }
        }
    }

    @Test func interKnotPassProjectionInvariantsAcrossDSTLeapDayExtremeOffsetsAndResetDrift() throws {
        var rng = SplitMix64(seed: 0x1A7E_4C07)
        let uid = StoreFixtures.uid
        let anchorDays = ["2026-03-07", "2026-10-31", "2026-12-31", "2028-02-28", "2028-03-11"]

        for offset in [-12 * 3600, -5 * 3600, 1 * 3600, 8 * 3600, 14 * 3600] {
            let clock = GameClock(utcOffsetSeconds: offset)
            for anchorText in anchorDays {
                let anchorDay = try #require(GameDay(anchorText))
                let anchorReset = clock.start(of: anchorDay)

                for _ in 0..<12 {
                    let now = anchorReset.addingTimeInterval(Double(rng.index(86_400)))
                    let extraDays = rng.index(120)
                    let drift = [-59.0, -1.0, 0.0, 1.0, 59.0, 60.0, 61.0, 3600.0][rng.index(8)]
                    let targetReset = clock.start(of: anchorDay.adding(days: 1 + extraDays))
                    let expiry = targetReset.addingTimeInterval(drift)
                    guard expiry > now else { continue }

                    let claimed: Bool? = [true, false, nil][rng.index(3)]
                    let snap = TodaySnapshot(
                        uid: uid, readAt: now, battery: StoreFixtures.today(uid, engagement: 0, at: now).battery,
                        engagement: .init(current: 0, max: 400), scratchCard: .available, videoStore: nil,
                        interKnotPass: .active(expiresAt: expiry), riduWeekly: nil, lostVoidBounty: nil,
                        memberCardClaimedToday: claimed
                    )

                    var history = InterKnotMembershipHistory()
                    history.record(snap, clock: clock)
                    let projection = try #require(history.projection(for: snap, clock: clock, at: now))

                    // Structural block and calendar strip invariants.
                    #expect(projection.today == anchorDay)
                    #expect(projection.barStrip.count == InterKnotPassProjection.blockLength)
                    #expect(projection.barStrip.first?.day == projection.firstBlockDay)
                    #expect(projection.barStrip.last?.day == projection.lastBlockDay)
                    #expect((1...InterKnotPassProjection.blockLength).contains(projection.dayInBlock))
                    #expect(projection.queuedDays >= 0 && projection.queuedDays.isMultiple(of: InterKnotPassProjection.blockLength))
                    #expect(projection.calendarWeeks.allSatisfy { $0.count == 7 })
                    #expect(projection.calendarWeeks.allSatisfy { $0[0].day.weekdayFromMonday == 0 })

                    // Exact remaining reset count matching the 60-second drift tolerance.
                    var resets = 0
                    var cursor = clock.nextDailyReset(after: now)
                    while cursor.addingTimeInterval(60) <= expiry {
                        resets += 1
                        cursor = clock.nextDailyReset(after: cursor)
                    }
                    #expect(projection.isLastDay == (resets == 0))
                    #expect(projection.polychromesToCome == 90 * (resets + (claimed == true ? 0 : 1)))
                    #expect(projection.lastBlockDay.adding(days: projection.queuedDays).index - projection.today.index == resets)
                    if let pct = projection.claimedPercent {
                        #expect((0...100).contains(pct))
                    }
                }
            }
        }
    }
}
