import Foundation
import Testing
@testable import StationDesignKit

// These tests exercise the actions supplied to SwiftUI. VoiceOver narration still needs an on-device check.
@MainActor
struct ActivityGridAccessibilityTests {
    @Test func clippedStripOffersOnlyVisibleActiveDaysInWeekOrder() throws {
        let clipped = ActivityDay(id: "2026-11-16", level: .full)
        let first = ActivityDay(id: "2026-11-23", level: .partial)
        let sunday = ActivityDay(id: "2026-11-29", level: .full)
        let today = ActivityDay(id: "2026-12-04", level: .full, milestone: true, isToday: true)
        let unseen = ActivityDay(id: "2026-11-25", level: .unobserved, milestone: true)
        let overflow = ActivityDay(id: "eighth weekday", level: .full)
        let months = [
            ActivityMonth(name: "Nov", columns: [[clipped], [first, nil, unseen, nil, nil, nil, sunday, overflow]]),
            ActivityMonth(name: "Dec", columns: [[nil, nil, nil, nil, today]]),
        ]
        var picks: [ActivityDay] = []
        let grid = ActivityGrid(months: months, selection: today.id) { picks.append($0) }
        let actions = grid.dayActions(width: 18 + 2 * 18 - 3)
        #expect(actions.map(\.day) == [first, sunday, today])
        #expect(actions.map(\.isSelected) == [false, false, true])
        #expect(actions.first?.label.hasSuffix(", Partial activity") == true)
        let date = try Date.ISO8601FormatStyle().parse("2026-12-04T00:00:00Z")
        let name = date.formatted(Date.FormatStyle(date: .complete, time: .omitted, timeZone: .gmt))
        #expect(actions.last?.label == "\(name), Full daily, Milestone, Today, Selected")
        #expect(picks.isEmpty)
        for action in actions { action.activate() }
        #expect(picks == [first, sunday, today])
    }

    @Test func wrappedCalendarKeepsMonthAndColumnOrderAcrossRows() {
        let first = ActivityDay(id: "First day", level: .full)
        let second = ActivityDay(id: "Second day", level: .partial)
        let third = ActivityDay(id: "Third day", level: .full)
        let last = ActivityDay(id: "Last day", level: .partial, milestone: true)
        let months = [
            ActivityMonth(name: "Oct", columns: [[first], [nil, second]]),
            ActivityMonth(name: "Nov", columns: [[third]]),
            ActivityMonth(name: "Dec", columns: [[nil, last]]),
        ]
        var picks: [ActivityDay] = []
        let grid = ActivityGrid(months: months, style: .calendar) { picks.append($0) }
        let actions = grid.dayActions(width: 18 + 29 + 16 + 13)
        #expect(actions.map(\.day) == [first, second, third, last])
        #expect(actions.last?.label == "Last day, Partial activity, Milestone")
        actions.last?.activate()
        #expect(picks == [last])
    }

    @Test(arguments: [ActivityGrid.Style.strip, .calendar])
    func emptyGridsHaveNoDayActions(style: ActivityGrid.Style) {
        let inactive = ActivityDay(id: "Inactive", level: .unobserved)
        let month = ActivityMonth(name: "Dec", columns: [[], [nil, inactive]])
        for months in [[ActivityMonth](), [month]] {
            let grid = ActivityGrid(months: months, style: style) { _ in
                Issue.record("An empty grid cannot pick a day")
            }
            #expect(grid.dayActions(width: 340).isEmpty)
        }
    }

    @Test(arguments: [ActivityGrid.Style.strip, .calendar])
    func readOnlyGridsHaveNoDayActions(style: ActivityGrid.Style) {
        let day = ActivityDay(id: "2026-12-04", level: .full, isToday: true)
        let month = ActivityMonth(name: "Dec", columns: [[day]])
        let grid = ActivityGrid(months: [month], style: style, selection: day.id)
        #expect(grid.dayActions(width: 340).isEmpty)
    }
}
