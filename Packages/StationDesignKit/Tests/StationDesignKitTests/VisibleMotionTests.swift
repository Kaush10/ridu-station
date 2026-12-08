import QuartzCore
import SwiftUI
import Testing
@testable import StationDesignKit

struct VisibleMotionTests {
    @Test func haloOwnsOneOpacityAnimationOnlyWhileVisibleAndActive() throws {
        let layer = CALayer()
        for (appeared, visible, phase, reduced, expected) in [
            (true, true, ScenePhase.active, false, true), (true, false, .active, false, false),
            (true, true, .active, false, true), (true, true, .inactive, false, false),
            (true, true, .background, false, false), (true, true, .active, false, true),
            (true, true, .active, true, false), (false, true, .active, false, false),
        ] {
            let running = VisibleActivity<EmptyView>.runs(appeared: appeared, inViewport: visible,
                                                       phase: phase, reduceMotion: reduced)
            CheckInHalo.pulse(layer, running: running)
            CheckInHalo.pulse(layer, running: running)
            if expected {
                let keys = try #require(layer.animationKeys())
                #expect(keys.count == 1)
                let animation = try #require(layer.animation(forKey: keys[0]) as? CABasicAnimation)
                #expect(animation.keyPath == "opacity")
                #expect(animation.fromValue as? Double == 0.18)
                #expect(animation.toValue as? Double == 0.30)
                #expect(animation.duration == 1.6 && animation.autoreverses)
            } else {
                #expect(layer.animationKeys()?.isEmpty != false)
            }
        }
    }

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
