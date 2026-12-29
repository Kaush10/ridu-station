import SwiftUI
import Testing
@testable import StationDesignKit

struct VisibleMotionTests {
    #if os(macOS)
    @MainActor
    @Test func expandedDrawerAndPageExposeIndependentScrollActivity() throws {
        struct Probe: View {
            @Environment(\.oledScrollStates) var states
            let capture: ([OLEDScrollState]) -> Void

            var body: some View {
                let _ = capture(states)
                Color.clear.frame(height: 1200)
            }
        }
        _ = NSApplication.shared
        var drawer: [OLEDScrollState] = []
        var page: [OLEDScrollState] = []
        let head = PublicHead(detent: .constant(.expanded), lip: .unlit, readout: "", title: "") {
            EmptyView()
        } medium: {
            Color.clear.frame(height: 100)
        } expanded: {
            Probe { drawer = $0 }
        } content: {
            Probe { page = $0 }
        }
        let host = NSHostingView(rootView: head.frame(width: 390, height: 844))
        host.frame.size = CGSize(width: 390, height: 844)
        host.layoutSubtreeIfNeeded()
        let pageState = try #require(page.last)
        let drawerState = try #require(drawer.last)
        #expect(pageState !== drawerState)
    }
    #endif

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
