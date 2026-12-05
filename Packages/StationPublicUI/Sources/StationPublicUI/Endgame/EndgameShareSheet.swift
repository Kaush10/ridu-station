import CoreGraphics
import StationCore
import StationDesignKit
import SwiftUI
import UniformTypeIdentifiers

struct EndgameShareSheet: View {
    let ref: EndgameCycleRef?
    @State private var showsUID = false
    @State private var showsServer = true
    @State private var art: [URL: CGImage] = [:]
    @State private var exporting = false
    @State private var saved = 0
    @Environment(PublicStation.self) private var station
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let inputs = station.inputs
        let format = EndgameFormat(region: inputs.region)
        let card = ref.flatMap { EndgameShareCard(inputs, ref: $0) }
        PublicSheet("Share card", size: .full) {
            if let card {
                let previewArt = art.mapValues { Image(decorative: $0, scale: displayScale) }
                let face = EndgameShareCardView(card: card, format: format, showsUID: showsUID, showsServer: showsServer,
                                                art: previewArt)
                let item = shareItem(card: card, region: inputs.region)
                face
                    .navigationSubtitle("\(card.isOpen ? "This cycle" : "Kept cycle") · \(format.range(card.opens, card.closes))")
                    .task(id: card.artURLs) { await load(card) }
                VStack(spacing: 0) {
                    Toggle(isOn: $showsUID) { Text("Show UID").publicText(EndgameStyle.toggle) }
                        .padding(.vertical, 10)
                    EndgameHairline()
                    Toggle(isOn: $showsServer) { Text("Show server").publicText(EndgameStyle.toggle) }
                        .padding(.vertical, 10)
                }
                .tint(PublicColor.up)
                .padding(.horizontal, 16)
                .padding(.vertical, 2)
                .publicSurface(.slab())
                HStack(spacing: 10) {
                    Button("Save image") { exporting = true }
                        .buttonStyle(.publicKey(.metal, fillsWidth: true))
                    ShareLink(item: item, preview: SharePreview("Endgame · \(format.range(card.opens, card.closes))")) {
                        Text("Share")
                    }
                    .buttonStyle(.publicKey(.lit, fillsWidth: true))
                }
                .fileExporter(isPresented: $exporting, item: item, contentTypes: [.png],
                              defaultFilename: filename(card)) { result in
                    if case .success = result { saved += 1 }
                }
                .sensoryFeedback(PublicHaptics.success, trigger: saved)
            } else {
                Text("This cycle isn't on this phone.").publicText(EndgameStyle.detail)
            }
        }
    }

    private func shareItem(card: EndgameShareCard, region: ServerRegion) -> RenderedSharePNG {
        let showUID = showsUID
        let showServer = showsServer
        let scale = max(displayScale, 1)
        let heroPixels = Self.heroMaxPixels(scale: scale)
        let bossPixels = Self.bossMaxPixels(scale: scale)
        let existingArt = art
        return RenderedSharePNG {
            var resolved = existingArt
            if let heroURL = card.hero, resolved[heroURL] == nil,
               let cgImage = await PublicImageCache.shared.image(for: heroURL, maxPixelSize: heroPixels) {
                resolved[heroURL] = cgImage
            }
            for url in card.bosses.compactMap(\.art) where resolved[url] == nil {
                if let cgImage = await PublicImageCache.shared.image(for: url, maxPixelSize: bossPixels) {
                    resolved[url] = cgImage
                }
            }
            let finalArt = resolved
            return await MainActor.run {
                let images = finalArt.mapValues { Image(decorative: $0, scale: scale) }
                let face = EndgameShareCardView(card: card, format: EndgameFormat(region: region),
                                                showsUID: showUID, showsServer: showServer, art: images)
                let renderer = ImageRenderer(content: face.frame(width: EndgameShareCardView.width)
                    .environment(\.colorScheme, .dark))
                renderer.scale = scale
                return renderer.cgImage
            }
        }
    }

    private func filename(_ card: EndgameShareCard) -> String {
        let day = card.opens.formatted(.iso8601.year().month().day())
        return "endgame-\(card.ref.mode.rawValue)-\(day)"
    }

    private func load(_ card: EndgameShareCard) async {
        let scale = max(displayScale, 1)
        if let heroURL = card.hero, art[heroURL] == nil,
           let cgImage = await PublicImageCache.shared.image(for: heroURL, maxPixelSize: Self.heroMaxPixels(scale: scale)),
           !Task.isCancelled {
            art[heroURL] = cgImage
        }
        let bossPixels = Self.bossMaxPixels(scale: scale)
        for url in card.bosses.compactMap(\.art) where art[url] == nil {
            guard !Task.isCancelled else { return }
            if let cgImage = await PublicImageCache.shared.image(for: url, maxPixelSize: bossPixels), !Task.isCancelled {
                art[url] = cgImage
            }
        }
    }

    private static func heroMaxPixels(scale: CGFloat) -> Int {
        PublicImageCache.bucketedPixelSize(CGSize(width: 230, height: 300), scale: scale)
    }

    private static func bossMaxPixels(scale: CGFloat) -> Int {
        PublicImageCache.bucketedPixelSize(CGSize(width: 120, height: 64), scale: scale)
    }
}

