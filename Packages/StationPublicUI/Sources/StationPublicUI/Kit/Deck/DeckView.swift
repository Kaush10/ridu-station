import StationCore
import StationDesignKit
import SwiftUI

/// The deck's pinned stack, without a scroll view of its own: the page's scroll view holds it, so its section headers
/// pin under the page's head. `top` sits above the first section and scrolls away with the page; `footer` follows a
/// section's cards. `proxy` keeps the first visible section in place through a layout change. `pinInset` is how far
/// below the scroll view's top edge the headers pin: a head page's content margin, or zero in a bare scroll view.
struct DeckView<Top: View, Footer: View, CardMenu: View>: View {
    let kind: DeckKind
    let sections: [DeckSection]
    let layout: CodexListLayout
    var proxy: ScrollViewProxy?
    var pinInset: CGFloat = 0
    var selected: Set<String> = []
    var pace: Double = 1
    var onOpen: (DeckCard) -> Void = { _ in }
    /// A card's long-press menu. A card with no menu returns nil, so it lifts nothing.
    var menu: (DeckCard) -> CardMenu? = { _ in nil }
    @ViewBuilder var top: () -> Top
    @ViewBuilder var footer: (DeckSection) -> Footer

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawnLayout: CodexListLayout?
    @State private var visible = UnobservedCardSet()
    @State private var order: [String: Int] = [:]
    @State private var viewport: CGFloat = 0

    private var drawn: CodexListLayout { drawnLayout ?? layout }

    private var crossfadeIdentity: CodexListLayout? { reduceMotion ? drawn : nil }

    var body: some View {
        LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
            top()
            ForEach(sections) { section in
                Section {
                    ForEach(DeckBandCards.bands(section.cards)) { band($0) }
                    if section.cards.isEmpty, let note = section.note {
                        Text(note).publicText(DeckStyle.note)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(EdgeInsets(top: DeckBand.lead, leading: DeckBand.gutter + DeckStyle.headerInset,
                                                bottom: DeckBand.trail, trailing: DeckBand.gutter))
                    }
                    footer(section)
                } header: {
                    crossfading {
                        DeckHeader(section: section, lanes: kind.lanes, showsLanes: drawn == .ledger,
                                   lanesAnimation: lead.morph, pinInset: pinInset)
                    }
                    .id(section.id)
                }
            }
        }
        .padding(.bottom, 8)
        .onAppear { if drawnLayout == nil { drawnLayout = layout } }
        .onChange(of: layout) { _, next in
            let ids = sections.flatMap(\.cards).map(\.id).filter(visible.cards.contains)
            order = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            let anchor = sections.first { $0.cards.contains { visible.cards.contains($0.id) } }?.id
            let from = drawn
            withAnimation(lead.crossfade) { drawnLayout = next }
            if let anchor { proxy?.scrollTo(anchor, anchor: pinAnchor(anchor, from: from, to: next)) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.bounds(of: .scrollView)?.height ?? 0 } action: { viewport = $0 }
        .sensoryFeedback(PublicHaptics.segment, trigger: layout)
    }

    /// Where the anchor's header must sit now so it lands on the pin line once the layout has changed. The scroll
    /// offset holds while everything above the anchor grows or shrinks, so the anchor is placed short by that change.
    private func pinAnchor(_ anchor: String, from: CodexListLayout, to: CodexListLayout) -> UnitPoint {
        // The proxy measures from the content margin, which is where headers pin.
        let room = viewport - pinInset - DeckHeader.height(from)
        guard room > 0 else { return .top }
        let shift = height(above: anchor, in: to) - height(above: anchor, in: from)
        return UnitPoint(x: 0.5, y: -shift / room)
    }

