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
        case .hollowLamp(let text):
            HStack(spacing: 6) {
                DeckLamp(isLit: false)
                Text(text).publicText(DeckStyle.sub, color: PublicColor.muted).lineLimit(1)
            }
        case .plain(let text):
            Text(text).publicText(DeckStyle.sub).lineLimit(1)
        }
    }
}

struct DeckLaneView: View {
    let value: DeckLaneValue
    let lane: DeckLane

    var body: some View {
        switch value {
        case .figure(let text):
            Text(text).publicText(DeckStyle.laneFigure).lineLimit(1).minimumScaleFactor(0.7)
        case .unit(let text):
            Text(text).publicText(DeckStyle.laneUnit).lineLimit(1)
        case .word(let text):
            Text(text).publicText(PublicType.detail).lineLimit(1)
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
        case .support(let complete):
            SupportMark(complete: complete, size: DeckStyle.laneGrade.size)
        case .grade(let grade):
            if let grade {
                GradeLetters(text: grade, size: DeckStyle.laneGrade.size).lineLimit(1).fixedSize()
            } else {
                dash
            }
        case .stat(let figure, let name):
            VStack(alignment: .trailing, spacing: 0) {
                Text(figure).publicText(DeckStyle.laneFigure).lineLimit(1).minimumScaleFactor(0.7)
                if lane.spillsIntoName {
                    Text(name).publicText(DeckStyle.statName).lineLimit(1).fixedSize()
                } else {
                    Text(name).publicText(DeckStyle.statName).lineLimit(1).minimumScaleFactor(0.7)
                }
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
        case .icons(let icons):
            HStack(spacing: 4) {
                ForEach(Array(icons.enumerated()), id: \.offset) { OfficialIcon(url: $0.element, size: 16) }
            }
        case .dash:
            dash
        }
    }

    private var dash: some View { Text("\u{2014}").publicText(DeckStyle.laneDash) }
}

extension DeckSection {
    func headerHeight(ledger: Bool) -> CGFloat {
        if ledger { return DeckStyle.ledgerHeaderHeight }
        if case .stageBuffs = trailing { return DeckStyle.stageBuffsHeight }
        return DeckStyle.galleryHeaderHeight
    }
}

struct DeckHeader: View {
    let section: DeckSection
    let lanes: [DeckLane]
    let showsLanes: Bool
    var lanesAnimation: Animation?
    var chrome = DeckChrome.agents
    var fade: () -> CGFloat = { 0 }
    var onTrailing: () -> Void = {}
    var onPin: (Bool) -> Void = { _ in }
    @State private var pinned = false

    var body: some View {
        DeckHeaderFaces(progress: showsLanes ? 1 : 0, toLedger: showsLanes, section: section, lanes: lanes,
                        chrome: chrome, pinned: pinned, fade: fade, onTrailing: onTrailing)
            // The height is a plain frame, not part of the faces' progress, so a scroll in the morph's transaction
            // sees the header's new height.
            .frame(height: section.headerHeight(ledger: showsLanes))
            .animation(lanesAnimation, value: showsLanes)
            // The scroll view's space starts where its content rests, below every margin and inset: where headers pin.
            .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY <= 0.5 } action: {
                pinned = $0
                onPin($0)
            }
            .accessibilityElement(children: hasButton ? .contain : .combine)
            .accessibilityAddTraits(.isHeader)
    }

    private var hasButton: Bool {
        if case .stageBuffs = section.trailing { return true }
        return false
    }
}

