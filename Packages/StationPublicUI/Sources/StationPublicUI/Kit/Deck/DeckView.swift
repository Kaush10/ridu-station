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
    var marks: UnobservedScrollMarks?
    var onOpen: (DeckCard) -> Void = { _ in }
    var onTrailing: (DeckSection) -> Void = { _ in }
    var menu: (DeckCard) -> CardMenu? = { _ in nil }
    @ViewBuilder var top: () -> Top
    @ViewBuilder var footer: (DeckSection) -> Footer

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawnLayout: CodexListLayout?
    @State private var ownMarks = UnobservedScrollMarks()
    @State private var order: [String: Int] = [:]
    @State private var width: CGFloat = 0
    @State private var rail = ScrollPosition()
    @State private var fades = DeckHeaderFades()

    private var drawn: CodexListLayout { drawnLayout ?? layout }
    private var visible: UnobservedScrollMarks { marks ?? ownMarks }

    private var crossfadeIdentity: CodexListLayout? { reduceMotion ? drawn : nil }

    var body: some View {
        let tracksPage = marks != nil
        LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
            top()
            Color.clear
                .frame(height: chrome.topSpacing(for: drawn))
                .animation(lead.morph, value: drawn)
            ForEach(sections) { section in
                let bands = DeckBandCards.bands(in: section)
                Section {
                    ForEach(bands) { band in
                        let edge = band.isFirst || band.isLast
                        self.band(band, section: section)
                            .onGeometryChange(for: CGRect.self) {
                                tracksPage ? $0.frame(in: NamedCoordinateSpace.deckPage) : $0.frame(in: .scrollView(axis: .vertical))
                            } action: { visible.bands[band.id] = $0 }
                            .onGeometryChange(for: CGRect.self) {
                                edge ? $0.frame(in: .scrollView(axis: .vertical)) : .zero
                            } action: {
                                fades.update(band, frame: $0, section: section, ledger: drawn == .ledger)
                            }
                            .onDisappear {
                                visible.bands[band.id] = nil
                                fades.remove(band)
                            }
                    }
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
                                   lanesAnimation: lead.morph, chrome: chrome, fade: { fades.strength(in: bands) },
                                   onTrailing: { onTrailing(section) }) { pinned in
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
            order = DeckMorph.order(sections, visible: visible.cards)
            let anchor = visible.anchor(in: sections)
            withAnimation(lead.crossfade) {
                drawnLayout = next
                if let anchor { proxy?.scrollTo(anchor.id, anchor: anchor.anchor) }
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
        let top = band.isFirst ? DeckBand.lead : 0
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
                .contentMargins(.leading, DeckBand.gutter, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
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
    let id: String
    let section: String
    let cards: [DeckCard]
    let isFirst: Bool
    var isLast = false

    init(section: String, cards: [DeckCard], isFirst: Bool, isLast: Bool = false) {
        self.section = section
        self.cards = cards
        self.isFirst = isFirst
        self.isLast = isLast
        var composed = section
        composed.append("/")
        for (idx, card) in cards.enumerated() {
            if idx > 0 { composed.append("|") }
            composed.append(card.id)
        }
        self.id = composed
    }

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

/// Only observe the two short ramps at a section's edges. In the middle both bands can be offscreen.
@Observable final class DeckHeaderFades {
    private var limits: [String: CGFloat] = [:]

    func update(_ band: DeckBandCards, frame: CGRect, section: DeckSection, ledger: Bool) {
        guard band.isFirst || band.isLast else { return }
        let header = section.headerHeight(ledger: ledger)
        let rise = header - frame.minY - (ledger ? 0 : DeckBand.lead)
        let room = frame.maxY - header
        let value = max(0, min(1, band.isFirst ? rise / 24 : 1, band.isLast ? room / 44 : 1))
        let id = band.id
        if limits[id] != value { limits[id] = value }
    }

    func remove(_ band: DeckBandCards) {
        if band.isFirst || band.isLast { limits[band.id] = nil }
    }

    func strength(in bands: [DeckBandCards]) -> CGFloat {
        guard let first = bands.first, let last = bands.last else { return 0 }
        return min(limits[first.id] ?? 1, limits[last.id] ?? 1)
    }
}

/// Paging should not redraw the list behind a sheet.
final class DeckPageMark<Item> {
    var item: Item?
}

final class UnobservedScrollMarks {
    var cards: Set<String> = []
    var pinned: Set<String> = []
    /// Each drawn band's frame in the page's content (`deckPage`), where the head's recede does not move it.
    var bands: [String: CGRect] = [:]
    /// The page's height between its insets (its container), the span a scroll anchor is measured in.
    var viewport: CGFloat = 0
    /// How far the page is scrolled from its top, in the space `ScrollPosition.scrollTo(y:)` takes.
    var top: CGFloat = 0
    /// Where the page last came to rest. The head scales the page while it is open, so a place read then is off.
    var settled: DeckPlace?

    /// Keep the visible cards under their heading when changing layouts, even deep in a long section.
    func anchor(in sections: [DeckSection]) -> DeckPlace? {
        guard let index = sections.lastIndex(where: { pinned.contains($0.id) }) else { return nil }
        // The last band can already be under the pin while the next section is visible.
        return place(in: Array(sections[index...])) ?? DeckPlace(id: sections[index].id, anchor: .top)
    }

    /// A drawer can page away from its opening card. Only move if the destination is obscured.
    func bandToReveal(in sections: [DeckSection], ledger: Bool, matching matches: (DeckCard) -> Bool) -> String? {
        for section in sections {
            for band in DeckBandCards.bands(in: section) where band.cards.contains(where: matches) {
                if let frame = bands[band.id], frame.minY >= top + section.headerHeight(ledger: ledger) - 1,
                   frame.maxY <= top + viewport + 1 { return nil }
                return band.id
            }
        }
        return nil
    }

    /// The first band whose top is in view, and the anchor that lands it back at the same offset.
    func place(in sections: [DeckSection]) -> DeckPlace? {
        let ids = Set(sections.flatMap { DeckBandCards.bands(in: $0).map(\.id) })
        guard let (id, frame) = bands.filter({ ids.contains($0.key) && $0.value.minY >= top })
                .min(by: { $0.value.minY < $1.value.minY }),
              viewport > frame.height
        else { return nil }
        return DeckPlace(id: id, anchor: UnitPoint(x: 0.5, y: (frame.minY - top) / (viewport - frame.height)))
    }
}

extension NamedCoordinateSpace {
    /// A page that keeps its place names its scroll content's root with this, so a deck measures its bands in content.
    nonisolated static var deckPage: NamedCoordinateSpace { .named("deck.page") }
}

struct DeckPlace: Hashable {
    let id: String
    let anchor: UnitPoint
}
