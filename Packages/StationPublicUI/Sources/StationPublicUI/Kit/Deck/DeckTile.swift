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
                        .frame(minHeight: plate == .codex ? CGFloat(card.tile.nameLines) * DeckStyle.codexLine : nil,
                               alignment: .leading)
                    if case .chip(let rank) = card.rarity { PublicRankChip(rank.rawValue, color: rank.color) }
                }
                meta
                    .frame(minHeight: plate == .roster ? nil : DeckStyle.codexLine)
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
        // 05.5: an unused set's "Not in use" sits a step dimmer than a catalog line.
        let ink = isSelected || roster || card.isComing ? nil
            : meta.lead == .hollowLamp ? PublicColor.muted : meta.isDim ? PublicColor.detail : PublicColor.text
        // A Codex plate centres its 6 pt lamp on the 12 pt line (05.3, 05.5: its foot 1.25 over the baseline).
        let lift: CGFloat = roster ? -1 : 1.25
        return HStack(alignment: .firstTextBaseline, spacing: roster ? 0 : 5) {
            switch meta.lead {
            case .none: EmptyView()
            case .lamp: DeckLamp().alignmentGuide(.firstTextBaseline) { $0[.bottom] + lift }
            case .hollowLamp: DeckLamp(isLit: false).alignmentGuide(.firstTextBaseline) { $0[.bottom] + lift }
            case .icon(let url): OfficialIcon(url: url, size: 14).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
            }
            Text(meta.text).publicText(style, color: ink).lineLimit(1)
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
        let lines = card.tile.nameLines
        let reserves = card.tile.resolvedPlate == .codex
        ViewThatFits(in: .horizontal) {
            breakingOnlyBetweenWords(lines: lines, reserves: reserves)
            ZStack(alignment: .topLeading) {
                Text(" ").publicText(style).lineLimit(lines, reservesSpace: reserves).hidden()
                // 05.7: a Codex name too long for its card shrinks to 0.85 and tightens, and never breaks: Penguinboo
                // is 65 pt at 0.85 in a 64 pt slot.
                text.lineLimit(1).minimumScaleFactor(card.tile.isRoster ? 1 : 0.85)
                    .allowsTightening(!card.tile.isRoster)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func breakingOnlyBetweenWords(lines: Int, reserves: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(words.enumerated()), id: \.offset) { _, word in
                Text(word).publicText(style).lineLimit(1).fixedSize().hidden()
            }
            text.lineLimit(lines, reservesSpace: reserves)
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }

    private var style: PublicTextStyle { card.tile.isRoster ? DeckStyle.tileName : DeckStyle.codexName }

    private var text: some View {
        let ink = isSelected ? PublicColor.ground : card.isComing ? PublicColor.detail : PublicColor.text
        return Text(card.name).publicText(style, color: ink).truncationMode(.tail)
    }

    private var words: [String] { card.name.split(whereSeparator: \.isWhitespace).map(String.init) }
}
