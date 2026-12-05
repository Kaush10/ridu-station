import StationDesignKit
import SwiftUI

/// Paper `1AM7-1`.
public struct AgentTile: View {
    private let name: String
    private let art: URL?
    private let attribute: URL?
    private let rarity: PublicRarity
    private let level: String
    private let mindscape: String
    private let grade: String?
    private let starred: Bool
    private let size: CGFloat

    public init(name: String, art: URL?, attribute: URL? = nil, rarity: PublicRarity, level: String, mindscape: String,
                grade: String? = nil, starred: Bool = false, size: CGFloat = 86) {
        self.name = name
        self.art = art
        self.attribute = attribute
        self.rarity = rarity
        self.level = level
        self.mindscape = mindscape
        self.grade = grade
        self.starred = starred
        self.size = size
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CRTArt(art, focus: .center, radius: PublicRadius.tile, depth: .tile)
                .overlay(alignment: .topTrailing) {
                    if let attribute {
                        PublicRemoteImage(attribute, fit: true).frame(width: 16, height: 16).padding(5)
                    }
                }
                .overlay(alignment: .bottom) { RarityLine(rarity) }
                .clipShape(.rect(cornerRadius: PublicRadius.tile))
                .frame(width: size, height: size)
            Text(name).publicText(PublicType.tileName).lineLimit(1).padding(.top, 7)
            HStack(spacing: 0) {
                HStack(spacing: 5) {
                    if starred {
                        Circle().fill(PublicColor.text).frame(width: 5, height: 5).accessibilityLabel("Starred")
                    }
                    PublicFigure(level, unit: " · \(mindscape)", style: PublicType.figureMeta, unitStyle: PublicType.unitSmall)
                }
                Spacer(minLength: 4)
                if let grade { PublicGrade(grade, whisper: true) }
            }
            .frame(height: 17)
            .padding(.top, 1)
        }
        .frame(width: size)
        .accessibilityElement(children: .combine)
    }
}

/// Paper `1AMP-1`.
public struct BannerCard: View {
    private let title: String
    private let detail: String
    private let art: URL?
    private let focus: UnitPoint
    private let rarity: PublicRarity?
    private let lead: String?
    private let figure: String?
    private let unit: String?
    private let artHeight: CGFloat

    /// `lead` sits before the figure in the unit's style: "in " for a banner that hasn't opened ("in 7d").
    public init(title: String, detail: String, art: URL?, focus: UnitPoint = UnitPoint(x: 0.5, y: 0.3),
                rarity: PublicRarity? = nil, lead: String? = nil, figure: String? = nil, unit: String? = nil,
                artHeight: CGFloat = 150) {
        self.title = title
        self.detail = detail
        self.art = art
        self.focus = focus
        self.rarity = rarity
        self.lead = lead
        self.figure = figure
        self.unit = unit
        self.artHeight = artHeight
    }

    public var body: some View {
        VStack(spacing: 0) {
            CRTArt(art, focus: focus, radius: PublicRadius.bannerScreen, depth: .card)
                .overlay(alignment: .bottom) { if let rarity { RarityLine(rarity) } }
                .clipShape(.rect(cornerRadius: PublicRadius.bannerScreen))
                .frame(height: artHeight)
                .padding([.top, .horizontal], 6)
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).publicText(PublicType.rowTitle).lineLimit(1)
                    Text(detail).publicText(PublicType.detail).lineLimit(1)
                }
                Spacer(minLength: 8)
                if let figure {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        if let lead { Text(lead).publicText(Self.unitStyle).fixedSize() }
                        PublicFigure(figure, unit: unit, style: PublicType.figureCard, unitStyle: Self.unitStyle)
                    }
                }
            }
            .padding(EdgeInsets(top: 10, leading: 14, bottom: 12, trailing: 14))
        }
        .publicSurface(.slab(shape: .rounded(PublicRadius.banner)))
        .accessibilityElement(children: .combine)
    }

    private static let unitStyle = PublicTextStyle(12, .medium, expanded: true, color: PublicColor.muted)
}