    /// The deck's height above a section's header, top content aside, which no layout changes.
    private func height(above anchor: String, in layout: CodexListLayout) -> CGFloat {
        var total: CGFloat = 0
        for section in sections {
            if section.id == anchor { break }
            total += DeckHeader.height(layout)
            for band in DeckBandCards.bands(section.cards) {
                total += layout == .ledger ? CGFloat(band.cards.count) * kind.rowHeight
                    : (band.isFirst ? DeckBand.lead : 0) + GlassTileMetric.height + DeckBand.trail
            }
        }
        return total
    }

    private var lead: DeckMorph.Timing { DeckMorph.Timing(visibleIndex: 0, reduceMotion: reduceMotion, pace: pace) }

    /// Under Reduce Motion the old and new layouts overlap in one slot and fade across, so nothing shifts.
    private func crossfading(@ViewBuilder _ content: () -> some View) -> some View {
        ZStack(alignment: .top) {
            content().id(crossfadeIdentity).transition(.opacity)
        }
    }

    private func band(_ band: DeckBandCards) -> some View {
        let top = band.isFirst ? DeckBand.lead : 0
        return crossfading {
            DeckBand(top: top, rowHeight: kind.rowHeight) {
                ForEach(Array(band.cards.enumerated()), id: \.element.id) { column, card in
                    item(card, column: column, top: top)
                }
            }
        }
    }

    private func item(_ card: DeckCard, column: Int, top: CGFloat) -> some View {
        let isSelected = selected.contains(card.id)
        let timing = DeckMorph.Timing(visibleIndex: order[card.id], reduceMotion: reduceMotion, pace: pace)
        return Button { onOpen(card) } label: {
            DeckCardView(card: card, kind: kind, column: column, top: top, isSelected: isSelected,
                         toLedger: drawn == .ledger)
        }
        .buttonStyle(AgentsPressStyle())
        .modifier(DeckCardMenu(menu: menu(card), radius: drawn == .ledger ? PublicRadius.well : PublicRadius.tile))
        .opacity(!selected.isEmpty && !isSelected ? DeckStyle.dim : 1)
        .onScrollVisibilityChange(threshold: 0.01) { isVisible in
            if isVisible { visible.cards.insert(card.id) } else { visible.cards.remove(card.id) }
        }
        .modifier(DeckProgress(progress: drawn == .ledger ? 1 : 0))
        .animation(timing.morph, value: drawn)
        .zIndex(Double(-column))
    }
}

extension DeckView where Top == EmptyView, Footer == EmptyView, CardMenu == EmptyView {
    init(kind: DeckKind, sections: [DeckSection], layout: CodexListLayout, proxy: ScrollViewProxy? = nil,
         selected: Set<String> = [], pace: Double = 1, onOpen: @escaping (DeckCard) -> Void = { _ in }) {
        self.init(kind: kind, sections: sections, layout: layout, proxy: proxy, selected: selected, pace: pace,
                  onOpen: onOpen, top: { EmptyView() }, footer: { _ in EmptyView() })
    }
}

/// The card itself is the preview, cut to the card's shape. A card with no menu builds no items, so a long press lifts
/// nothing; the modifier stays put either way, so entering select mode keeps every card's identity.
private struct DeckCardMenu<Menu: View>: ViewModifier {
    let menu: Menu?
    let radius: CGFloat

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .contentShape(.contextMenuPreview, .rect(cornerRadius: radius, style: .continuous))
            .contextMenu { menu }
        #else
        content.contextMenu { menu }
        #endif
    }
}

private struct DeckBandCards: Identifiable {
    let cards: [DeckCard]
    let isFirst: Bool

    var id: String { cards.map(\.id).joined(separator: "|") }

    static func bands(_ cards: [DeckCard]) -> [DeckBandCards] {
        stride(from: 0, to: cards.count, by: 3).map { start in
            DeckBandCards(cards: Array(cards[start..<min(start + 3, cards.count)]), isFirst: start == 0)
        }
    }
}

private final class UnobservedCardSet {
    var cards: Set<String> = []
}
