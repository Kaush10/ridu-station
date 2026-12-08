import Foundation
import Testing
@testable import StationCore

struct ClockFuzzTests {
    @Test func serverDaysAndEventWindowsIgnoreCivilDST() throws {
        var corpus = SplitMix64(seed: 0x0400)
        // Both US and European DST transitions in 2028, plus leap day and year rollover.
        let dates = ["2028-03-12", "2028-11-05", "2028-03-26", "2028-10-29", "2028-02-29", "2029-01-01"]
        for region in ServerRegion.allCases {
            let offset: TimeInterval = switch region {
            case .america: -5 * 3600
            case .europe: 3600
            case .asia, .twHKMO: 8 * 3600
            }
            for date in dates {
                let reset = HoYoLABFixtures.time(date + "T04:00:00Z") - offset
                let day = try #require(GameDay(date))
                let start = try #require(EventTime.WallClock(date + "T04:00:00"))
                let window = try #require(EventWindow(start: .serverLocal(start), end: .instant(reset + 86_400)))
                #expect(window.interval(on: region).start == reset)
                #expect(window.status(at: reset - 1, on: region) == .upcoming)
                #expect(window.status(at: reset, on: region) == .active)
                #expect(window.status(at: reset + 86_400, on: region) == .ended)
                let offsets = [-1, 0, 1, -7200, -3600, 86_399] + (0..<12).map { _ in corpus.index(172_800) - 86_400 }
                for seconds in offsets {
                    let now = reset + Double(seconds)
                    let expected = seconds < 0 ? day.adding(days: -1) : day
                    #expect(region.clock.day(containing: now) == expected)
                    #expect(region.clock.start(of: expected) == reset + (seconds < 0 ? -86_400 : 0))
                    #expect(region.clock.nextDailyReset(after: now) == reset + (seconds < 0 ? 0 : 86_400))
                }
            }
        }
    }

    @Test func passExpiryAndStackedClaimCounts() {
        let now = StoreFixtures.now
        var corpus = SplitMix64(seed: 0x9000)
        for days in [0, 1, 29, 30, 60, 180] + (0..<32).map({ _ in corpus.index(181) }) {
            let expiry = now + Double(days * 86_400 + 1)
            let pass = TodaySnapshot.InterKnotPass.active(expiresAt: expiry)
            #expect(pass.daysLeft(at: now) == days)
            #expect(pass.polychromesToCome(at: now, claimedToday: true) == 90 * days)
            #expect(pass.polychromesToCome(at: now, claimedToday: false) == 90 * (days + 1))
            #expect(pass.isLastDay(at: expiry - 1))
            #expect(pass.daysLeft(at: expiry) == nil)
            #expect(pass.polychromesToCome(at: expiry + 1, claimedToday: nil) == 0)
        }
    }

    @Test func batteryEstimatesAcrossClockSkewAndCapacity() {
        let now = StoreFixtures.now
        var corpus = SplitMix64(seed: 0xBA77)
        for charge in [0, 1, 239, 240, 241, 300, Int.max] + (0..<40).map({ _ in corpus.index(360) }) {
            let full = now + Double(max(0, 240 - charge) * 360)
            let battery = BatteryReading(current: charge, max: 240, fullAt: full, provenance: .live(readAt: now))
            for delta in [-86_400, -1, 0, 359, 360, 86_400, corpus.index(172_800)] {
                let expected = charge >= 240 ? charge : min(240, charge + max(0, delta) / 360)
                let estimate = battery.estimated(at: now + Double(delta))
                #expect(estimate.current == expected)
                #expect(estimate.provenance == .estimated(from: now))
            }
        }
    }

    @Test func distantBatteryForecastCannotInventCharge() {
        let now = StoreFixtures.now
        let battery = BatteryReading(current: 12, max: 240, fullAt: Date(timeIntervalSince1970: 1e30),
                                     provenance: .live(readAt: now))
        #expect(battery.estimated(at: now).current == 12)
    }

    @Test func malformedWallClockSeparatorsDoNotChangeTheDate() {
        for text in ["-2028-02-29T04:00:00", "2028-02-29T-04:00:00", "2028-02-29T04::00:00",
                     "2028-02-29T04:00:00:", "2028:02:29:04:00:00"] {
            #expect(EventTime.WallClock(text) == nil, "\(text)")
        }
    }

    @Test func passDragIsMonotonicAndBoundedForAnyDistance() {
        var corpus = SplitMix64(seed: 0x334)
        let spec = TodayPassSnapSpec()
        let samples = [-Double.infinity, -1, 0, 36, Double.greatestFiniteMagnitude, .infinity]
            + (0..<128).map { _ in Double(corpus.index(100_000)) / 8 - 100 }
        let offsets = samples.sorted().map(spec.tabOffset(forPull:))
        #expect(offsets.first == 0)
        #expect(offsets.last == spec.stretchLimit)
        #expect(offsets.allSatisfy { $0.isFinite && (0...spec.stretchLimit).contains($0) })
        #expect(offsets == offsets.sorted())
        #expect(spec.tabOffset(forPull: .nan) == 0)
    }
}
