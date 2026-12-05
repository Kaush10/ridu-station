import StationCore
import StationDesignKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct EndgameShareSheet: View {
    let ref: EndgameCycleRef?
    @State private var showsUID = false
    @State private var showsServer = true
    @State private var art: [URL: Image] = [:]
    @State private var exporting = false
    @State private var saved = 0
    @Environment(PublicStation.self) private var station

    var body: some View {
        let inputs = station.inputs
        let format = EndgameFormat(region: inputs.region)
        let card = ref.flatMap { EndgameShareCard(inputs, ref: $0) }
        PublicSheet("Share card", size: .full) {
            if let card {
                let face = EndgameShareCardView(card: card, format: format, showsUID: showsUID, showsServer: showsServer, art: art)
                face
                    .navigationSubtitle("\(card.isOpen ? "This cycle" : "Kept cycle") · \(format.range(card.opens, card.closes))")
                    .task(id: card.artURLs) { await load(card.artURLs) }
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
                let image = render(face)
                HStack(spacing: 10) {
                    Button("Save image") { exporting = true }
                        .buttonStyle(.publicKey(.metal, fillsWidth: true))
                        .disabled(image == nil)
                    if let image {
                        ShareLink(item: image, preview: SharePreview("Endgame · \(format.range(card.opens, card.closes))", image: image)) {
                            Text("Share")
                        }
                        .buttonStyle(.publicKey(.lit, fillsWidth: true))
                    }
                }
                .fileExporter(isPresented: $exporting, item: image, defaultFilename: filename(card)) { result in
                    if case .success = result { saved += 1 }
                }
                .sensoryFeedback(PublicHaptics.success, trigger: saved)
            } else {
                Text("This cycle isn't on this phone.").publicText(EndgameStyle.detail)
            }
        }
    }

    private func render(_ face: EndgameShareCardView) -> Image? {
        let renderer = ImageRenderer(content: face.frame(width: EndgameShareCardView.width).environment(\.colorScheme, .dark))
        renderer.scale = 3
        return renderer.cgImage.map { Image(decorative: $0, scale: 3) }
    }

    private func filename(_ card: EndgameShareCard) -> String {
        let day = card.opens.formatted(.iso8601.year().month().day())
        return "endgame-\(card.ref.mode.rawValue)-\(day)"
    }

    private func load(_ urls: [URL]) async {
        for url in urls where art[url] == nil {
            guard let (data, _) = try? await URLSession.shared.data(from: url), let image = Self.image(data) else { continue }
            art[url] = image
        }
    }

    private static func image(_ data: Data) -> Image? {
        #if os(iOS)
        UIImage(data: data).map { Image(uiImage: $0) }
        #else
        nil
        #endif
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
