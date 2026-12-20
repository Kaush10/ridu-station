import Foundation
import StationCore
import Testing

struct WatchBatteryBoundsTests {
    typealias Battery = WatchStationSnapshot.Battery

    private let readAt = WatchSamples.readAt

    private func directAndDecoded(_ battery: Battery) throws -> [Battery] {
        let context = try WatchWire.applicationContext(WatchSamples.snapshot(battery: battery))
        let snapshot = try WatchWire.snapshot(in: context)
        let decoded = try #require(snapshot.battery)
        #expect(decoded == battery)
        return [battery, decoded]
    }

    @Test func maximumChargeWithNegativeCapacityHasRepresentableOverflow() throws {
        let reading = Battery(current: Int.max, max: -1, fullAt: nil, observedAt: readAt)
        for battery in try directAndDecoded(reading) {
            #expect(battery.projectedBattery(at: readAt) == Int.max)
            #expect(battery.level(at: readAt) == .overflow(Int.max))
            #expect(battery.bayFillFractions(at: readAt) == [1, 1, 1, 1])
        }
    }

    @Test func minimumChargeLeavesAllBaysEmpty() throws {
        let forecasts: [Date?] = [nil, WatchSamples.after(minutes: 1_500)]
        for fullAt in forecasts {
            let reading = Battery(current: Int.min, max: 240, fullAt: fullAt, observedAt: readAt)
            for battery in try directAndDecoded(reading) {
                #expect(battery.projectedBattery(at: readAt) == 0)
                #expect(battery.level(at: readAt) == .charging)
                #expect(battery.bayFillFractions(at: readAt) == [0, 0, 0, 0])
            }
        }
    }

    @Test(arguments: [0, -1, Int.min])
    func invalidCapacityCountsAsZero(capacity: Int) throws {
        let reading = Battery(current: 30, max: capacity, fullAt: readAt, observedAt: readAt)
        for battery in try directAndDecoded(reading) {
            #expect(battery.level(at: readAt) == .overflow(30))
            #expect(battery.bayFillFractions(at: readAt) == [0.5, 0, 0, 0])
        }
    }

    @Test func ordinaryChargingAndOverflowKeepTheirValues() {
        let charging = Battery(current: 90, max: 240, fullAt: WatchSamples.after(minutes: 900), observedAt: readAt)
        #expect(charging.bayFillFractions(at: readAt) == [1, 0.5, 0, 0])
        #expect(charging.projectedBattery(at: WatchSamples.after(minutes: 6)) == 91)

        let overCap = Battery(current: 250, max: 240, fullAt: nil, observedAt: readAt)
        #expect(overCap.level(at: readAt) == .overflow(10))
        #expect(overCap.bayFillFractions(at: readAt) == [1, 1, 1, 1])
    }
}
