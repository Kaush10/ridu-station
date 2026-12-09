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

    @Test func scrollingPausesOnlyTheAffectedFaceAndDisappearanceReleasesTheLastFace() {
        let motion = OLEDChromaMotion()
        let first = UUID()
        let second = UUID()
        let idle = OLEDChromaActivity(visible: true, lowPower: false, scrolling: false)
        let scrolling = OLEDChromaActivity(visible: true, lowPower: false, scrolling: true)
        let lowPower = OLEDChromaActivity(visible: true, lowPower: true, scrolling: false)
        let offscreen = OLEDChromaActivity(visible: false, lowPower: false, scrolling: false)
        let start = Date(timeIntervalSinceReferenceDate: 0)

        for suspended in [scrolling, lowPower, offscreen] {
            var frames = OLEDChromaSeal.animationSchedule(for: .active, activity: suspended)
                .entries(from: start, mode: .normal)
            #expect(frames.next() == nil)
            motion.setActivity(suspended, for: first)
            #expect(!motion.hasActiveFaces)
        }

        motion.setActivity(idle, for: first)
        motion.setActivity(idle, for: second)
        motion.setActivity(scrolling, for: first)
        #expect(motion.hasActiveFaces)
        motion.release(second)
        #expect(!motion.hasActiveFaces)

        motion.setActivity(idle, for: first)
        #expect(motion.hasActiveFaces)
        var resumed = OLEDChromaSeal.animationSchedule(for: .active, activity: idle).entries(from: start, mode: .normal)
        #expect(resumed.next() == start)
        motion.setActivity(offscreen, for: first)
        #expect(!motion.hasActiveFaces)
    }
}
