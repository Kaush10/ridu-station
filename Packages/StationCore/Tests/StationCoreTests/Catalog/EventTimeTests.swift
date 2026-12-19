import Foundation
import Testing
@testable import StationCore

struct EventTimeTests {
    func wall(_ text: String) throws -> EventTime.WallClock {
        try #require(EventTime.WallClock(text))
    }

    func date(_ text: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: text))
    }

    @Test func wallClocksParseFeedAndWikiShapes() throws {
        #expect(EventTime.WallClock("2027-01-12T03:59:59")?.description == "2027-01-12 03:59:59")
        #expect(EventTime.WallClock("2026-12-02 11:00:00")?.description == "2026-12-02 11:00:00")
        #expect(EventTime.WallClock("2026-02-30T10:00:00") == nil)
        #expect(EventTime.WallClock("2026-12-02T24:00:00") == nil)
        #expect(EventTime.WallClock("") == nil)
        #expect(try wall("2026-12-14T04:00:00").day.description == "2026-12-14")
        #expect(try wall("2026-12-14T04:00:00").secondOfDay == 4 * 3600)
    }

    @Test func serverLocalTimesBecomeInstantsOnlyWithARegion() throws {
        let reset = EventTime.serverLocal(try wall("2027-01-12T03:59:59"))
        #expect(reset.instant(on: .america) == (try date("2027-01-12T08:59:59Z")))
        #expect(reset.instant(on: .europe) == (try date("2027-01-12T02:59:59Z")))
        #expect(reset.instant(on: .asia) == (try date("2027-01-11T19:59:59Z")))
        let update = EventTime.instant(try date("2026-12-02T03:00:00Z"))
        #expect(update.instant(on: .america) == (try date("2026-12-02T03:00:00Z")))
        #expect(update.instant(on: .asia) == (try date("2026-12-02T03:00:00Z")))
    }

    @Test func windowsRejectEndingBeforeStartingOnAnyServer() throws {
        let start = EventTime.serverLocal(try wall("2026-12-02T12:00:00"))
        #expect(EventWindow(start: start, end: .instant(try date("2026-12-02T05:00:00Z"))) == nil)
        #expect(EventWindow(start: start, end: .serverLocal(try wall("2026-12-02T12:00:01"))) != nil)
    }

    @Test func windowStatusFollowsTheServerClock() throws {
        let window = try #require(EventWindow(start: .serverLocal(try wall("2026-12-14T04:00:00")),
                                              end: .serverLocal(try wall("2026-12-19T03:59:59"))))
        let beforeAmericaStart = try date("2026-12-14T08:59:59Z")
        #expect(window.status(at: beforeAmericaStart, on: .america) == .upcoming)
        #expect(window.status(at: beforeAmericaStart, on: .asia) == .active)
        #expect(window.status(at: try date("2026-12-19T08:59:59Z"), on: .america) == .ended)
        #expect(window.interval(on: .america).duration == 5 * 86_400 - 1)
    }

    @Test func windowsRoundTripThroughJSON() throws {
        let window = try #require(EventWindow(start: .instant(try date("2026-12-02T03:00:00Z")),
                                              end: .serverLocal(try wall("2027-01-12T03:59:59"))))
        let data = try JSONEncoder().encode(window)
        #expect(try JSONDecoder().decode(EventWindow.self, from: data) == window)
    }

    @Test func aCorruptCachedWallClockRejectsTheEventWindow() throws {
        let data = Data("""
        {"start":{"serverLocal":{"_0":{"secondsSinceEpoch":9223372036854775807}}},
         "end":{"instant":{"_0":819000000}}}
        """.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(EventWindow.self, from: data)
        }
    }

    @Test func wallClockUsesExactFloorDivisionAcrossPreEpochAndSupportedBounds() throws {
        let preEpochLastSecond = try wall("1969-12-31T23:59:59")
        #expect(preEpochLastSecond.secondsSinceEpoch == -1)
        #expect(preEpochLastSecond.day == GameDay(index: -1))
        #expect(preEpochLastSecond.day.description == "1969-12-31")
        #expect(preEpochLastSecond.secondOfDay == 86_399)
        #expect(preEpochLastSecond.description == "1969-12-31 23:59:59")

        let preEpochMidnight = try wall("1969-12-31T00:00:00")
        #expect(preEpochMidnight.secondsSinceEpoch == -86_400)
        #expect(preEpochMidnight.day == GameDay(index: -1))
        #expect(preEpochMidnight.secondOfDay == 0)

        let earliest = try #require(EventTime.WallClock(year: 1, month: 1, day: 1, hour: 0, minute: 0, second: 0))
        let earliestPlusOne = try #require(EventTime.WallClock(year: 1, month: 1, day: 1, hour: 0, minute: 0, second: 1))
        let latest = try #require(EventTime.WallClock(year: 9999, month: 12, day: 31, hour: 23, minute: 59, second: 59))

        #expect(earliest.day.description == "0001-01-01")
        #expect(earliest.secondOfDay == 0)
        #expect(earliestPlusOne.day.description == "0001-01-01")
        #expect(earliestPlusOne.secondOfDay == 1)
        #expect(latest.day.description == "9999-12-31")
        #expect(latest.secondOfDay == 86_399)

        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        #expect(try decoder.decode(EventTime.WallClock.self, from: encoder.encode(earliest)) == earliest)
        #expect(try decoder.decode(EventTime.WallClock.self, from: encoder.encode(latest)) == latest)

        let beforeEarliest = Data(#"{"secondsSinceEpoch":\#(earliest.secondsSinceEpoch - 1)}"#.utf8)
        let afterLatest = Data(#"{"secondsSinceEpoch":\#(latest.secondsSinceEpoch + 1)}"#.utf8)
        #expect(throws: DecodingError.self) {
            try decoder.decode(EventTime.WallClock.self, from: beforeEarliest)
        }
        #expect(throws: DecodingError.self) {
            try decoder.decode(EventTime.WallClock.self, from: afterLatest)
        }
    }
}
