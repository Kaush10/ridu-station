import StationCore
import StationDesignKit
import SwiftUI

struct DeckRow: View {
    let card: DeckCard
    let kind: DeckKind
    var isSelected = false
    var showsArt = true
    var showsName = true
    var onName: (CGRect) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if showsArt { DeckArtView(card: card, base: base) } else { Color.clear }
            }
            .frame(width: DeckMorph.avatar, height: DeckMorph.avatar)
            VStack(alignment: .leading, spacing: 3) {
                DeckRowName(card: card, kind: kind)
                    .opacity(showsName ? 1 : 0)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(DeckRow.space)) } action: { onName($0) }
                DeckSubLineView(sub: card.row.sub)
            }
            .padding(.leading, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                ForEach(Array(zip(kind.lanes, card.row.lanes).enumerated()), id: \.offset) { _, lane in
                    DeckLaneView(value: lane.1, lane: lane.0).frame(width: lane.0.width, alignment: lane.0.alignment)
                }
            }
        }
        .padding(.horizontal, DeckBand.gutter)
        .frame(height: kind.rowHeight)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: PublicRadius.well).fill(PublicColor.bezel)
                    .padding(.horizontal, 8).padding(.vertical, 4)
            }
        }
        .coordinateSpace(.named(DeckRow.space))
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.accessibilityLabel)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    nonisolated static let space = "deckRow"

    var base: Color? { DeckRow.base(card) }

    static func base(_ card: DeckCard) -> Color? {
        guard case .edge(let rank) = card.rarity else { return nil }
        return card.isComing ? rank.color.opacity(GlassTileMetric.comingEdge) : rank.color
    }
}

struct DeckRowName: View {
    let card: DeckCard
    let kind: DeckKind

    var body: some View {
        Text(card.name)
            .publicText(kind == .bosses ? DeckStyle.bossRowName : DeckStyle.rowName,
                        color: card.isComing ? PublicColor.detail : nil)
            .lineLimit(kind == .bosses ? 2 : 1)
    }
}

private struct DeckSubLineView: View {
    let sub: DeckSubLine

    var body: some View {
        switch sub {
        case .none:
            EmptyView()
        case .icons(let icons, let text):
            HStack(spacing: 4) {
                ForEach(Array(icons.enumerated()), id: \.offset) { OfficialIcon(url: $0.element, size: 16) }
                Text(text).publicText(DeckStyle.sub).lineLimit(1).padding(.leading, 2)
            }
        case .lamp(let text):
            HStack(spacing: 6) {
                DeckLamp()
                Text(text).publicText(DeckStyle.sub).lineLimit(1)
            }
        case .plain(let text):
            Text(text).publicText(DeckStyle.sub).lineLimit(1)
        }
    }
}

private struct DeckLaneView: View {
    let value: DeckLaneValue
    let lane: DeckLane

    var body: some View {
        switch value {
        case .figure(let text):
            Text(text).publicText(DeckStyle.laneFigure).lineLimit(1).minimumScaleFactor(0.7)
        case .unit(let text):
            Text(text).publicText(DeckStyle.laneUnit).lineLimit(1)
        case .pips(let filled, let total):
            HStack(spacing: 2) {
                ForEach(0..<total, id: \.self) { index in
                    let pip = RoundedRectangle(cornerRadius: DeckStyle.pipRadius)
                    if index < filled {
                        pip.fill(PublicColor.figureDim)
                    } else {
                        pip.strokeBorder(PublicColor.inactiveMetal, lineWidth: 1)
                    }
                }
                .frame(width: DeckStyle.pip.width, height: DeckStyle.pip.height)
            }
            .accessibilityLabel("\(filled) of \(total) discs")
        case .grade(let grade):
            if let grade {
                Text(grade).publicText(DeckStyle.laneGrade).lineLimit(1).fixedSize()
            } else {
                dash
            }
        case .stat(let figure, let name):
            VStack(alignment: .trailing, spacing: 0) {
                Text(figure).publicText(DeckStyle.laneFigure).lineLimit(1).minimumScaleFactor(0.7)
                Text(name).publicText(DeckStyle.statName).lineLimit(1).minimumScaleFactor(0.7)
            }
        case .chip(let rank):
            PublicRankChip(rank.rawValue, color: rank.color)
        case .yours(let text):
            if let text {
                HStack(spacing: 6) {
                    DeckLamp()
                    Text(text).publicText(DeckStyle.yours).lineLimit(1).minimumScaleFactor(0.8)
                }
            } else {
                dash
            }
        case .res(let entries):
            VStack(alignment: .leading, spacing: 2) {
                ForEach(entries, id: \.self) { entry in
                    HStack(spacing: 3) {
                        OfficialIcon(url: entry.icon, size: 16)
                        Text(entry.value).publicText(DeckStyle.res, color: entry.isWeak ? PublicColor.up : PublicColor.down)
                    }
                }
            }
        case .dash:
            dash
        }
    }

