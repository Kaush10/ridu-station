import StationCore
import StationDesignKit
import SwiftUI

/// The deck's pinned stack, without a scroll view of its own: the page's scroll view holds it, so its section headers
/// pin under the page's head. `proxy` keeps the pinned section in place through a layout change.
struct DeckView<Top: View, Footer: View, CardMenu: View>: View {
    let kind: DeckKind
    let sections: [DeckSection]
    let layout: CodexListLayout
    var proxy: ScrollViewProxy?
    var selected: Set<String> = []
    var pace: Double = 1
    var chrome = DeckChrome.agents
    /// Where the reader's place is kept, for a page that restores it; the deck keeps its own otherwise.
    var marks: DeckScrollMarks?
    var onOpen: (DeckCard) -> Void = { _ in }
    var onTrailing: (DeckSection) -> Void = { _ in }
    var menu: (DeckCard) -> CardMenu? = { _ in nil }
    @ViewBuilder var top: () -> Top
    @ViewBuilder var footer: (DeckSection) -> Footer

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawnLayout: CodexListLayout?
    @State private var ownMarks = DeckScrollMarks()
    @State private var order: [String: Int] = [:]
    @State private var width: CGFloat = 0
    @State private var rail = ScrollPosition()

    private var drawn: CodexListLayout { drawnLayout ?? layout }
    private var visible: DeckScrollMarks { marks ?? ownMarks }

    private var crossfadeIdentity: CodexListLayout? { reduceMotion ? drawn : nil }

    var body: some View {
        LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
            top()
            Color.clear
                .frame(height: drawn == .ledger ? chrome.ledgerLead : 0)
                .animation(lead.morph, value: drawn)
            ForEach(sections) { section in
                Section {
                    ForEach(DeckBandCards.bands(in: section)) { band($0, section: section) }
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
                                   lanesAnimation: lead.morph, chrome: chrome, onTrailing: { onTrailing(section) }) { pinned in
                            if pinned { visible.pinned.insert(section.id) } else { visible.pinned.remove(section.id) }
                        }
                    }
                    .id(section.id)
                }
            }
        }
        .padding(.bottom, 8)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onAppear { if drawnLayout == nil { drawnLayout = layout } }
        .onChange(of: layout) { _, next in
            let ids = sections.flatMap(\.cards).map(\.id).filter(visible.cards.contains)
            order = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            // The pinned header is the reader's place. With none pinned the page is at its top, and stays there.
            let anchor = visible.anchor(in: sections)
            // One transaction: the proxy places the anchor against the new layout, at the content margin where
            // headers pin, and the scroll eases along with the morph.
            withAnimation(lead.crossfade) {
                drawnLayout = next
                if let anchor { proxy?.scrollTo(anchor, anchor: .top) }
                // A rail's rows are the page's rows, so it comes back to its first card.
                if next == .ledger { rail.scrollTo(edge: .leading) }
            }
        }
        .sensoryFeedback(PublicHaptics.segment, trigger: layout)
    }

    private var lead: DeckMorph.Timing { DeckMorph.Timing(visibleIndex: 0, reduceMotion: reduceMotion, pace: pace) }

    /// Under Reduce Motion the old and new layouts overlap in one slot and fade across, so nothing shifts.
    private func crossfading(@ViewBuilder _ content: () -> some View) -> some View {
        ZStack(alignment: .top) {
            content().id(crossfadeIdentity).transition(.opacity)
        }
    }

    @ViewBuilder
    private func band(_ band: DeckBandCards, section: DeckSection) -> some View {
        let top = band.isFirst ? chrome.cardLead(section, kind: kind) : 0
        let cell = section.form.cell(count: section.cards.count)
        let trail = band.isLast ? chrome.sectionGap : chrome.rowGap
        if section.form == .rail {
            crossfading {
                ScrollView(.horizontal) {
                    DeckBand(top: top, trail: trail, rowHeight: kind.rowHeight, cell: cell, pageWidth: max(width, 1)) {
                        cards(band, top: top)
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollPosition($rail)
                .scrollTargetBehavior(DeckRailSnap(stride: (cell.width ?? 0) + DeckBand.gap))
                .scrollClipDisabled()
                .scrollDisabled(drawn == .ledger)
            }
            .environment(\.deckCell, cell)
        } else {
            crossfading {
                DeckBand(top: top, trail: trail, rowHeight: kind.rowHeight, cell: cell) { cards(band, top: top) }
            }
            .environment(\.deckCell, cell)
        }
    }

    private func cards(_ band: DeckBandCards, top: CGFloat) -> some View {
        ForEach(Array(band.cards.enumerated()), id: \.element.id) { column, card in
            item(card, column: column, top: top)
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

/// The rail settles with a card at the gutter, one card and gap at a time.
private struct DeckRailSnap: ScrollTargetBehavior {
    let stride: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        guard stride > 0 else { return }
        let last = max(0, context.contentSize.width - context.containerSize.width)
        target.rect.origin.x = min(last, (target.rect.minX / stride).rounded() * stride)
    }
}

extension DeckView where Top == EmptyView, Footer == EmptyView, CardMenu == EmptyView {
    init(kind: DeckKind, sections: [DeckSection], layout: CodexListLayout, proxy: ScrollViewProxy? = nil,
         selected: Set<String> = [], pace: Double = 1, chrome: DeckChrome = .agents,
         onOpen: @escaping (DeckCard) -> Void = { _ in }) {
        self.init(kind: kind, sections: sections, layout: layout, proxy: proxy, selected: selected, pace: pace,
                  chrome: chrome, onOpen: onOpen, top: { EmptyView() }, footer: { _ in EmptyView() })
    }
}

/// A card with no menu builds no items, so a long press lifts nothing; the modifier stays put either way, so entering
/// select mode keeps every card's identity.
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

struct DeckBandCards: Identifiable {
    let section: String
    let cards: [DeckCard]
    let isFirst: Bool
    var isLast = false

    var id: String { section + "/" + cards.map(\.id).joined(separator: "|") }

    static func bands(in section: DeckSection) -> [DeckBandCards] {
        let cards = section.cards
        let columns = section.form.cell(count: cards.count).columns
        return stride(from: 0, to: cards.count, by: columns).map { start in
            let end = min(start + columns, cards.count)
            return DeckBandCards(section: section.id, cards: Array(cards[start..<end]), isFirst: start == 0,
                                 isLast: end == cards.count)
        }
    }
}

/// What the deck sees as it scrolls, kept out of observation so a scroll never re-renders the page.
final class DeckScrollMarks {
    var cards: Set<String> = []
    var pinned: Set<String> = []

    /// The reader's place: the last pinned header among `sections`, nil at the top.
    func anchor(in sections: [DeckSection]) -> String? {
        sections.last { pinned.contains($0.id) }?.id
    }
}
