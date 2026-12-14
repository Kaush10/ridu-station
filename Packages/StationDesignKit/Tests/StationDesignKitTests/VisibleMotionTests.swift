import SwiftUI
import Testing
@testable import StationDesignKit

struct VisibleMotionTests {
    @Test func aPartiallyVisibleTileRunsUntilItsLastPointScrollsAway() {
        typealias Activity = VisibleActivity<EmptyView>
        let tile = CGSize(width: 60, height: 84)
        let viewport = CGRect(x: -20, y: 83, width: 360, height: 600)
        #expect(Activity.intersectsViewport(viewport, size: tile))
        #expect(!Activity.intersectsViewport(viewport.offsetBy(dx: 0, dy: 1), size: tile))
        #expect(Activity.intersectsViewport(nil, size: tile))
        #expect(!Activity.intersectsViewport(nil, size: .zero))
    }

    @Test func visibleCountdownsKeepUpdatingWithReduceMotion() {
        typealias Clock = VisibleActivity<Text>
        #expect(Clock.runs(appeared: true, inViewport: true, phase: .active, reduceMotion: true, respectsReduceMotion: false))
        #expect(!Clock.runs(appeared: true, inViewport: true, phase: .inactive, reduceMotion: true, respectsReduceMotion: false))
        #expect(!Clock.runs(appeared: true, inViewport: false, phase: .active, reduceMotion: true, respectsReduceMotion: false))
    }
}