    private var dash: some View { Text("\u{2014}").publicText(DeckStyle.laneDash) }
}

/// A section's header in both faces. Gallery (02.1) is the big title and count on the ground, with a hairline once it
/// pins; Ledger (01.3) is the chamber strip with the lane labels. The two cross on the morph's own progress, so M2 keeps
/// one source of timing.
struct DeckHeader: View {
    let section: DeckSection
    let lanes: [DeckLane]
    let showsLanes: Bool
    var lanesAnimation: Animation?
    var onPin: (Bool) -> Void = { _ in }
    @State private var pinned = false

    static func height(_ layout: CodexListLayout) -> CGFloat {
        layout == .ledger ? DeckStyle.headerHeight : DeckStyle.galleryHeaderHeight
    }

    var body: some View {
        DeckHeaderFaces(progress: showsLanes ? 1 : 0, toLedger: showsLanes, section: section, lanes: lanes,
                        pinned: pinned)
            // The height is a plain frame, not part of the faces' progress, so a scroll in the morph's transaction
            // sees the header's new height.
            .frame(height: Self.height(showsLanes ? .ledger : .gallery))
            .animation(lanesAnimation, value: showsLanes)
            // The scroll view's space starts where its content rests, below every margin and inset: where headers pin.
            .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY <= 0.5 } action: {
                pinned = $0
                onPin($0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct DeckHeaderFaces: View, Animatable {
    var progress: Double
    let toLedger: Bool
    let section: DeckSection
    let lanes: [DeckLane]
    let pinned: Bool

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let ledger = DeckMorph.shown(progress, arriving: toLedger)
        let gallery = DeckMorph.shown(1 - progress, arriving: !toLedger)
        ZStack {
            galleryFace.opacity(gallery).accessibilityHidden(gallery < 0.5)
            ledgerFace.opacity(ledger).accessibilityHidden(ledger < 0.5)
        }
        .frame(maxHeight: .infinity)
        .background {
            ZStack {
                PublicColor.ground
                    .overlay(alignment: .bottom) {
                        if pinned { Rectangle().fill(PublicColor.sidebarSelection).frame(height: 1).offset(y: 1) }
                    }
                    .opacity(gallery)
                PublicColor.sidebarChamber
                    .overlay(alignment: .top) { Rectangle().fill(PublicColor.sidebarSelection).frame(height: 1) }
                    .overlay(alignment: .bottom) { Rectangle().fill(PublicColor.sidebarSelection).frame(height: 1) }
                    .opacity(ledger)
            }
        }
    }

    private var galleryFace: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(section.title).publicText(DeckStyle.galleryTitle).lineLimit(1)
            Spacer(minLength: 0)
            Text(section.count).publicText(DeckStyle.galleryCount).lineLimit(1)
        }
        .padding(.horizontal, DeckBand.gutter + DeckStyle.headerInset)
    }

    private var ledgerFace: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                switch section.icon {
                case .star: Image(systemName: "star.fill").publicText(DeckStyle.headerStar)
                case .icon(let url): OfficialIcon(url: url, size: 14)
                case .lamp: DeckLamp()
                case nil: EmptyView()
                }
                Text(section.title).publicText(DeckStyle.headerTitle).lineLimit(1)
                Text(section.count).publicText(DeckStyle.headerCount).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                ForEach(lanes, id: \.self) { lane in
                    Text(lane.label).publicText(DeckStyle.laneLabel).lineLimit(1).fixedSize()
                        .frame(width: lane.width, alignment: lane.alignment)
                }
            }
        }
        .padding(.horizontal, DeckBand.gutter)
    }
}