extension EndgameShareCard {
    var artURLs: [URL] { ([hero] + bosses.map(\.art)).compactMap(\.self) }
}

struct EndgameShareCardView: View {
    static let width: CGFloat = 370

    let card: EndgameShareCard
    let format: EndgameFormat
    let showsUID: Bool
    let showsServer: Bool
    let art: [URL: Image]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BrushWordmark(.endgame).frame(height: 26).padding(.top, 2)
            Spacer(minLength: 150)
            ChromaticName(card.nickname)
            if let line { Text(line).publicText(EndgameStyle.detail).padding(.top, 2) }
            HStack(spacing: 8) {
                EndgameShareWell(title: EndgameMode.assault.title) {
                    if let assault = card.assault {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            EndgameStarShape().fill(PublicColor.text).frame(width: 16, height: 16)
                            PublicFigure("\(assault.stars)", unit: " of \(AssaultCycle.maxStars)", style: EndgameStyle.figure,
                                         unitStyle: EndgameStyle.unit)
                        }
                    }
                } score: {
                    card.assault.map { EndgameFormat.number($0.score) }
                }
                EndgameShareWell(title: EndgameMode.shiyu.title) {
                    if let shiyu = card.shiyu {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            EndgameRatingGlyph(rating: shiyu.outcome.rating, style: EndgameStyle.shareGlyph)
                            Text("\(shiyu.outcome.frontier) of \(ShiyuCycle.frontierCount)").publicText(EndgameStyle.unit)
                        }
                    }
                } score: {
                    card.shiyu.flatMap { shiyu in
                        if case .cleared(_, _, let score) = shiyu.outcome { score.map(EndgameFormat.number) } else { nil }
                    }
                }
            }
            .padding(.top, 14)
            if !card.bosses.isEmpty {
                HStack(spacing: 8) {
                    ForEach(card.bosses) { boss in
                        VStack(spacing: 6) {
                            EndgameArt(url: boss.art, name: boss.name, radius: 12, depth: .tile, initials: EndgameStyle.faceInitials,
                                       image: boss.art.flatMap { art[$0] })
                                .frame(height: 64)
                            EndgameStars(lit: boss.stars, size: 11, spacing: 3)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 12)
            }
        }
        .padding(20)
        .frame(width: Self.width, alignment: .leading)
        .background(alignment: .topTrailing) { hero }
        .background {
            LinearGradient(stops: EndgameStyle.shareStops, startPoint: .top, endPoint: .bottom)
        }
        .clipShape(.rect(cornerRadius: 28))
        .overlay { RoundedRectangle(cornerRadius: EndgameStyle.shareRadius).strokeBorder(Color(rgba: 0xFFFFFF14), lineWidth: 1) }
        .accessibilityElement(children: .combine)
    }

    private var line: String? {
        var parts: [String] = []
        if showsUID { parts.append("UID \(card.uid.rawValue)") }
        if showsServer { parts.append("\(EventsFormat.regionName(card.region)) server") }
        parts.append(format.range(card.opens, card.closes))
        return parts.joined(separator: " · ")
    }

    private var hero: some View {
        EndgameArt(url: card.hero, name: card.heroName ?? "", tint: PublicColor.muted, focus: .top, radius: 0, depth: .hero,
                   initials: EndgameStyle.bossInitials, image: card.hero.flatMap { art[$0] })
            .frame(width: 230, height: 300)
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0.55), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.4)],
                               startPoint: .leading, endPoint: .trailing)
            }
    }
}

private struct EndgameShareWell<Mark: View>: View {
    let title: String
    let mark: Mark
    let score: String?

    init(title: String, @ViewBuilder mark: () -> Mark, score: () -> String?) {
        self.title = title
        self.mark = mark()
        self.score = score()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).publicText(EndgameStyle.muted)
            mark
            if let score { PublicFigure(score, style: EndgameStyle.sideFigure) }
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .publicSurface(.well(radius: 18))
    }
}
