import Foundation
import SwiftUI
import Testing
@testable import StationDesignKit

struct OLEDChromaScheduleTests {
    @Test func animationOffersFramesOnlyInTheActiveScene() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let original = AnimationTimelineSchedule.animation(minimumInterval: 1.0 / 30)
        let active = OLEDChromaSeal.animationSchedule(for: .active)
        let frames = Array(active.entries(from: start, mode: .normal).prefix(31))

        #expect(frames.count == 31)
        #expect(frames == Array(original.entries(from: start, mode: .normal).prefix(31)))
        for phase in [ScenePhase.inactive, .background] {
            let paused = OLEDChromaSeal.animationSchedule(for: phase)
            var entries = paused.entries(from: start, mode: .normal)
            #expect(entries.next() == nil)
        }
    }
}
