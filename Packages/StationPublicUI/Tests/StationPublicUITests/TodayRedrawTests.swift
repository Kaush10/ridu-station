import Foundation
import Observation
import StationCore
import Synchronization
import Testing
@testable import StationPublicUI

struct TodayRedrawTests {
    @Test(arguments: [false, true])
    func countCuesInvalidateOnlyTheChip(reduced: Bool) throws {
        let engagement = TodayBoard.Engagement(current: 400, max: 400, lastSeen: 0, scratch: .done, video: .done)
        let display = TodayEngagementDisplay(rest: 0, of: engagement)
        let plan = try #require(TodayEngagementPlan(from: 0, to: 400, max: 400, reduceMotion: reduced))
        let counts = plan.moments.compactMap { moment -> Int? in
            if case .count(let value) = moment.cue { return value }
            return nil
        }
        let barChanges = Mutex(0)
        withObservationTracking {
            _ = display.value
            _ = display.lit
            _ = display.squashed
            _ = display.isFull
        } onChange: {
            barChanges.withLock { $0 += 1 }
        }
        let chipChanges = Mutex(0)
        for count in counts {
            withObservationTracking {
                _ = display.count
            } onChange: {
                chipChanges.withLock { $0 += 1 }
            }
            display.count = count
        }
        #expect(display.count == 400)
        #expect(chipChanges.withLock { $0 } == counts.count)
        #expect(barChanges.withLock { $0 } == 0)
        display.value = 100
        #expect(barChanges.withLock { $0 } == 1)
    }

    @Test func fourCheckpointsTakeOneForwardScan() {
        let checkpoints = (1...4).map { (number: $0, value: $0 * 100) }
        var samples = 0
        var arrivals: [Int] = []
        TodayEngagementPlan.forEachCrossing(checkpoints, value: { time in
            samples += 1
            return time * 1_000
        }) { _, time in
            arrivals.append(Int((time * 1_000).rounded()))
        }
        #expect(arrivals == [100, 200, 300, 400])
        // Starting each search at zero sampled 101 + 201 + 301 + 401 times.
        #expect(samples == 404)
    }

    @Test(arguments: [false, true])
    func checkpointCuesMatchIndependentMillisecondSearches(reduced: Bool) throws {
        for (from, to) in [(0, 400), (60, 320), (99, 101), (260, 400)] {
            let plan = try #require(TodayEngagementPlan(from: from, to: to, max: 400, reduceMotion: reduced))
            for checkpoint in 1...4 where from < checkpoint * 100 && checkpoint * 100 <= to {
                var time = 0.0
                while time < 12 {
                    let value = plan.legs.reduce(Double(from)) { value, leg in
                        value + Double(leg.to - leg.from) * leg.progress(after: time - leg.start)
                    }
                    if value >= Double(checkpoint * 100) - 0.05 { break }
                    time += 0.001
                }
                let reach = plan.moments.first { $0.cue == .reach(checkpoint) }
                #expect(reach?.time == time)
                let squash = plan.moments.first { $0.cue == .squash(checkpoint) }
                let expectedSquash: TimeInterval? = reduced ? nil : time - TodayEngagementPlan.squashLead
                #expect(squash?.time == expectedSquash)
            }
        }
    }

    @Test func boardHeadWarningMatchesIndependentDeadlineScans() async throws {
        var inputs = try await openScene(.today).inputs
        let drop = try #require(TodayBoard(inputs).activeNow.doubleDrop)
        for end in [assaultDeadline.closes, drop.window.end] {
            for offset in [-urgentWindow - 1, -urgentWindow, -1, 0] {
                inputs.now = end.addingTimeInterval(offset)
                let board = TodayBoard(inputs)
                let edge = inputs.now.addingTimeInterval(urgentWindow)
                let warning = !inputs.endgameClosingSoon.isEmpty || inputs.activeClaimable.contains(where: \.isUrgent)
                    || inputs.activeDoubleDrops.contains { $0.window.interval(on: inputs.region).end <= edge }
                #expect(board.headClosingSoon == warning)
            }
        }
    }
}
