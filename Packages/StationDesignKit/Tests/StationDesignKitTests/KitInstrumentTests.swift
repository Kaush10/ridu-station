import CoreGraphics
import SwiftUI
import Testing
@testable import StationDesignKit

struct KitInstrumentTests {
    @Test func cellMeterLightsWholeCellsOfItsSixteen() {
        let reading = CellMeterReading(value: 182, capacity: 240)
        #expect(reading.lit == 12)
        #expect(!reading.capped)
        #expect(CellMeterReading(value: 0, capacity: 240).lit == 0)
        #expect(CellMeterReading(value: 239, capacity: 240).lit == 15)
    }

    @Test func cappedCellMeterLightsEveryCell() {
        let full = CellMeterReading(value: 240, capacity: 240)
        #expect(full.lit == 16)
        #expect(full.capped)
        let over = CellMeterReading(value: 260, capacity: 240)
        #expect(over.lit == 16)
        #expect(over.capped)
    }

    private func month(_ name: String, weeks: Int) -> ActivityMonth {
        ActivityMonth(name: name, columns: Array(repeating: Array(repeating: nil, count: 7), count: weeks))
    }

    @Test func stripDropsTheOldestWeeksThatDoNotFit() {
        let months = [month("Sep", weeks: 5), month("Oct", weeks: 4), month("Nov", weeks: 5)]
        let strip = ActivityGridGeometry(months: months, style: .strip, width: 18 + 10 * 18 - 3)
        #expect(strip.rows == [ActivityGridGeometry.Row(blocks: [
            .init(month: 0, columns: 4..<5, x: 0),
            .init(month: 1, columns: 0..<4, x: 18),
            .init(month: 2, columns: 0..<5, x: 90),
        ], y: 0)])
        #expect(strip.height == 145)
    }

    @Test func stripFindsTheDayUnderAFinger() {
        let months = [month("Sep", weeks: 5), month("Oct", weeks: 4), month("Nov", weeks: 5)]
        let strip = ActivityGridGeometry(months: months, style: .strip, width: 195)
        let hit = strip.cell(at: CGPoint(x: 77, y: 81))
        #expect(hit?.month == 1)
        #expect(hit?.column == 2)
        #expect(hit?.weekday == 3)
        #expect(strip.cell(at: CGPoint(x: 8, y: 81)) == nil)
    }

    @Test func calendarWrapsWholeMonthsIntoRows() {
        let months = [month("Aug", weeks: 5), month("Sep", weeks: 5), month("Oct", weeks: 6)]
        let calendar = ActivityGridGeometry(months: months, style: .calendar, width: 18 + 200)
        #expect(calendar.rows == [
            ActivityGridGeometry.Row(blocks: [.init(month: 0, columns: 0..<5, x: 0), .init(month: 1, columns: 0..<5, x: 93)], y: 0),
            ActivityGridGeometry.Row(blocks: [.init(month: 2, columns: 0..<6, x: 0)], y: 145),
        ])
        #expect(calendar.height == 276)
    }

    @Test func sheetsOpenAtTheirSizeAndFullHeightForAccessibilityText() {
        #expect(PublicSheetSize.content.detents(accessibility: false, measured: 412) == [.height(412)])
        #expect(PublicSheetSize.content.detents(accessibility: false) == [.medium])
        #expect(PublicSheetSize.full.detents(accessibility: false) == [.large])
        #expect(PublicSheetSize.fitted(.height(320)).detents(accessibility: false) == [.height(320)])
        #expect(PublicSheetSize.content.detents(accessibility: true, measured: 412) == [.large])
    }
}
