import CoreGraphics
import SwiftUI
import Testing
@testable import StationDesignKit

struct KitInstrumentTests {
    @Test func chambersMeasureFullRunsAndPartialCharge() {
        let cases: [(Int, Int, [Double])] = [
            (0, 0, [0.0, 0, 0, 0]),
            (60, 1, [1, 0, 0, 0]),
            (120, 2, [1, 1, 0, 0]),
            (179, 2, [1, 1, 59.0 / 60, 0]),
            (180, 3, [1, 1, 1, 0]),
            (182, 3, [1, 1, 1, 2.0 / 60]),
            (218, 3, [1, 1, 1, 38.0 / 60]),
        ]
        for (value, runs, fills) in cases {
            let reading = BatteryChamberReading(charging: value, secondsToFull: 20_880)
            #expect(reading.runsReady == runs)
            for (ceiling, fill) in zip([60, 120, 180, 240], fills) {
                #expect(abs(reading.fill(upTo: ceiling) - fill) < 0.000001)
            }
        }
        let full = BatteryChamberReading(cappedWith: nil)
        #expect(full.runsReady == 4)
        #expect([60, 120, 180, 240].map { full.fill(upTo: $0) } == [1, 1, 1, 1])
    }

    @Test func capBoundariesAndBackupEvidenceSetTheBatteryState() {
        #expect(BatteryChamberReading(charging: 200, secondsToFull: 14_400).state == .green)
        #expect(BatteryChamberReading(charging: 200, secondsToFull: 14_399).state == .amber)

        let firstReadAtCap = BatteryChamberReading(cappedWith: nil)
        #expect(firstReadAtCap.state == .cobalt)
        #expect(firstReadAtCap.backup == nil)
        let observedAtCap = BatteryChamberReading(cappedWith: .init(secondsSinceFull: 0, gainedSinceCap: 0))
        #expect(observedAtCap.state == .cobalt)
        #expect(observedAtCap.backup?.gainedSinceCap == 0)

        let at48Hours = BatteryChamberReading(cappedWith: .init(secondsSinceFull: 172_800, gainedSinceCap: 160))
        #expect(at48Hours.state == .cobalt)
        let after48Hours = BatteryChamberReading(cappedWith: .init(secondsSinceFull: 172_801, gainedSinceCap: 160))
        #expect(after48Hours.state == .crimson)
        let after30Days = BatteryChamberReading(cappedWith: .init(secondsSinceFull: 31 * 86_400, gainedSinceCap: 2_480))
        #expect(after30Days.backup?.gainedSinceCap == 2_400)
    }

    @Test(arguments: [
        (BatteryChamberReading.State?.none, false, LipTone.unlit),
        (nil, true, .amber),
        (.green, false, .green),
        (.green, true, .amber),
        (.amber, false, .amber),
        (.amber, true, .amber),
        (.cobalt, false, .cobalt),
        (.cobalt, true, .amber),
        (.crimson, false, .crimson),
        (.crimson, true, .crimson),
    ])
    func lipReportsTheMostUrgentVerdict(battery: BatteryChamberReading.State?, closingSoon: Bool, expected: LipTone) {
        #expect(LipVerdict.resolve(battery: battery, closingSoon: closingSoon) == expected)
    }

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

    @Test func flowLayoutWrapsItemsOntoHorizontalRows() {
        let sizes = [
            CGSize(width: 40, height: 20),
            CGSize(width: 50, height: 24),
            CGSize(width: 30, height: 18),
            CGSize(width: 90, height: 22),
        ]
        let rows = PublicFlowLayout.rows(fitting: sizes, in: 100, spacing: 6)
        #expect(rows == [
            PublicFlowLayout.Row(indices: [0, 1], width: 96, height: 24),
            PublicFlowLayout.Row(indices: [2], width: 30, height: 18),
            PublicFlowLayout.Row(indices: [3], width: 90, height: 22),
        ])
    }
}
