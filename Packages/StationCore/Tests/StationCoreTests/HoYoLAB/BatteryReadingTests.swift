import Foundation
import Testing
@testable import StationCore

struct BatteryReadingTests {
    let readAt = HoYoLABFixtures.time("2026-12-04T06:29:00-05:00")
    var morningRead: BatteryReading {
        BatteryReading(current: 182, max: 240, fullAt: readAt.addingTimeInterval(20_880), provenance: .live(readAt: readAt))
    }

    @Test func sessionExpiredMorningEstimates214At941() {
        let estimate = morningRead.estimated(at: HoYoLABFixtures.fixtureNow)
        #expect(estimate.current == 214)
        #expect(estimate.max == 240)
        #expect(estimate.fullAt == HoYoLABFixtures.time("2026-12-04T12:17:00-05:00"))
        #expect(estimate.provenance == .estimated(from: readAt))
    }

    @Test func estimateAtTheReadTimeMatchesTheRead() {
        #expect(morningRead.estimated(at: readAt).current == 182)
    }

    @Test func estimateCapsAtMaxOnceFullAndKeepsItsOrigin() {
        let later = morningRead.estimated(at: HoYoLABFixtures.fixtureNow).estimated(at: HoYoLABFixtures.time("2026-12-04T13:00:00-05:00"))
        #expect(later.current == 240)
        #expect(later.provenance == .estimated(from: readAt))
    }

    @Test func overcappedBatteryNeverEstimatesDown() {
        let overcap = BatteryReading(current: 300, max: 240, fullAt: readAt, provenance: .live(readAt: readAt))
        #expect(overcap.estimated(at: HoYoLABFixtures.fixtureNow).current == 300)
    }

    @Test func estimateNeverFallsBelowTheLastRead() {
        let skewed = BatteryReading(current: 182, max: 240, fullAt: readAt.addingTimeInterval(86_400),
                                    provenance: .live(readAt: readAt))
        #expect(skewed.estimated(at: readAt).current == 182)
    }

    @Test func batterySemanticsFollowTheEstimateAtEachBoundary() {
        let full = readAt.addingTimeInterval(20_880)
        #expect([-14_401, -14_400, -1, 0].map {
            morningRead.estimated(at: full.addingTimeInterval($0)).current
        } == [199, 200, 239, 240])
        #expect(morningRead.semantic(at: full.addingTimeInterval(-14_401)) == .green)
        #expect(morningRead.semantic(at: full.addingTimeInterval(-14_400)) == .amber)
        #expect(morningRead.semantic(at: full.addingTimeInterval(-1)) == .amber)
        #expect(morningRead.semantic(at: full) == .backupBlue)
        #expect(morningRead.semantic(at: full.addingTimeInterval(172_799)) == .backupBlue)
        #expect(morningRead.semantic(at: full.addingTimeInterval(172_800)) == .overdueRed)
        #expect(morningRead.backupEstimate(at: full.addingTimeInterval(-1)) == nil)
        #expect(morningRead.backupEstimate(at: full.addingTimeInterval(1_079))?.gainedSinceCap == 0)
        #expect(morningRead.backupEstimate(at: full.addingTimeInterval(2_159))?.gainedSinceCap == 1)
        #expect(morningRead.backupEstimate(at: full.addingTimeInterval(2_160))?.gainedSinceCap == 2)

        let estimate = morningRead.backupEstimate(at: full.addingTimeInterval(1_080))
        #expect(estimate?.gainedSinceCap == 1)
        #expect(estimate?.rateSeconds == 1_080)
        #expect(estimate?.isEstimated == true)

        let capped = morningRead.estimated(at: full)
        #expect(capped.observedFullAt == full)
        #expect(capped.estimated(at: full.addingTimeInterval(172_800)).backupEstimate(
            at: full.addingTimeInterval(172_800))?.gainedSinceCap == 160)
    }

    @Test func legacyReadDecodesWithoutInventingACapTime() throws {
        let legacy = #"{"current":240,"max":240,"fullAt":500,"provenance":{"live":{"readAt":500}}}"#
        let old = try JSONDecoder().decode(BatteryReading.self, from: Data(legacy.utf8))
        let later = Date(timeIntervalSinceReferenceDate: 200_000)
        #expect(old.fullAt == Date(timeIntervalSinceReferenceDate: 500))
        #expect(old.estimated(at: later).current == 240)
        #expect(old.semantic(at: later) == .backupBlue)
        #expect(old.backupEstimate(at: later) == nil)

        let underCap = #"{"current":239,"max":240,"fullAt":500,"provenance":{"live":{"readAt":140}}}"#
        let forecast = try JSONDecoder().decode(BatteryReading.self, from: Data(underCap.utf8))
        #expect(forecast.backupEstimate(at: later)?.gainedSinceCap == 184)
    }

    @Test func backupUsesElapsedTimeAcrossTheFallClockChange() {
        let read = HoYoLABFixtures.time("2026-11-01T01:00:00-04:00")
        let full = HoYoLABFixtures.time("2026-11-01T01:06:00-04:00")
        let reading = BatteryReading(current: 239, max: 240, fullAt: full, provenance: .live(readAt: read))
        let repeatedHour = HoYoLABFixtures.time("2026-11-01T01:06:00-05:00")
        let twoDaysLater = HoYoLABFixtures.time("2026-11-03T00:06:00-05:00")
        let later = HoYoLABFixtures.time("2026-11-03T01:06:00-05:00")

        #expect(reading.estimated(at: repeatedHour).current == 240)
        #expect(reading.backupEstimate(at: repeatedHour)?.gainedSinceCap == 3)
        #expect(reading.backupEstimate(at: twoDaysLater)?.gainedSinceCap == 160)
        #expect(reading.backupEstimate(at: later)?.gainedSinceCap == 163)
        #expect(reading.semantic(at: later) == .overdueRed)
        #expect(ServerRegion.america.clock.nextDailyReset(after: repeatedHour)
            == HoYoLABFixtures.time("2026-11-01T09:00:00Z"))
    }

    @Test func backupEstimateClampsAtTheInGameCapAndSurvivesExtremeIntervals() throws {
        let full = readAt.addingTimeInterval(20_880)
        let capSeconds = Double(BackupBatteryEstimate.maxGained * 1_080)
        #expect(BackupBatteryEstimate.maxGained == 2_400)
        #expect(morningRead.backupEstimate(at: full.addingTimeInterval(capSeconds - 1))?.gainedSinceCap == 2_399)
        #expect(morningRead.backupEstimate(at: full.addingTimeInterval(capSeconds))?.gainedSinceCap == 2_400)
        #expect(morningRead.backupEstimate(at: full.addingTimeInterval(capSeconds + 86_400))?.gainedSinceCap == 2_400)
        #expect(morningRead.backupEstimate(at: .distantFuture)?.gainedSinceCap == 2_400)
        #expect(morningRead.backupEstimate(at: full.addingTimeInterval(1e30))?.gainedSinceCap == 2_400)

        let roundTripped = try JSONDecoder().decode(BatteryReading.self, from: JSONEncoder().encode(morningRead))
        #expect(roundTripped == morningRead)
        #expect(roundTripped.backupEstimate(at: .distantFuture)?.gainedSinceCap == 2_400)
    }
}
