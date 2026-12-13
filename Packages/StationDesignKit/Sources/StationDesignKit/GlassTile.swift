import SwiftUI

public extension Glass {
    nonisolated static var station: Glass { .regular.tint(PublicColor.glassTint) }
}

/// The V2 Glass card: art filling a 178 pt card (or the height a wider card asks for), a glass disc top-leading, an
/// optional badge top-trailing, and a Liquid Glass plate along the bottom with an optional lit edge on its top. The art
/// lenses through the glass, so the card draws no blur, mask or shadow of its own. The art draws its own shape and the
/// card never clips it, so a morph can carry the art out of the card.
public struct GlassTile<Art: View, Disc: View, Badge: View, Plate: View>: View {
    private let edge: Color?
    private let height: CGFloat
    private let isSelected: Bool
    private let isComing: Bool
    private let art: Art
    private let disc: Disc
    private let badge: Badge
    private let plate: Plate

    /// `edge` lights the plate's top. A selected card tints its plate white, so its text should turn dark. A coming card
    /// greys its art and dims its disc and edge. `height` is the 178 pt card's unless a wider card asks for its own.
    public init(edge: Color? = nil, height: CGFloat = GlassTileMetric.height, isSelected: Bool = false,
                isComing: Bool = false,
                @ViewBuilder art: () -> Art,
                @ViewBuilder disc: () -> Disc, @ViewBuilder badge: () -> Badge, @ViewBuilder plate: () -> Plate) {
        self.edge = edge
        self.height = height
        self.isSelected = isSelected
        self.isComing = isComing
        self.art = art()
        self.disc = disc()
        self.badge = badge()
        self.plate = plate()
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            art
                .saturation(isComing ? 0 : 1)
                .opacity(isComing ? GlassTileMetric.comingArt : 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            plate
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(GlassTileMetric.platePadding)
                .overlay(alignment: .top) {
                    if let edge {
                        GlassRim(color: edge)
                            .allowsHitTesting(false)
                            .opacity(isComing ? GlassTileMetric.comingEdge : 1)
                    }
                }
                .glassEffect(isSelected ? .regular.tint(GlassTileMetric.selectedTint) : .station,
                             in: .rect(cornerRadius: GlassTileMetric.plateRadius))
                .padding(GlassTileMetric.plateInset)
        }
        .frame(height: height)
        .overlay(alignment: .topLeading) {
            disc.padding(GlassTileMetric.discInset)
                .opacity(isComing ? GlassTileMetric.comingDisc : 1)
        }
        .overlay(alignment: .topTrailing) {
            badge.padding(GlassTileMetric.badgeInset)
        }
        .contentShape(.rect(cornerRadius: PublicRadius.tile, style: .continuous))
    }
}

private struct GlassRim: View {
    let color: Color

    var body: some View {
        let rim = UnevenRoundedRectangle(topLeadingRadius: GlassTileMetric.plateRadius,
                                         topTrailingRadius: GlassTileMetric.plateRadius)
        rim.fill(EllipticalGradient(colors: [color.opacity(0.46), color.opacity(0)],
                                    center: .top, endRadiusFraction: 0.58))
            .overlay {
                rim.strokeBorder(EllipticalGradient(colors: [PublicColor.white, color, color.opacity(0)],
                                                    center: .top, endRadiusFraction: 0.62),
                                 lineWidth: GlassTileMetric.edge)
            }
            .frame(height: GlassTileMetric.plateRadius + 4)
    }
}

/// The 26 pt glass circle that carries the one icon sorting a card.
public struct GlassDisc<Icon: View>: View {
    private let icon: Icon

    public init(@ViewBuilder icon: () -> Icon) {
        self.icon = icon()
    }

    public var body: some View {
        icon
            .frame(width: GlassTileMetric.discIcon, height: GlassTileMetric.discIcon)
            .frame(width: GlassTileMetric.disc, height: GlassTileMetric.disc)
            .glassEffect(.station, in: .circle)
    }
}

/// A rank letter stamped in a 20 pt square with a 1.5 pt inset ring of its colour. On glass it sits on a small glass
/// backing, for a chip over art.
public struct PublicRankChip: View {
    private let letter: String
    private let color: Color
    private let onGlass: Bool

    public init(_ letter: String, color: Color, onGlass: Bool = false) {
        self.letter = letter
        self.color = color
        self.onGlass = onGlass
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: GlassTileMetric.chipRadius)
        Text(letter)
            .publicText(GlassTileMetric.chipLetter, color: color)
            .frame(width: GlassTileMetric.chip, height: GlassTileMetric.chip)
            .overlay { shape.strokeBorder(color, lineWidth: GlassTileMetric.chipRing) }
            .glassEffect(onGlass ? .station : .identity, in: shape)
            .accessibilityLabel("Rank \(letter)")
    }
}

nonisolated public enum GlassTileMetric {
    public static let width: CGFloat = 118
    public static let height: CGFloat = 178
    public static let plateInset: CGFloat = 4
    public static let plateRadius: CGFloat = 14
    public static let platePadding = EdgeInsets(top: 6, leading: 10, bottom: 7, trailing: 10)
    public static let selectedTint = PublicColor.white
    public static let edge: CGFloat = 1
    public static let disc: CGFloat = 26
    public static let discIcon: CGFloat = 16
    public static let discInset: CGFloat = 6
    public static let badgeInset: CGFloat = 9
    public static let chip: CGFloat = 20
    public static let chipRadius: CGFloat = 4
    public static let chipRing: CGFloat = 1.5
    public static let chipLetter = PublicTextStyle(11, .black, expanded: true, maxScale: 1)
    public static let comingArt = 0.5
    public static let comingDisc = 0.6
    public static let comingEdge = comingArt * 0.4
}
