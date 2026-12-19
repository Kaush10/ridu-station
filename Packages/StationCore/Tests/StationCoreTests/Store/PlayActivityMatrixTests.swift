import Foundation
import Testing
@testable import StationCore

struct PlayActivityMatrixTests {
    let clock = ServerRegion.america.clock
    let uid = StoreFixtures.uid

    @Test func aDayTakesTheHighestEngagementAnyReadSawThatGameDay() {
        var matrix = PlayActivityMatrix()
        matrix.record(StoreFixtures.today(engagement: 100, at: StoreFixtures.time("2026-12-04T09:41:00-05:00")), clock: clock)
        matrix.record(StoreFixtures.today(engagement: 400, at: StoreFixtures.time("2026-12-04T13:00:00-05:00")), clock: clock)
        matrix.record(StoreFixtures.today(engagement: 250, at: StoreFixtures.time("2026-12-05T03:59:00-05:00")), clock: clock)

        let cells = matrix.cells(of: uid, from: StoreFixtures.day("2026-12-04"), through: StoreFixtures.day("2026-12-04"))
        #expect(cells == [.init(day: StoreFixtures.day("2026-12-04"), state: .dailiesComplete,
                                peakEngagement: .init(current: 400, max: 400))])
    }

    @Test func readsBeforeTheFourAMResetBelongToThePreviousGameDay() {
        var matrix = PlayActivityMatrix()
        matrix.record(StoreFixtures.today(engagement: 140, at: StoreFixtures.time("2026-12-05T03:30:00-05:00")), clock: clock)
        matrix.record(StoreFixtures.today(engagement: 0, at: StoreFixtures.time("2026-12-05T04:00:00-05:00")), clock: clock)

        #expect(matrix.state(of: uid, on: StoreFixtures.day("2026-12-04")) == .active)
        #expect(matrix.state(of: uid, on: StoreFixtures.day("2026-12-05")) == .noEngagement)
    }

    @Test func daysThePhoneNeverSawStayUnobservedIncludingBeforeInstall() {
        var matrix = PlayActivityMatrix()
        matrix.record(StoreFixtures.today(engagement: 400, at: StoreFixtures.time("2026-12-02T10:00:00-05:00")), clock: clock)
        matrix.record(StoreFixtures.today(engagement: 0, at: StoreFixtures.time("2026-12-04T10:00:00-05:00")), clock: clock)

        let states = matrix.cells(of: uid, from: StoreFixtures.day("2026-11-30"), through: StoreFixtures.day("2026-12-05"))
            .map(\.state)
        #expect(states == [.unobserved, .unobserved, .dailiesComplete, .unobserved, .noEngagement, .unobserved])
        #expect(matrix.firstObservedDay(of: uid) == StoreFixtures.day("2026-12-02"))
        #expect(matrix.state(of: StoreFixtures.otherUID, on: StoreFixtures.day("2026-12-02")) == .unobserved)
    }

    @Test func recordingTheSameReadTwiceChangesNothing() {
        var once = PlayActivityMatrix()
        once.record(StoreFixtures.today(engagement: 300), clock: clock)
        var twice = once
        twice.record(StoreFixtures.today(engagement: 300), clock: clock)
        twice.record(StoreFixtures.today(engagement: 120), clock: clock)
        #expect(twice == once)
    }

    @Test func aHundredEightySevenDayHistoryCountsOnlyWhatThePhoneObserved() {
        let first = StoreFixtures.day("2026-06-01")
        let last = StoreFixtures.day("2026-12-04")
        let installed = first.adding(days: 20)
        let offline = Set(stride(from: 50, through: 150, by: 10).map { first.adding(days: $0) })
        var matrix = PlayActivityMatrix()
        for index in installed.index...last.index where !offline.contains(GameDay(index: index)) {
            let noon = clock.start(of: GameDay(index: index)).addingTimeInterval(8 * 3600)
            matrix.record(StoreFixtures.today(engagement: 400, at: noon), clock: clock)
        }

        let summary = matrix.summary(of: uid, from: first, through: last)
        #expect(summary == PlayActivityMatrix.Summary(days: 187, observedDays: 156, unobservedDays: 31, activeDays: 156,
                                                      dailiesCompleteDays: 156, currentStreak: 36, longestStreak: 36))
        #expect(summary.displayText == "156 active of 156 observed days · 31 unobserved")
    }

    @Test func theCurrentStreakWaitsOnTodayButBreaksOnAnUnobservedDay() {
        var matrix = PlayActivityMatrix()
        for (day, engagement) in [("2026-11-30", 400), ("2026-12-01", 200), ("2026-12-02", 400), ("2026-12-03", 400)] {
            let noon = clock.start(of: StoreFixtures.day(day)).addingTimeInterval(8 * 3600)
            matrix.record(StoreFixtures.today(engagement: engagement, at: noon), clock: clock)
        }
        let first = StoreFixtures.day("2026-11-30")

        let todayUnread = matrix.summary(of: uid, from: first, through: StoreFixtures.day("2026-12-04"))
        #expect(todayUnread.currentStreak == 4)
        #expect(todayUnread.activeDays == 4)
        #expect(todayUnread.dailiesCompleteDays == 3)
        #expect(todayUnread.unobservedDays == 1)

        let dayAfterAGap = matrix.summary(of: uid, from: first, through: StoreFixtures.day("2026-12-05"))
        #expect(dayAfterAGap.currentStreak == 0)
        #expect(dayAfterAGap.longestStreak == 4)
    }

    @Test func mergingKeepsTheHigherPeakAndAddsDaysSeenElsewhere() {
        var phone = PlayActivityMatrix()
        phone.record(StoreFixtures.today(engagement: 200, at: StoreFixtures.time("2026-12-03T10:00:00-05:00")), clock: clock)
        var backup = PlayActivityMatrix()
        backup.record(StoreFixtures.today(engagement: 400, at: StoreFixtures.time("2026-12-03T20:00:00-05:00")), clock: clock)
        backup.record(StoreFixtures.today(engagement: 60, at: StoreFixtures.time("2026-12-01T20:00:00-05:00")), clock: clock)

        let merged = phone.merging(backup)
        #expect(merged.cells(of: uid, from: StoreFixtures.day("2026-12-01"), through: StoreFixtures.day("2026-12-03"))
            .map(\.state) == [.active, .unobserved, .dailiesComplete])
        #expect(merged.merging(backup) == merged)
    }

    @Test func corruptZeroOrNegativeMaxEngagementDoesNotMarkDailiesComplete() {
        var matrix = PlayActivityMatrix()
        let zeroMaxDay = StoreFixtures.day("2026-12-01")
        let negativeMaxDay = StoreFixtures.day("2026-12-02")
        let zeroBothDay = StoreFixtures.day("2026-12-03")
        let validFullDay = StoreFixtures.day("2026-12-04")

        matrix.record(StoreFixtures.today(engagement: 120, of: 0, at: clock.start(of: zeroMaxDay)), clock: clock)
        matrix.record(StoreFixtures.today(engagement: 50, of: -10, at: clock.start(of: negativeMaxDay)), clock: clock)
        matrix.record(StoreFixtures.today(engagement: 0, of: 0, at: clock.start(of: zeroBothDay)), clock: clock)
        matrix.record(StoreFixtures.today(engagement: 400, of: 400, at: clock.start(of: validFullDay)), clock: clock)

        #expect(matrix.state(of: uid, on: zeroMaxDay) == .active)
        #expect(matrix.state(of: uid, on: negativeMaxDay) == .active)
        #expect(matrix.state(of: uid, on: zeroBothDay) == .noEngagement)
        #expect(matrix.state(of: uid, on: validFullDay) == .dailiesComplete)
    }

    @Test func extremeRangesCapSpanToMaxSpanDaysEndingAtLastDay() throws {
        var matrix = PlayActivityMatrix()
        let last = StoreFixtures.day("2026-12-04")
        let previous = last.adding(days: -1)
        matrix.record(StoreFixtures.today(engagement: 400, at: clock.start(of: previous)), clock: clock)
        matrix.record(StoreFixtures.today(engagement: 400, at: clock.start(of: last)), clock: clock)

        let calendarStart = try #require(GameDay(year: 1, month: 1, day: 1))
        let cells = matrix.cells(of: uid, from: calendarStart, through: last)
        #expect(cells.count == PlayActivityMatrix.maxSpanDays)
        #expect(cells.first?.day == last.adding(days: -(PlayActivityMatrix.maxSpanDays - 1)))
        #expect(cells.last?.day == last)
        #expect(cells.last?.state == .dailiesComplete)

        let summary = matrix.summary(of: uid, from: calendarStart, through: last)
        #expect(summary.days == PlayActivityMatrix.maxSpanDays)
        #expect(summary.currentStreak == 2)
        #expect(summary.activeDays == 2)

        let extreme = matrix.cells(of: uid, from: GameDay(index: Int.min), through: GameDay(index: Int.max))
        #expect(extreme.count == PlayActivityMatrix.maxSpanDays)
        #expect(extreme.last?.day == GameDay(index: Int.max))
    }
}