nonisolated public struct AgentHeroTag: Hashable, Sendable {
    public var icon: URL?
    public var title: String

    public init(icon: URL?, title: String) {
        self.icon = icon
        self.title = title
    }
}

/// Paper `1AN2-1`.
public struct AgentHero: View {
    private let name: String
    private let art: URL?
    private let badge: URL?
    private let tint: Color
    private let tags: [AgentHeroTag]

    /// `tint` lights the screen behind the portrait (the agent's attribute colour, dark).
    public init(name: String, art: URL?, badge: URL? = nil, tint: Color = PublicColor.goldScreen, tags: [AgentHeroTag] = []) {
        self.name = name
        self.art = art
        self.badge = badge
        self.tint = tint
        self.tags = tags
    }

    public var body: some View {
        ZStack(alignment: .bottomLeading) {
            GeometryReader { box in
                PublicRemoteImage(art, focus: .top)
                    .frame(width: box.size.width * 280 / 342, height: box.size.width * 386 / 342)
                    .offset(x: box.size.width * 69 / 342, y: 6)
            }
            .background {
                ZStack {
                    PublicColor.heroShadow
                    RadialGradient(stops: [.init(color: tint, location: 0), .init(color: tint.opacity(0.3), location: 0.55),
                                           .init(color: tint.opacity(0), location: 1)],
                                   center: UnitPoint(x: 0.7, y: 0.35), startRadius: 0, endRadius: 300)
                }
            }
            .clipShape(.rect(cornerRadius: PublicRadius.tile))
            .crtGlass(radius: PublicRadius.tile, depth: .hero)
            if let badge {
                PublicRemoteImage(badge, fit: true)
                    .frame(width: 54, height: 54)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(EdgeInsets(top: 12, leading: 14, bottom: 0, trailing: 0))
            }
            VStack(alignment: .leading, spacing: 2) {
                ChromaticName(name)
                if !tags.isEmpty {
                    HStack(spacing: 10) {
                        ForEach(tags, id: \.self) { tag in
                            HStack(spacing: 4) {
                                PublicRemoteImage(tag.icon, fit: true).frame(width: 16, height: 16)
                                Text(tag.title)
                                    .publicText(PublicType.tileName, color: Color(rgba: 0xFFFFFFE0))
                                    .publicGlow(Color(rgba: 0x000000CC), radius: 1, y: 1)
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
        .overlay { RoundedRectangle(cornerRadius: PublicRadius.tile).strokeBorder(Color(rgba: 0x000000CC), lineWidth: 1) }
        .aspectRatio(342.0 / 282.0, contentMode: .fit)
        .accessibilityElement(children: .combine)
    }
}

public struct ChromaticName: View {
    private let name: String
    private let size: CGFloat

    public init(_ name: String, size: CGFloat = PublicType.displayName.size) {
        self.name = name
        self.size = size
    }

    public var body: some View {
        var style = PublicType.displayName
        style.size = size
        return Text(name.uppercased())
            .publicText(style)
            .textRenderer(ChromaticRenderer(offset: size >= 30 ? 2 : 1.5))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityLabel(name)
    }
}

private struct ChromaticRenderer: TextRenderer {
    let offset: CGFloat
    var displayPadding: EdgeInsets { EdgeInsets(top: 0, leading: offset + 1, bottom: 0, trailing: offset + 1) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for (shift, color) in [(offset, Color(rgba: 0xFF3C8C99)), (-offset, Color(rgba: 0x3CC8FF80))] {
            var fringe = context
            fringe.translateBy(x: shift, y: 0)
            fringe.addFilter(.colorMultiply(color))
            for line in layout { fringe.draw(line) }
        }
        for line in layout { context.draw(line) }
    }
}
