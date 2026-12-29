#if os(iOS)
import StationDesignKit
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

    @Test func ledgerArtAndGlassShareOneChamferMask() async throws {
        let agent = try #require(try await openScene(.agents).agentsBoard.agents.first)
        let card = DeckCard(agent: agent)
        let art = DeckArtView(card: card, base: DeckRow.base(card))
        let masks = try await clipMasks(in: art.frame(width: DeckMorph.avatar, height: DeckMorph.avatar))
        #expect(masks.count <= 1)
    }

    @Test func stickerCastsItsShadowWithoutALayerShadow() async throws {
        // Use a cold URL so the Canvas must update when the transparent artwork arrives.
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".png")
        let data = UIGraphicsImageRenderer(size: CGSize(width: 104, height: 52)).pngData { renderer in
            renderer.cgContext.setFillColor(UIColor.black.cgColor)
            renderer.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: 104, height: 52))
        }
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let sticker = ZStack {
            Color.white
            EndgameRiduSticker(url: url, size: 104)
        }.ignoresSafeArea().environment(\.publicLaunchCovered, true)
        let window = makeHostedWindow(rootView: sticker, size: CGSize(width: 180, height: 180))
        defer { window.isHidden = true }
        for _ in 0..<3 { try await settleHosting(window) }
        let pixels = try rgbaPixels(of: renderedFrame(of: window))
        // The package host's safe area varies by runtime. Locate the ellipse in the rendered
        // frame, then sample just below it and beyond its curved edge at the same height.
        let ink = (7..<180).filter { pixels.luminance(atX: 90, y: $0) < 10 }
        try #require((50...54).contains(ink.count))
        let shadow = try #require(ink.first) - 7
        #expect(pixels.luminance(atX: 90, y: shadow) < 205)
        #expect(pixels.luminance(atX: 40, y: shadow) > 230)
        #expect(visibleLayers(in: window).filter { $0.shadowOpacity > 0 }.isEmpty)
    }

    @Test func expandedBossGlassReusesItsRasterWhilePaging() async throws {
        let station = try await openScene(.codex)
        let board = BossDossierBoard(station.inputs, bossName: "Dead End Butcher")
        func draw(_ height: CGFloat) throws {
            let view = BossDossierScreen(board: board, height: height, large: true)
                .frame(width: 370).environment(\.displayScale, 3)
            _ = try #require(ImageRenderer(content: view).cgImage)
        }
        try draw(232)
        let before = StationPerf.surfaceCacheCounts
        for height in stride(from: 231, through: 210, by: -3) { try draw(CGFloat(height)) }
        #expect(StationPerf.surfaceCacheCounts.misses == before.misses)
        #expect(StationPerf.surfaceCacheCounts.hits >= before.hits + 8)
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
        let layers = try await hostedLayers(in: PublicRootView(root: .today).environment(station)
            .environment(PublicNavigation(todayDeck: TodayDeckChoice(defaults: nil))))
        try #require(layers.contains { $0.bounds.size == CGSize(width: 110, height: TodayDeckLayout.railHeight) })
        let masks = layers.filter { $0.mask is CAShapeLayer }.map(\.bounds.size)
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
        try await hostedLayers(in: view).filter { $0.mask is CAShapeLayer }.map(\.bounds.size)
    }

    private func hostedLayers(in view: some View) async throws -> [CALayer] {
        let window = makeHostedWindow(rootView: view.preferredColorScheme(.dark), size: page)
        defer { window.isHidden = true }
        for _ in 0..<3 { try await settleHosting(window) }
        return visibleLayers(in: window)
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