private struct DeckHeaderFaces: View, Animatable {
    var progress: Double
    let toLedger: Bool
    let section: DeckSection
    let lanes: [DeckLane]
    let chrome: DeckChrome
    let pinned: Bool
    let fade: () -> CGFloat
    let onTrailing: () -> Void

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        ZStack {
            galleryFace.opacity(max(0, 1 - 2 * progress)).accessibilityHidden(toLedger)
                .allowsHitTesting(!toLedger)
            ledgerFace.opacity(max(0, 2 * progress - 1)).accessibilityHidden(!toLedger)
                .allowsHitTesting(toLedger)
        }
        .padding(.top, 4)
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .background {
            DeckHeaderBackdropHost(progress: progress, pinned: pinned, fade: fade)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private struct DeckHeaderBackdropHost: View {
        let progress: Double
        let pinned: Bool
        let fade: () -> CGFloat

        var body: some View {
            DeckHeaderBackdrop(progress: progress, strength: pinned ? fade() : 0)
        }
    }

    private var hasNote: Bool {
        if case .note = section.trailing { return true }
        return false
    }

    @ViewBuilder private var galleryFace: some View {
        if chrome.countFollowsTitle {
            HStack(alignment: hasNote ? .firstTextBaseline : .center, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if hasNote {
                        Text(section.title).publicText(DeckStyle.noteTitle).lineLimit(1)
                    } else {
                        Text(section.title).publicText(DeckStyle.galleryTitle).lineLimit(1)
                    }
                    if !section.count.isEmpty {
                        Text(section.count).publicText(DeckStyle.codexCount).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                switch section.trailing {
                case .note(let note):
                    Text(note).publicText(DeckStyle.note).lineLimit(1)
                case .stageBuffs(let icons):
                    DeckStageBuffsButton(icons: icons, action: onTrailing)
                case nil:
                    EmptyView()
                }
            }
            .padding(.horizontal, DeckBand.gutter + DeckStyle.headerInset)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(section.title).publicText(DeckStyle.galleryTitle).lineLimit(1)
                Spacer(minLength: 0)
                Text(section.count).publicText(DeckStyle.galleryCount).lineLimit(1)
            }
            .padding(.horizontal, DeckBand.gutter + DeckStyle.headerInset)
        }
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
                if chrome.monoLedger {
                    Text(section.title).publicText(DeckStyle.monoHeaderTitle).lineLimit(1)
                    if !section.count.isEmpty { mono(section.count, size: DeckStyle.monoCount) }
                    switch section.trailing {
                    case .note(let note): mono(note, size: DeckStyle.monoCount)
                    case .stageBuffs(let icons):
                        DeckStageBuffsButton(icons: icons, action: onTrailing).controlSize(.small).fixedSize()
                    case nil: EmptyView()
                    }
                } else {
                    Text(section.title).publicText(DeckStyle.headerTitle).lineLimit(1)
                    Text(section.count).publicText(DeckStyle.headerCount).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                ForEach(lanes, id: \.self) { lane in
                    Group {
                        if chrome.monoLedger {
                            TodayLCDText(lane.label, size: DeckStyle.monoLane, weight: .medium, tracking: 0.12,
                                         ink: PublicColor.faint)
                        } else {
                            Text(lane.label).publicText(DeckStyle.laneLabel)
                        }
                    }
                    .lineLimit(1).fixedSize()
                    .frame(width: lane.width, alignment: lane.alignment)
                }
            }
        }
        .padding(.horizontal, DeckBand.gutter)
    }

    private func mono(_ text: String, size: CGFloat) -> some View {
        Text(text).fixedPublicFont(.lcd(size, .medium)).foregroundStyle(PublicColor.muted).lineLimit(1).fixedSize()
    }
}

private struct DeckHeaderBackdrop: View {
    let progress: Double
    let strength: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let reach = strength * (36 - 14 * progress)
        GeometryReader { box in
            // At rest keep the last 10 pt soft. Once pinned, start just above the title's midpoint.
            let overlap = 10 + strength * (box.size.height * 0.62 - 10)
            VStack(spacing: 0) {
                PublicColor.ground.overlay { PublicColor.sidebarChamber.opacity(progress) }
                ZStack {
                    if !reduceTransparency && strength > 0 {
                        Rectangle().fill(.ultraThinMaterial)
                            .environment(\.colorScheme, .dark)
                            .overlay(PublicColor.black.opacity(0.45))
                            .mask {
                                LinearGradient(stops: [.init(color: PublicColor.black, location: 0),
                                                       .init(color: PublicColor.black.opacity(0.86), location: 0.34),
                                                       .init(color: PublicColor.black.opacity(0.26), location: 0.72),
                                                       .init(color: .clear, location: 1)],
                                               startPoint: .top, endPoint: .bottom)
                            }
                            .opacity(strength)
                    }
                    wash(PublicColor.ground)
                    wash(PublicColor.sidebarChamber).opacity(progress)
                }
                .frame(height: overlap + reach)
            }
            .padding(.bottom, -reach)
            .frame(height: box.size.height)
        }
    }

    private func wash(_ color: Color) -> LinearGradient {
        LinearGradient(stops: [.init(color: color, location: 0),
                               .init(color: color.opacity(0.86), location: 0.18),
                               .init(color: color.opacity(0.38), location: 0.48),
                               .init(color: color.opacity(0.08), location: 0.8),
                               .init(color: .clear, location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }
}

struct DeckStageBuffsButton: View {
    let icons: [URL?]
    let action: () -> Void
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        let small = controlSize == .small || controlSize == .mini
        let side: CGFloat = small ? 18 : 22
        Button(action: action) {
            HStack(spacing: small ? 6 : 8) {
                HStack(spacing: small ? -3 : -4) {
                    ForEach(Array(icons.enumerated()), id: \.offset) { _, icon in
                        OfficialIcon(url: icon, size: side)
                            .clipShape(.circle)
                            .background { Circle().fill(PublicColor.unlit).padding(-DeckStyle.buffRing) }
                    }
                }
                Text("Stage buffs").publicText(small ? DeckStyle.stageBuffsSmall : DeckStyle.stageBuffs).lineLimit(1)
            }
            .padding(small ? DeckStyle.stageBuffsSmallInsets : DeckStyle.stageBuffsInsets)
        }
        .buttonStyle(.glass(.station))
        .accessibilityLabel("Stage buffs")
    }
}
