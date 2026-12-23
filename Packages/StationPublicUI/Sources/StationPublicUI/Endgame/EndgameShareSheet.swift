import CoreGraphics
import StationCore
import StationDesignKit
import SwiftUI
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#endif

struct EndgameShareSheet: View {
    let ref: EndgameCycleRef?
    @State private var showsUID = false
    @State private var showsServer = true
    @State private var art: [URL: CGImage] = [:]
    @State private var exporting = false
    @State private var copied = false
    @State private var copying = false
    @State private var saved = 0
    @State private var exportFailed = false
    @Environment(PublicStation.self) private var station
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let inputs = station.inputs
        let format = EndgameFormat(region: inputs.region)
        let card = ref.flatMap { EndgameShareCard(inputs, ref: $0) }
        let stickerURL = card.flatMap {
            inputs.remoteArt ? inputs.companion.stickerURL(for: $0.stickerAgentIDs, slot: .trophyCorner) : nil
        }
        StationDrawer(.workspace, layout: .plain) {
            ZStack(alignment: .bottom) {
                RadialGradient(
                    stops: [
                        .init(color: EndgameStyle.trophyBackdropCenter, location: 0),
                        .init(color: PublicColor.ground, location: 0.70),
                    ],
                    center: UnitPoint(x: 0.5, y: 0.30),
                    startRadius: 0,
                    endRadius: 420
                )
                .ignoresSafeArea()

                if let card {
                    let previewArt = art.mapValues { Image(decorative: $0, scale: displayScale) }
                    let stickerImage = stickerURL.flatMap { previewArt[$0] }
                    let item = shareItem(card: card, region: inputs.region, stickerURL: stickerURL)
                    let allArtURLs = card.artURLs + (stickerURL.map { [$0] } ?? [])

                    VStack(spacing: 0) {
                        EndgameTrophyCardView(
                            card: card,
                            format: format,
                            showsUID: showsUID,
                            showsServer: showsServer,
                            art: previewArt,
                            stickerURL: stickerURL,
                            stickerImage: stickerImage
                        )
                        .publicCastShadow(PublicColor.black.opacity(0.95), radius: 28, y: 18, shape: .continuous(EndgameStyle.shareRadius))
                        .publicCastShadow(EndgameStyle.electricHeroCore.opacity(0.20), radius: 20, shape: .continuous(EndgameStyle.shareRadius))
                        .padding(.top, 28)
                        .task(id: allArtURLs) { await load(card, stickerURL: stickerURL) }

                        Spacer(minLength: 16)

                        actionDrawer(card: card, format: format, previewArt: previewArt, item: item)
                    }
                    .fileExporter(isPresented: $exporting, item: item, contentTypes: [.png],
                                  defaultFilename: filename(card)) { result in
                        switch result {
                        case .success: saved += 1
                        case .failure(let error as CocoaError) where error.code == .userCancelled: break
                        case .failure: exportFailed = true
                        }
                    }
                    .sensoryFeedback(PublicHaptics.success, trigger: saved)
                    .sensoryFeedback(PublicHaptics.failure, trigger: exportFailed) { _, failed in failed }
                    .alert("Couldn’t export card", isPresented: $exportFailed) {
                        Button("OK", role: .cancel) {}
                    } message: {
                        Text("Copy again or save to Files.")
                    }
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        StationDrawerHeader("Share card")
                        if inputs.account.isLinked && inputs.isReading {
                            PublicLoadingIndicator("Reading cycle results")
                        } else {
                            Text("Cycle results unavailable.").publicText(EndgameStyle.detail)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(EdgeInsets(top: 22, leading: PublicMetric.gutter, bottom: 22, trailing: PublicMetric.gutter))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
    }

    private func actionDrawer(card: EndgameShareCard, format: EndgameFormat,
                              previewArt: [URL: Image], item: RenderedSharePNG) -> some View {
        let palette = EndgameStagePalette.forAttribute(card.spotlightBoss?.weakness, hero: true)
        return VStack(spacing: 14) {
            HStack(spacing: 12) {
                ZStack(alignment: .bottomLeading) {
                    EndgameBossStage(url: card.spotlightBoss?.art ?? card.hero,
                                     name: card.spotlightBoss?.shortLabel ?? card.heroName ?? card.ref.mode.title,
                                     weakness: card.spotlightBoss?.weakness,
                                     mode: .thumbnail(radius: 6),
                                     image: (card.spotlightBoss?.art ?? card.hero).flatMap { previewArt[$0] })
                        .frame(width: 40, height: 28)
                        .frame(maxHeight: .infinity, alignment: .top)
                    palette.slabMid
                        .frame(height: 24)
                    Text(card.miniMark)
                        .publicText(PublicTextStyle(11, .black, italic: true, color: PublicColor.white, maxScale: 1))
                        .padding(EdgeInsets(top: 0, leading: 4, bottom: 5, trailing: 4))
                }
                .frame(width: 40, height: 50)
                .clipShape(.rect(cornerRadius: 6))
                .publicCastShadow(PublicColor.white.opacity(0.10), radius: 0.5, shape: .continuous(6))

                VStack(alignment: .leading, spacing: 1) {
                    Text(card.shareHeadline).publicText(EndgameStyle.trophySheetTitle)
                    Text("PNG Image · \(EndgameTrophyCardView.exportWidth) × \(EndgameTrophyCardView.exportHeight)")
                        .publicText(EndgameStyle.trophySheetSub)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            EndgameStyle.trophyDivider.frame(height: 1)

            VStack(spacing: 0) {
                ShareLink(item: item, preview: SharePreview(card.shareHeadline)) {
                    drawerActionRow(title: "Share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.plain)

                EndgameStyle.trophyDivider.frame(height: 1).padding(.leading, 16)

                Button { copyPNG(item) } label: {
                    drawerActionRow(title: copied ? "Copied" : "Copy",
                                    systemImage: copied ? "checkmark" : "doc.on.doc", busy: copying)
                }
                .buttonStyle(.plain)
                .disabled(copying)

                EndgameStyle.trophyDivider.frame(height: 1).padding(.leading, 16)

                Button { exporting = true } label: {
                    drawerActionRow(title: "Save to Files", systemImage: "folder")
                }
                .buttonStyle(.plain)
            }
            .background(EndgameStyle.trophyActionGroup, in: .rect(cornerRadius: EndgameStyle.trophyActionRadius))

            HStack(spacing: 16) {
                Toggle(isOn: $showsServer) {
                    Text("Server").publicText(EndgameStyle.detail, color: PublicColor.text)
                }
                .tint(PublicColor.up)
                Toggle(isOn: $showsUID) {
                    Text("UID").publicText(EndgameStyle.detail, color: PublicColor.text)
                }
                .tint(PublicColor.up)
            }
            .disabled(copying)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(EndgameStyle.trophyActionGroup, in: .rect(cornerRadius: EndgameStyle.trophyActionRadius))
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 20, trailing: 16))
        .background {
            UnevenRoundedRectangle(
                topLeadingRadius: EndgameStyle.trophyDrawerRadius,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: EndgameStyle.trophyDrawerRadius
            )
            .fill(EndgameStyle.trophyDrawerGround)
            .ignoresSafeArea(edges: .bottom)
        }
    }

    private func drawerActionRow(title: String, systemImage: String, busy: Bool = false) -> some View {
        HStack {
            Text(title).publicText(EndgameStyle.trophyActionRow)
            Spacer(minLength: 8)
            if busy {
                PublicLoadingIndicator("Rendering the card")
            } else {
                Image(systemName: systemImage)
                    .fixedPublicFont(.symbol(17, .regular))
                    .foregroundStyle(PublicColor.white)
            }
        }
        .frame(height: 46)
        .padding(.horizontal, 16)
        .contentShape(.rect)
    }

    /// Rendering fetches the art at export scale, so the row shows it working and a second tap waits for the first.
    private func copyPNG(_ item: RenderedSharePNG) {
        guard !copying else { return }
        copying = true
        Task {
            var data: Data?
            if let cgImage = await item.render() {
                data = await Task.detached(priority: .userInitiated) { PublicImageCache.pngData(from: cgImage) }.value
            }
            copying = false
            guard let data else {
                exportFailed = true
                return
            }
            #if canImport(UIKit)
            UIPasteboard.general.setData(data, forPasteboardType: UTType.png.identifier)
            #endif
            saved += 1
            copied = true
            try? await Task.sleep(for: .seconds(1.8))
            copied = false
        }
    }

    private func shareItem(card: EndgameShareCard, region: ServerRegion, stickerURL: URL?) -> RenderedSharePNG {
        let showUID = showsUID
        let showServer = showsServer
        let exportScale = EndgameTrophyCardView.exportScale
        let bossPixels = Self.bossMaxPixels(scale: exportScale)
        let stickerPixels = Self.stickerMaxPixels(scale: exportScale)
        let preview = art
        var sizes = Dictionary(card.artURLs.map { ($0, bossPixels) }, uniquingKeysWith: max)
        if let stickerURL { sizes[stickerURL] = stickerPixels }
        return RenderedSharePNG { [sizes] in
            let finalArt = await Self.exportArt(sizes, over: preview) {
                await PublicImageCache.shared.image(for: $0, maxPixelSize: $1)
            }
            return await MainActor.run {
                let images = finalArt.mapValues { Image(decorative: $0, scale: exportScale) }
                let face = EndgameTrophyCardView(
                    card: card,
                    format: EndgameFormat(region: region),
                    showsUID: showUID,
                    showsServer: showServer,
                    art: images,
                    stickerURL: stickerURL,
                    stickerImage: stickerURL.flatMap { images[$0] }
                )
                let renderer = ImageRenderer(content: face.environment(\.colorScheme, .dark))
                renderer.scale = exportScale
                return renderer.cgImage
            }
        }
    }

    /// The preview's art is sized for this screen, so it only stands in where the export's own size can't load.
    nonisolated static func exportArt(_ sizes: [URL: Int], over preview: [URL: CGImage],
                                      load: @Sendable (URL, Int) async -> CGImage?) async -> [URL: CGImage] {
        var art = preview
        for (url, pixels) in sizes {
            if let image = await load(url, pixels) { art[url] = image }
        }
        return art
    }

    private func filename(_ card: EndgameShareCard) -> String {
        let day = card.opens.formatted(.iso8601.year().month().day())
        return "endgame-\(card.ref.mode.rawValue)-\(day)"
    }

    private func load(_ card: EndgameShareCard, stickerURL: URL?) async {
        let scale = max(displayScale, 1)
        let bossPixels = Self.bossMaxPixels(scale: scale)
        for url in card.artURLs where art[url] == nil {
            guard !Task.isCancelled else { return }
            if let cgImage = await PublicImageCache.shared.image(for: url, maxPixelSize: bossPixels), !Task.isCancelled {
                art[url] = cgImage
            }
        }
        if let stickerURL, art[stickerURL] == nil {
            let pixels = Self.stickerMaxPixels(scale: scale)
            if let cgImage = await PublicImageCache.shared.image(for: stickerURL, maxPixelSize: pixels), !Task.isCancelled {
                art[stickerURL] = cgImage
            }
        }
    }

    private static func bossMaxPixels(scale: CGFloat) -> Int {
        PublicImageCache.bucketedPixelSize(CGSize(width: EndgameTrophyCardView.width, height: 230), scale: scale)
    }

    private static func stickerMaxPixels(scale: CGFloat) -> Int {
        PublicImageCache.bucketedPixelSize(CGSize(width: 60, height: 60), scale: scale)
    }
}

extension EndgameShareCard {
    var artURLs: [URL] { ([hero] + bosses.map(\.art)).compactMap(\.self) }

    var primaryScore: Int? {
        if ref.mode == .assault { return assault?.score }
        if case .cleared(_, _, let score) = shiyu?.outcome { return score }
        return nil
    }

    var miniMark: String {
        if let assault, ref.mode == .assault {
            return "\(assault.stars)/\(AssaultCycle.maxStars)"
        }
        if let rating = shiyu?.outcome.rating {
            return rating.rawValue
        }
        return "\(shiyu?.outcome.frontier ?? 0)/\(ShiyuCycle.frontierCount)"
    }

    var shareHeadline: String {
        if let assault, ref.mode == .assault {
            return "Deadly Assault · \(assault.stars) of \(AssaultCycle.maxStars)"
        }
        if let rating = shiyu?.outcome.rating {
            return "Shiyu Defense · Rating \(rating.rawValue)"
        }
        return ref.mode.title
    }
}

struct EndgameTrophyCardView: View {
    static let width: CGFloat = 316
    static let height: CGFloat = 395
    static let exportWidth = 1080
    static let exportHeight = 1350
    static let exportScale: CGFloat = CGFloat(exportWidth) / width

    let card: EndgameShareCard
    let format: EndgameFormat
    let showsUID: Bool
    let showsServer: Bool
    let art: [URL: Image]
    var stickerURL: URL?
    var stickerImage: Image?

    var body: some View {
        let spotlight = card.spotlightBoss
        let palette = EndgameStagePalette.forAttribute(spotlight?.weakness, hero: true)
        let showsSticker = stickerImage != nil || stickerURL != nil
        ZStack(alignment: .top) {
            ZStack(alignment: .top) {
                EndgameBossStage(
                    url: spotlight?.art,
                    name: spotlight?.shortLabel ?? card.heroName ?? card.ref.mode.title,
                    weakness: spotlight?.weakness,
                    mode: .trophyHero,
                    image: spotlight?.art.flatMap { art[$0] } ?? card.hero.flatMap { art[$0] }
                )
                .frame(width: Self.width, height: 230)

                HStack(alignment: .top) {
                    BrushWordmark(.endgame)
                        .frame(height: 22)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(card.ref.mode == .assault ? "DEADLY ASSAULT" : "SHIYU DEFENSE")
                            .publicText(EndgameStyle.trophyKicker)
                        Text(format.trophyRange(card.opens, card.closes))
                            .publicText(EndgameStyle.trophyDate)
                    }
                }
                .padding(EdgeInsets(top: 14, leading: 16, bottom: 0, trailing: 16))

                if let spotlight, let delta = card.spotlightDelta, delta > 0 {
                    VStack(alignment: .trailing, spacing: 1) {
                        PublicFigure(EndgameFormat.signed(delta), style: EndgameStyle.trophyCalloutFigure)
                            .publicGlow(PublicColor.black.opacity(0.8), radius: 3, y: 2)
                        Text(card.spotlightIsNewBest
                             ? "\(spotlight.shortLabel.uppercased()) · NEW BEST"
                             : "\(spotlight.shortLabel.uppercased()) · \(spotlight.stars) STARS")
                            .publicText(EndgameStyle.trophyCalloutSub)
                            .publicGlow(PublicColor.black.opacity(0.8), radius: 2, y: 1)
                    }
                    .rotationEffect(.degrees(-4), anchor: .topLeading)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(EdgeInsets(top: 152, leading: 16, bottom: 0, trailing: 16))
                }
            }
            .frame(width: Self.width, height: 230)
            .clipped()

            ZStack(alignment: .bottomTrailing) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center) {
                        PublicFigure(card.miniMark, style: EndgameStyle.trophyResult)
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 1) {
                            if let score = card.primaryScore {
                                PublicFigure(EndgameFormat.number(score), style: EndgameStyle.trophyScore)
                            }
                            if let change = card.cycleChange {
                                let deltaColor = change < 0 ? PublicColor.down : PublicColor.up
                                Text("\(Text(EndgameFormat.signed(change)).foregroundStyle(deltaColor).fontWeight(.bold)) vs last cycle")
                                    .publicText(EndgameStyle.trophyDeltaSub)
                            }
                        }
                    }

                    if !card.bosses.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(Array(card.bosses.prefix(3))) { boss in
                                bossPill(boss)
                            }
                        }
                    }

                    HStack(alignment: .center) {
                        Text(footerLead)
                            .publicText(EndgameStyle.trophyFooterLead)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 6)
                        if card.level > 0 {
                            Text("INTER-KNOT LV \(card.level)")
                                .publicText(EndgameStyle.trophyFooterTrail)
                                .lineLimit(1)
                        }
                    }
                    .padding(.trailing, showsSticker ? 62 : 0)
                }
                .padding(EdgeInsets(top: 12, leading: 14, bottom: 14, trailing: 14))
                .frame(width: Self.width, height: Self.height - 206, alignment: .top)
                .background {
                    LinearGradient(colors: [palette.slabTop, palette.slabMid, palette.slabBottom],
                                   startPoint: .top, endPoint: .bottom)
                        .publicCastShadow(palette.deep.opacity(0.60), radius: 12, y: -6, shape: .rounded(0))
                }
                .overlay(alignment: .top) {
                    LinearGradient(stops: EndgameStyle.chromaDividerStops, startPoint: .leading, endPoint: .trailing)
                        .frame(height: 2)
                }

                if showsSticker {
                    EndgameRiduSticker(url: stickerURL, image: stickerImage, size: 60, shadowY: 6, shadowRadius: 5)
                        .padding(EdgeInsets(top: 0, leading: 0, bottom: 2, trailing: 8))
                }
            }
            .offset(y: 206)
        }
        .frame(width: Self.width, height: Self.height, alignment: .top)
        .clipShape(.rect(cornerRadius: EndgameStyle.shareRadius))
        .overlay {
            RoundedRectangle(cornerRadius: EndgameStyle.trophyInnerRadius)
                .strokeBorder(EndgameStyle.stageBorder, lineWidth: 1)
                .padding(5)
        }
        .accessibilityElement(children: .combine)
    }

    private func bossPill(_ boss: EndgameShareCard.Boss) -> some View {
        HStack(spacing: 6) {
            EndgameBossStage(
                url: boss.art,
                name: boss.shortLabel,
                weakness: boss.weakness,
                mode: .thumbnail(radius: EndgameStyle.trophyMiniThumbRadius),
                image: boss.art.flatMap { art[$0] }
            )
            .frame(width: 28, height: 28)
            .clipShape(.rect(cornerRadius: EndgameStyle.trophyMiniThumbRadius))

            VStack(alignment: .leading, spacing: 2) {
                EndgameStars(lit: boss.stars, size: 8, spacing: 2)
                Text(EndgameFormat.number(boss.score))
                    .publicText(EndgameStyle.trophyPillScore,
                                color: boss.isHighlight ? PublicColor.white : PublicColor.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .padding(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 6))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(boss.isHighlight ? EndgameStyle.trophyPillHighlight : EndgameStyle.trophyPillGround,
                    in: .rect(cornerRadius: EndgameStyle.trophyPillRadius))
    }

    private var footerLead: String {
        var parts = [card.nickname.uppercased()]
        if showsServer {
            parts.append(EventsFormat.regionName(card.region).uppercased())
        }
        if showsUID {
            parts.append("UID \(card.uid.rawValue)")
        }
        return parts.joined(separator: " · ")
    }
}
