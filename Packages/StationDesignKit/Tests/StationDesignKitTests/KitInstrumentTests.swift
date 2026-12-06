import CoreGraphics
import Foundation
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

    @Test func drawersResolveDetentsSurfacesAndAccessibilityFallback() {
        #expect(StationDrawerKind.heroPeek.detents(accessibility: false) == [.medium, .large])
        #expect(StationDrawerKind.heroPeek.detents(accessibility: false, measured: 450) == [.height(468), .large])
        #expect(StationDrawerKind.heroPeek.detents(accessibility: false, measured: 450, bottomSafeArea: 34) == [.height(434), .large])
        #expect(StationDrawerKind.heroPeek.detents(accessibility: false, measured: 100) == [.height(220), .large])
        #expect(StationDrawerKind.heroPeek.detents(accessibility: true, measured: 450) == [.large])

        #expect(StationDrawerKind.fitted.detents(accessibility: false) == [.medium])
        #expect(StationDrawerKind.fitted.detents(accessibility: false, measured: 312.2) == [.height(313)])
        #expect(StationDrawerKind.fitted.detents(accessibility: false, measured: 312.2, bottomSafeArea: 34) == [.height(279)])
        #expect(StationDrawerKind.fitted.detents(accessibility: false, measured: 80) == [.height(160)])
        #expect(StationDrawerKind.fitted.detents(accessibility: true, measured: 312) == [.large])

        #expect(StationDrawerKind.workspace.detents(accessibility: false, measured: 300) == [.large])
        #expect(StationDrawerKind.workspace.detents(accessibility: true) == [.large])

        #expect(StationDrawerKind.heroPeek.preferredDetent(accessibility: false, measured: 450) == .height(468))
        #expect(StationDrawerKind.heroPeek.preferredDetent(accessibility: false, measured: 450, prefersFull: true) == .large)
        #expect(StationDrawerKind.heroPeek.preferredDetent(accessibility: true, measured: 450) == .large)
        #expect(StationDrawerKind.workspace.preferredDetent(accessibility: false) == .large)

        #expect(StationDrawerKind.heroPeek.surface(for: .medium, accessibility: false) == .glass)
        #expect(StationDrawerKind.heroPeek.surface(for: .height(466), accessibility: false) == .glass)
        #expect(StationDrawerKind.heroPeek.surface(for: .large, accessibility: false) == .solid)
        #expect(StationDrawerKind.heroPeek.surface(for: .medium, accessibility: true) == .solid)
        #expect(StationDrawerKind.fitted.surface(for: .height(320), accessibility: false) == .glass)
        #expect(StationDrawerKind.fitted.surface(for: .large, accessibility: true) == .solid)
        #expect(StationDrawerKind.workspace.surface(for: .large, accessibility: false) == .solid)

        #expect(StationDrawerKind.heroPeek.acceptsMeasurement(at: .medium, accessibility: false))
        #expect(StationDrawerKind.heroPeek.acceptsMeasurement(at: .height(466), accessibility: false))
        #expect(!StationDrawerKind.heroPeek.acceptsMeasurement(at: .large, accessibility: false))
        #expect(!StationDrawerKind.heroPeek.acceptsMeasurement(at: .medium, accessibility: true))
        #expect(StationDrawerKind.fitted.acceptsMeasurement(at: .height(320), accessibility: false))
        #expect(!StationDrawerKind.workspace.acceptsMeasurement(at: .large, accessibility: false))
    }

    @Test func adaptiveSurfacesAndInkSwitchBetweenGlassAndSolidWhileObjectsStayFixed() {
        #expect(PublicSurface.well(radius: 14).resolved(for: .solid) == PublicSurface.well(radius: 14))
        #expect(PublicSurface.well(radius: 14).resolved(for: .glass) == PublicSurface.glassWell(shape: .rounded(14)))
        #expect(PublicSurface.slab().resolved(for: .glass) == PublicSurface.glassTile(shape: .continuous(PublicRadius.slab)))
        #expect(PublicSurface.drawerGroup().resolved(for: .glass) == PublicSurface.glassGroup(shape: .continuous(PublicRadius.drawerGroup)))
        #expect(PublicSurface.drawerTile().resolved(for: .glass) == PublicSurface.glassTile(shape: .continuous(PublicRadius.drawerTile)))
        #expect(PublicSurface.drawerPill().resolved(for: .glass) == PublicSurface.glassPill(shape: .capsule))
        #expect(PublicSurface.metalKey(shape: .continuous(10)).resolved(for: .glass) == PublicSurface.glassKey(shape: .capsule))

        #expect(PublicSurface.litKey().resolved(for: .glass) == PublicSurface.litKey())
        #expect(PublicSurface.instrumentWell().resolved(for: .glass) == PublicSurface.instrumentWell())
        #expect(PublicSurface.heroActionPill.resolved(for: .glass) == PublicSurface.heroActionPill)

        #expect(PublicText.resolvedInk(PublicColor.detail, on: .solid) == PublicColor.detail)
        #expect(PublicText.resolvedInk(PublicColor.detail, on: .glass) == PublicColor.glassDetail)
        #expect(PublicText.resolvedInk(PublicColor.muted, on: .glass) == PublicColor.glassMuted)
        #expect(PublicText.resolvedInk(PublicColor.faint, on: .glass) == PublicColor.glassFaint)
        #expect(PublicText.resolvedInk(PublicColor.text, on: .glass) == PublicColor.text)
        #expect(PublicText.resolvedInk(PublicColor.up, on: .glass) == PublicColor.up)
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

    @Test func lipSpillAndLampGlowFollowVerdictAndReduceMotion() {
        #expect(LipTone.unlit.spillColor == nil)
        #expect(LipTone.amber.spillColor == PublicColor.spillAmber)
        #expect(LipTone.green.spillColor == PublicColor.spillGreen)
        #expect(LipTone.cobalt.spillColor == PublicColor.spillCobalt)
        #expect(LipTone.crimson.spillColor == PublicColor.spillCrimson)
        #expect(LipTone.red.spillColor == PublicColor.spillCrimson)

        let rest = LipTone.amber.lamp(for: .rest, reduceMotion: false)
        let glint = LipTone.amber.lamp(for: .glint, reduceMotion: false)
        let reducedGlint = LipTone.amber.lamp(for: .glint, reduceMotion: true)
        #expect(glint.shadows.contains { $0.blur == 22 })
        #expect(rest.shadows.contains { $0.blur == 10 })
        #expect(reducedGlint.shadows.allSatisfy { $0.blur == 0 })
        #expect(LipTone.unlit.lamp(for: .glint, reduceMotion: true).shadows.allSatisfy { $0.blur == 0 })
    }

    @Test func chromaTiltClampsAndMapsToRimAndCausticAndRespectsLifecycle() {
        let clamped = OLEDChromaTilt(roll: 40, pitch: -30)
        #expect(clamped.roll == 15)
        #expect(clamped.pitch == -15)

        let fromRadians = OLEDChromaTilt.fromRadians(roll: .pi / 12, pitch: -.pi / 36)
        #expect(abs(fromRadians.roll - 15) < 0.001)
        #expect(abs(fromRadians.pitch + 5) < 0.001)

        let smoothed = OLEDChromaTilt.rest.smoothed(toward: clamped, alpha: 0.15)
        #expect(abs(smoothed.roll - 2.25) < 0.001)
        #expect(abs(smoothed.pitch + 2.25) < 0.001)

        let rest = OLEDChromaTilt.rest
        #expect(rest.rimAngleDegrees(sealed: false) == 110)
        #expect(rest.causticCenter(sealed: false) == 0.5)
        #expect(clamped.rimAngleDegrees(sealed: false) == 140)
        #expect(clamped.rimAngleDegrees(sealed: true) == 110)
        #expect(clamped.causticCenter(sealed: false) > rest.causticCenter(sealed: false))
        #expect(clamped.causticCenter(sealed: true) == 0.84)
        let specular = clamped.specularOffset(scale: 1)
        #expect(specular.width != 0 && specular.height != 0)

        var lifecycle = OLEDChromaMotionLifecycle()
        let first = UUID(), second = UUID()
        #expect(!lifecycle.shouldRun)
        let started = lifecycle.acquire(first)
        #expect(started)
        #expect(lifecycle.shouldRun)
        let keptRunning = lifecycle.acquire(second)
        #expect(!keptRunning)
        let backgrounded = lifecycle.setForeground(false)
        #expect(backgrounded)
        #expect(!lifecycle.shouldRun)
        let releasedWhileHidden = lifecycle.release(first)
        #expect(!releasedWhileHidden)
        let resumed = lifecycle.setForeground(true)
        #expect(resumed)
        #expect(lifecycle.shouldRun)
        let disallowed = lifecycle.setAllowed(false)
        #expect(disallowed)
        #expect(!lifecycle.shouldRun)
        let allowed = lifecycle.setAllowed(true)
        #expect(allowed)
        #expect(lifecycle.shouldRun)
        let stopped = lifecycle.release(second)
        #expect(stopped)
        #expect(!lifecycle.shouldRun)
    }
}
