import Testing
@testable import StationCore

struct TodayPassSnapSpecTests {
    @Test func matchesTheApprovedModeSwitchPrototype() {
        let spec = TodayPassSnapSpec()
        #expect(spec.rubberFactor == 0.55)
        #expect(spec.stretchLimit == 18)
        #expect(spec.armDistance == 36)
        #expect([spec.ticketTravelBase, spec.stubY, spec.ticketY, spec.apertureTopY] == [346, 25, 137, 18])
        #expect(spec.ticketTravelBase == 476 + spec.stubY - spec.ticketY - spec.apertureTopY)
        #expect([spec.exitLiftPt, spec.exitDropPt, spec.exitScaleFloor] == [4, 266, 0.96])
        #expect([spec.exitLiftMs, spec.exitDropMs, spec.boxDelayTowardBatteryMs, spec.boxDelayTowardPassMs] == [60, 110, 80, 60])
        #expect([spec.apertureBatteryHeight, spec.aperturePassHeight] == [222, 201])
        #expect([spec.lowerBoxBatteryHeight, spec.lowerBoxPassHeight] == [145, 247])
        #expect(spec.fitWidthPt == 334)
        #expect(spec.bodyInsetPt == 0.635)
        #expect(spec.tabOffset(forPull: -5) == 0)
        #expect(abs(spec.tabOffset(forPull: 36) - 9.42857) < 0.00001)
        #expect(spec.tabOffset(forPull: 100_000) < 18)
    }

    @Test func tabOffsetNeverProducesNaNOrOutOfBoundsOnExtremePulls() {
        let spec = TodayPassSnapSpec()
        #expect(spec.tabOffset(forPull: 0) == 0)
        #expect(spec.tabOffset(forPull: -0.0) == 0)
        #expect(spec.tabOffset(forPull: .nan) == 0)
        #expect(spec.tabOffset(forPull: -.infinity) == 0)
        #expect(spec.tabOffset(forPull: .infinity) == spec.stretchLimit)
        #expect(spec.tabOffset(forPull: .greatestFiniteMagnitude) == spec.stretchLimit)

        let tiny = spec.tabOffset(forPull: .leastNonzeroMagnitude)
        #expect(tiny.isFinite && tiny >= 0 && tiny <= spec.stretchLimit)

        for value in [-Double.infinity, -.greatestFiniteMagnitude, -1, 0, .leastNonzeroMagnitude,
                      1, 36, 100_000, .greatestFiniteMagnitude, .infinity, .nan] {
            let offset = spec.tabOffset(forPull: value)
            #expect(!offset.isNaN)
            #expect(offset.isFinite)
            #expect((0...spec.stretchLimit).contains(offset))
        }
    }
}
