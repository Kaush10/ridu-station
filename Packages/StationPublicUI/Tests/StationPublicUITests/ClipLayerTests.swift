#if os(iOS)
@testable import StationDesignKit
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

    /// The glow shows on all four sides of the lit pixels, which still fill the mark's layout.
    @Test func lcdMarksGlowPastEveryEdgeWithoutMovingTheLayout() async throws {
        try await expectGlow(around: PublicLCDPixelGlyph(.ticket), size: CGSize(width: 11, height: 8))
        try await expectGlow(around: PublicEventsTapeCanvas(lit: 2, total: 2), size: CGSize(width: 15, height: 6))
        try await expectGlow(around: PublicEndgameStarRackCanvas(bossStars: [3]), size: CGSize(width: 25, height: 7))
        try await expectGlow(around: PublicEndgameShiyuRackCanvas(cleared: 2, total: 2), size: CGSize(width: 13, height: 7))
    }

    private func expectGlow(around mark: some View, size: CGSize) async throws {
        #expect(UIHostingController(rootView: mark).view.intrinsicContentSize == size)
        let pixels = try await composited(mark)
        #expect(pixels.luminance(atX: 0, y: 0) == 0)
        let middle = Int(page.width / 2) - 40..<Int(page.width / 2) + 40, center = Int(page.height / 2)
        let rows = (center - 40..<center + 40).filter { y in middle.contains { pixels.luminance(atX: $0, y: y) > 150 } }
        let columns = middle.filter { x in rows.contains { pixels.luminance(atX: x, y: $0) > 150 } }
        let top = try #require(rows.first), bottom = try #require(rows.last)
        let left = try #require(columns.first), right = try #require(columns.last)
        #expect(abs(bottom - top + 1 - Int(size.height)) <= 1 && abs(right - left + 1 - Int(size.width)) <= 1)
        for (edge, glow) in [("top", columns.map { pixels.luminance(atX: $0, y: top - 2) }),
                             ("bottom", columns.map { pixels.luminance(atX: $0, y: bottom + 2) }),
                             ("left", rows.map { pixels.luminance(atX: left - 2, y: $0) }),
                             ("right", rows.map { pixels.luminance(atX: right + 2, y: $0) })] {
            #expect(glow.contains { $0 > 1 }, "No glow past the \(edge) edge")
        }
    }

    /// The front frame's lower corner reaches below the film's own frame, which ends 12 points above the card's edge.
    @Test func codeFilmKeepsItsLowerCorner() async throws {
        let card = CGSize(width: 370, height: 116)
        let pixels = try await composited(CodeRewardDisplay(amount: 300, caption: "Ready to claim").frame(width: card.width))
        let left = Int((page.width - card.width) / 2), row = Int((page.height + card.height) / 2) - 12 + 1
        func brightest(_ columns: Range<Int>) -> Double {
            columns.map { pixels.luminance(atX: left + $0, y: row) }.max() ?? 0
        }
        let corner = brightest(255..<275), ground = brightest(180..<210)
        #expect(corner > ground + 28)
    }

    /// The playhead stands 3 points past its track's layout at the top and bottom.
    @Test func eventPlayheadKeepsItsFullHeight() async throws {
        let track = TodayEventTrack(elapsed: 0.5).frame(width: 200)
        #expect(UIHostingController(rootView: track).view.intrinsicContentSize.height == 12)
        let pixels = try await composited(track)
        let center = Int(page.height / 2)
        let lit = (center - 20..<center + 20).filter { pixels.luminance(atX: Int(page.width / 2), y: $0) > 150 }
        #expect(lit.count >= 17)
    }

    /// The lip shows against the page along the whole track, not only where its rounded ends leave room.
    @Test func pityMeterKeepsItsLowerLip() async throws {
        let meter = PullsMeter(fraction: 0, tone: .text).frame(width: 200)
        #expect(UIHostingController(rootView: meter).view.intrinsicContentSize.height == 6)
        let pixels = try await composited(meter)
        #expect(pixels.luminance(atX: Int(page.width / 2), y: Int(page.height / 2) + 3) > 10)
    }

    /// The lit room key is the brightest thing above the agents. Its glow has to reach past the row that holds it.
    @Test func litRoomKeyGlowsPastItsRow() async throws {
        let station = try await openScene(.endgame)
        let inputs = station.inputs, board = station.endgameBoard
        let pixels = try await composited(EndgameSquadCustomSheet(
            availableBosses: EndgameSquadScanPlanner.availableBosses(inputs: inputs, board: board),
            ownedAgents: EndgameSquadScanPlanner.ownedAgents(context: .init(inputs: inputs, board: board)),
            initialBosses: EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: board), initialPins: [:]
        ) { _, _ in })
        let top = try #require((0..<Int(page.height)).first { y in
            (45..<75).allSatisfy { pixels.luminance(atX: $0, y: y) > 220 }
        })
        #expect(pixels.luminance(atX: 60, y: top - 3) > pixels.luminance(atX: 300, y: top - 3) + 4)
    }

    /// Boss thumbnails zoom in on the face. Stripes finer than a decode at the frame's own size can hold must still show.
    @Test func bossThumbnailStaysSharpAtItsZoom() async throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString + ".png")
        let data = UIGraphicsImageRenderer(size: CGSize(width: 484, height: 668), format: .init(for: .init(displayScale: 1)))
            .pngData { renderer in
                UIColor.black.setFill()
                renderer.fill(CGRect(x: 0, y: 0, width: 484, height: 668))
                UIColor.white.setFill()
                for x in stride(from: 0, to: 484, by: 8) { renderer.fill(CGRect(x: x, y: 0, width: 4, height: 668)) }
            }
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        // Enlarge the finished layers, so one rendered pixel is one pixel of a 3x screen.
        let pixels = try await composited(EndgameBossStage(url: url, name: "Boss", weakness: nil, mode: .thumbnail(radius: 10))
            .frame(width: 40, height: 40).scaleEffect(3).environment(\.displayScale, 3))
        let row = Int(page.height / 2), columns = Int(page.width / 2) - 40..<Int(page.width / 2) + 40
        let light = columns.map { pixels.luminance(atX: $0, y: row) }
        let contrast = zip(light, light.dropFirst()).map { abs($0 - $1) }.reduce(0, +) / Double(light.count - 1)
        #expect(contrast > 40)
    }

    /// The view centered on a black page, top row first.
    private func composited(_ view: some View) async throws -> RGBAPixels {
        let window = makeHostedWindow(rootView: ZStack { PublicColor.black; view }.ignoresSafeArea(), size: page)
        defer { window.isHidden = true }
        for _ in 0..<3 { try await settleHosting(window) }
        // Core Animation draws the bottom row first. Flipping the root keeps each layer and its contents the same way up.
        window.layer.isGeometryFlipped = true
        return try rgbaPixels(of: renderedFrame(of: window)).flipped()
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
