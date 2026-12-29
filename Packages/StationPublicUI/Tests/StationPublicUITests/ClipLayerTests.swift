#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import StationPublicUI

/// SwiftUI clips a layer with Core Animation's corner radius when it can. When it can't, every layer under the clip gets
/// its own shape mask, and each mask is an extra offscreen pass on every frame of a scroll or morph.
@MainActor
struct ClipLayerTests {
    private let page = CGSize(width: 402, height: 874)

    @Test func galleryArtClipsWithoutShapeMasks() async throws {
        let agent = try #require(try await openScene(.agents).agentsBoard.agents.first)
        let card = DeckCard(agent: agent)
        let masks = try await clipMasks(in: DeckArtView(card: card).frame(width: 114, height: DeckCell.grid.height))
        #expect(masks.isEmpty)
    }

    @Test func eventRailCardsClipWithoutShapeMasks() async throws {
        let station = try await openScene(.events)
        let inputs = station.inputs, board = station.eventsBoard, format = EventsFormat(region: inputs.region)
        let masks = try await clipMasks(in: VStack {
            EventsRunningNowSection(events: board.runningNow, now: inputs.now, catalog: inputs.catalog,
                                    companion: inputs.companion, fallbackCover: nil, remoteArt: false, onOpen: { _ in })
            EventsBannersSection(active: board.activeBanners, upcoming: board.coming.banners, now: inputs.now,
                                 format: format, catalog: inputs.catalog, remoteArt: false)
            EventsComingCardsSection(coming: board.coming, version: board.version, versionArt: nil, format: format,
                                     catalog: inputs.catalog, companion: inputs.companion, remoteArt: false,
                                     onOpen: { _ in })
        })
        #expect(masks.isEmpty)
    }

    /// iOS 26 masks the two rounded top corners, so the card may keep one mask for all of its art.
    @Test func bossCardClipsItsArtOnce() async throws {
        let station = try await openScene(.endgame)
        guard case .live(let live) = station.endgameBoard.assault else {
            Issue.record("The fixture has no live Deadly Assault cycle")
            return
        }
        let boss = try #require(live.bosses.first)
        let masks = try await clipMasks(in: EndgameBossCardView(
            boss: boss, format: EndgameFormat(region: station.inputs.region), isLinked: true, openFits: {}
        ).environment(station).frame(width: 370))
        #expect(masks.count <= 1)
    }

    /// Nothing else on the page is as narrow and as tall as a rail tile. Clipped symbols inside one keep their small masks.
    @Test func todayRailArtClipsWithoutShapeMasks() async throws {
        let station = try await openScene(.today)
        let masks = try await clipMasks(in: PublicRootView(root: .today).environment(station)
            .environment(PublicNavigation()))
        #expect(masks.filter { $0.width <= 110 && $0.height >= TodayDeckLayout.railHeight }.isEmpty)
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

    private func clipMasks(in view: some View) async throws -> [CGSize] {
        let window = makeHostedWindow(rootView: view.preferredColorScheme(.dark), size: page)
        defer { window.isHidden = true }
        for _ in 0..<3 { try await settleHosting(window) }
        return visibleLayers(in: window).filter { $0.mask is CAShapeLayer }.map(\.bounds.size)
    }

    private func visibleLayers(in window: UIWindow) -> [CALayer] {
        func walk(_ layer: CALayer) -> [CALayer] {
            guard !layer.isHidden, layer.opacity > 0 else { return [] }
            let onScreen = layer.convert(layer.bounds, to: window.layer).intersects(window.bounds)
            return (onScreen ? [layer] : []) + (layer.sublayers ?? []).flatMap(walk)
        }
        return walk(window.layer)
    }
}
#endif
