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
}
