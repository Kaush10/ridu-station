import StationCore
import StationDesignKit
import SwiftUI

struct DeckTile: View {
    let card: DeckCard
    var isSelected = false
    var showsArt = true
    var showsName = true
    var onName: (CGRect) -> Void = { _ in }
    @Environment(\.deckCell) private var cell

    var body: some View {
        let plate = card.tile.resolvedPlate
        GlassTile(edge: edge, height: cell.height, isSelected: isSelected, isComing: card.isComing) {
            Group {
                if showsArt { DeckArtView(card: card) } else { Color.clear }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } disc: {
            if let mark = card.mark { GlassDisc { OfficialIcon(url: mark, size: GlassTileMetric.discIcon) } }
        } badge: {
            if case .wellChip(let rank) = card.rarity { PublicRankChip(rank.rawValue, color: rank.color, onGlass: true) }
        } plate: {
            VStack(alignment: .leading, spacing: plate == .codex ? 3 : 1) {
                HStack(alignment: plate == .compact ? .center : .top, spacing: 6) {
                    title
                    if case .chip(let rank) = card.rarity { PublicRankChip(rank.rawValue, color: rank.color) }
                }
                if !card.tile.meta.text.isEmpty || card.tile.meta.lead != .none || card.tile.grade != nil {
                    meta.frame(minHeight: plate == .roster ? nil : DeckStyle.codexLine)
                }
                if let detail = card.tile.detail {
                    Text(detail).publicText(DeckStyle.detail).lineLimit(1).frame(height: DeckStyle.codexLine)
                }
            }
        }
        .coordinateSpace(.named(DeckTile.space))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.accessibilityLabel)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    nonisolated static let space = "deckTile"

    private var edge: Color? {
        guard case .edge(let rank) = card.rarity else { return nil }
        return rank.color
    }

    private var title: some View {
        DeckTileName(card: card, isSelected: isSelected)
            .opacity(showsName ? 1 : 0)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(DeckTile.space)) } action: { onName($0) }
    }

    private var meta: some View {
        let meta = card.tile.meta
        let roster = card.tile.isRoster
        let style = isSelected ? DeckStyle.selectedMeta : DeckStyle.meta
        let ink = isSelected || roster || card.isComing ? nil
            : meta.lead == .hollowLamp ? PublicColor.muted : meta.isDim ? PublicColor.detail : PublicColor.text
        let lift: CGFloat = roster ? -1 : 1.25
        return HStack(alignment: .firstTextBaseline, spacing: roster ? 0 : 5) {
            switch meta.lead {
            case .none: EmptyView()
            case .lamp: DeckLamp().alignmentGuide(.firstTextBaseline) { $0[.bottom] + lift }
            case .hollowLamp: DeckLamp(isLit: false).alignmentGuide(.firstTextBaseline) { $0[.bottom] + lift }
            case .icon(let url): OfficialIcon(url: url, size: 14).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
            }
            Text(meta.text).publicText(style, color: ink).lineLimit(1).allowsTightening(true)
            if let grade = card.tile.grade {
                Spacer(minLength: 4)
                Text(grade).publicText(DeckStyle.grade, color: isSelected ? PublicColor.ground
                    : grade == DeckFormat.ungraded ? PublicColor.inactiveMetal : nil)
                    .lineLimit(1).fixedSize()
            }
        }
    }
}

struct DeckLamp: View {
    var isLit = true

    var body: some View {
        Group {
            if isLit {
                Circle().fill(PublicColor.liveGreen)
            } else {
                Circle().strokeBorder(PublicColor.faint, lineWidth: 1)
            }
        }
        .frame(width: DeckStyle.lamp, height: DeckStyle.lamp)
    }
}

struct DeckTileName: View {
    let card: DeckCard
    var isSelected = false

    var body: some View {
        let style = card.tile.isRoster ? DeckStyle.tileName : DeckStyle.codexName
        let ink = isSelected ? PublicColor.ground : card.isComing ? PublicColor.detail : PublicColor.text
        let text = Text(card.name).publicText(style, color: ink)
        ViewThatFits(in: .horizontal) {
            text.lineLimit(1)
            if card.tile.nameLines == 1 {
                text.fontWidth(.condensed).lineLimit(1).minimumScaleFactor(0.85).allowsTightening(true)
            } else {
                if !card.name.contains(where: \.isWhitespace) {
                    text.fontWidth(.condensed).lineLimit(1)
                }
                let wrapped = DeckFormat.bangbooTitle(card.name)
                if wrapped != card.name {
                    Text(wrapped)
                        .publicText(style, color: ink)
                        .fontWidth(.condensed)
                        .lineLimit(card.tile.nameLines)
                        .minimumScaleFactor(0.8)
                } else {
                    text.lineLimit(card.tile.nameLines)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
