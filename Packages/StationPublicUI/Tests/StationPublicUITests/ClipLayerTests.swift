#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import StationPublicUI

/// SwiftUI clips a layer with Core Animation's corner radius when it can. When it can't, every layer under the clip gets
/// its own shape mask, and each mask is an extra offscreen pass on every frame of a scroll or morph.
@MainActor
struct ClipLayerTests {
    @Test(arguments: [(PublicFixtureScene.agents, PublicRoot.agents), (.codex, .codex), (.events, .events),
                      (.endgame, .endgame)])
    func cardsClipWithoutShapeMasks(scene: PublicFixtureScene, root: PublicRoot) async throws {
        let window = try await host(root, scene: scene)
        defer { window.isHidden = true }
        #expect(clipMasks(in: window).isEmpty)
        let page = try #require(scrollView(in: window))
        page.contentOffset.y = min(700, page.contentSize.height - page.bounds.height)
        try await settleHosting(window)
        #expect(clipMasks(in: window).isEmpty)
    }

    /// Clipped text and symbols keep their small masks. The art behind them fills the 69 pt rail and must not have one.
    @Test func todayRailArtClipsWithoutShapeMasks() async throws {
        let window = try await host(.today, scene: .today)
        defer { window.isHidden = true }
        #expect(clipMasks(in: window).filter { $0.height >= TodayDeckLayout.railHeight }.isEmpty)
    }

    /// A canvas can't draw outside its own layer, so the layer has to reach past the digits on every side.
    @Test func dotMatrixGlowHasRoomOnEverySideWithoutMovingTheLayout() async throws {
        let digits = CGSize(width: 22, height: 32), radius: CGFloat = 7
        let display = StationDotMatrix(text: "8", metrics: PullsStyle.dialNumeral, height: digits.height, glow: .white,
                                       glowRadius: radius)
        #expect(UIHostingController(rootView: display).view.intrinsicContentSize == digits)
        let window = makeHostedWindow(rootView: display, size: CGSize(width: 200, height: 200))
        defer { window.isHidden = true }
        try await settleHosting(window)
        let canvas = try #require(visibleLayers(in: window).map(\.bounds.size).first { $0 != window.bounds.size })
        #expect(canvas == CGSize(width: digits.width + radius * 4, height: digits.height + radius * 4))
    }

    private func host(_ root: PublicRoot, scene: PublicFixtureScene) async throws -> UIWindow {
        let station = try await openScene(scene)
        let window = makeHostedWindow(
            rootView: PublicRootView(root: root).environment(station).environment(PublicNavigation())
                .preferredColorScheme(.dark),
            size: CGSize(width: 402, height: 874)
        )
        for _ in 0..<3 { try await settleHosting(window) }
        return window
    }

    private func clipMasks(in window: UIWindow) -> [CGSize] {
        visibleLayers(in: window).filter { $0.mask is CAShapeLayer }.map(\.bounds.size)
    }

    private func visibleLayers(in window: UIWindow) -> [CALayer] {
        func walk(_ layer: CALayer) -> [CALayer] {
            guard !layer.isHidden, layer.opacity > 0 else { return [] }
            let onScreen = layer.convert(layer.bounds, to: window.layer).intersects(window.bounds)
            return (onScreen ? [layer] : []) + (layer.sublayers ?? []).flatMap(walk)
        }
        return walk(window.layer)
    }

    private func scrollView(in view: UIView) -> UIScrollView? {
        if let page = view as? UIScrollView, page.contentSize.height > page.bounds.height, page.bounds.height > 500 {
            return page
        }
        return view.subviews.lazy.compactMap(scrollView).first
    }
}
#endif
