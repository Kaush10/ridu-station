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
    @Environment(\.displayScale) private var displayScale
    @State private var drawnLayout: CodexListLayout?
    @State private var ownMarks = UnobservedScrollMarks()
    @State private var order: [String: Int] = [:]
    @State private var width: CGFloat = 0
    @State private var rail = ScrollPosition()
    @State private var fades = DeckHeaderFades()
    @State private var preheat = DeckImagePreheater()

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
                let bands = section.bands
                let cell = section.form.cell(count: section.cards.count)
                Section {
                    ForEach(Array(bands.enumerated()), id: \.element.id) { index, band in
                        self.band(band, section: section)
                            .modifier(DeckBandMarksObserver(tracksPage: tracksPage, bandID: band.id, visible: visible))
                            .modifier(DeckEdgeBandFadeObserver(band: band, section: section, ledger: drawn == .ledger,
                                                               fades: fades))
                            .onAppear {
                                let side = drawn == .ledger ? DeckStyle.rowObject : cell.object
                                preheat.schedule(upcomingFrom: bands, after: index, objectSide: side, scale: displayScale)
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
        .onDisappear { preheat.cancel() }
        .onChange(of: sections) { _, next in fades.prune(keeping: next) }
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

private struct DeckBandMarksObserver: ViewModifier {
    let tracksPage: Bool
    let bandID: String
    let visible: UnobservedScrollMarks

    func body(content: Content) -> some View {
        if tracksPage {
            content.onGeometryChange(for: CGRect.self) {
                $0.frame(in: NamedCoordinateSpace.deckPage)
            } action: { visible.bands[bandID] = $0 }
        } else {
            content
        }
    }
}

/// Computes the clamped 0…1 header fade value inside `onGeometryChange` on edge bands only, so scrolling across the
/// middle of a section produces zero `action` callbacks outside the 24 pt / 44 pt fade ramps.
private struct DeckEdgeBandFadeObserver: ViewModifier {
    let band: DeckBandCards
    let section: DeckSection
    let ledger: Bool
    let fades: DeckHeaderFades

    func body(content: Content) -> some View {
        if band.isFirst || band.isLast {
            let header = section.headerHeight(ledger: ledger)
            let isFirst = band.isFirst
            let isLast = band.isLast
            content.onGeometryChange(for: CGFloat.self) { proxy in
                DeckHeaderFades.fadeValue(frame: proxy.frame(in: .scrollView(axis: .vertical)),
                                          headerHeight: header, isFirst: isFirst, isLast: isLast, ledger: ledger)
            } action: { value in
                fades.set(band, value: value)
            }
        } else {
            content
        }
    }
}

/// Bounded, cancellation-aware preheating for the next two viewport bands off the main actor.
@MainActor final class DeckImagePreheater {
    private var task: Task<Void, Never>?

    func schedule(upcomingFrom bands: [DeckBandCards], after index: Int, objectSide: CGFloat, scale: CGFloat) {
        let start = index + 1
        guard start < bands.count else { return }
        let end = min(bands.count, start + 2)
        let iconPixels = PublicImageCache.bucketedPixelSize(CGSize(width: 16, height: 16), scale: scale)
        let objectPixels = PublicImageCache.bucketedPixelSize(CGSize(width: objectSide, height: objectSide), scale: scale)
        var iconURLs: [URL] = []
        var objectURLs: [URL] = []
        for band in bands[start..<end] {
            for card in band.cards {
                if let mark = card.mark,
                   PublicImageCache.shared.cachedImage(for: mark, maxPixelSize: iconPixels) == nil {
                    iconURLs.append(mark)
                }
                switch card.art {
                case .object(let url?), .discFace(let url?):
                    if PublicImageCache.shared.cachedImage(for: url, maxPixelSize: objectPixels) == nil {
                        objectURLs.append(url)
                    }
                case .portrait, .bangboo, .cutout, .object(nil), .discFace(nil), .monogram:
                    break
                }
            }
        }
        guard !iconURLs.isEmpty || !objectURLs.isEmpty else { return }
        task?.cancel()
        task = Task(priority: .utility) {
            if !iconURLs.isEmpty {
                await PublicImageCache.shared.preheat(urls: iconURLs, maxPixelSize: iconPixels, maxConcurrency: 3)
            }
            guard !Task.isCancelled else { return }
            if !objectURLs.isEmpty {
                await PublicImageCache.shared.preheat(urls: objectURLs, maxPixelSize: objectPixels, maxConcurrency: 3)
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
}

struct DeckBandCards: Identifiable, Hashable, Sendable {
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
        section.bands
    }

    static func build(sectionID: String, cards: [DeckCard], form: DeckSectionForm) -> [DeckBandCards] {
        let columns = form.cell(count: cards.count).columns
        guard columns > 0, !cards.isEmpty else { return [] }
        var result: [DeckBandCards] = []
        result.reserveCapacity((cards.count + columns - 1) / columns)
        var start = 0
        while start < cards.count {
            let end = min(start + columns, cards.count)
            result.append(DeckBandCards(section: sectionID, cards: Array(cards[start..<end]),
                                        isFirst: start == 0, isLast: end == cards.count))
            start = end
        }
        return result
    }
}

/// Only observe the two short ramps at a section's edges. Partitioned per band so offscreen section disappears never
/// invalidate the currently pinned section header.
final class DeckHeaderFades {
    @Observable final class Slot {
        var value: CGFloat = 1
    }

    private var slots: [String: Slot] = [:]

    private func slot(for id: String) -> Slot {
        if let existing = slots[id] { return existing }
        let created = Slot()
        slots[id] = created
        return created
    }

    nonisolated static func fadeValue(frame: CGRect, headerHeight: CGFloat, isFirst: Bool, isLast: Bool,
                                      ledger: Bool) -> CGFloat {
        let rise = headerHeight - frame.minY - (ledger ? 0 : DeckBand.lead)
        let room = frame.maxY - headerHeight
        return max(0, min(1, isFirst ? rise / 24 : 1, isLast ? room / 44 : 1))
    }

    func update(_ band: DeckBandCards, frame: CGRect, section: DeckSection, ledger: Bool) {
        guard band.isFirst || band.isLast else { return }
        let value = Self.fadeValue(frame: frame, headerHeight: section.headerHeight(ledger: ledger),
                                   isFirst: band.isFirst, isLast: band.isLast, ledger: ledger)
        set(band, value: value)
    }

    func set(_ band: DeckBandCards, value: CGFloat) {
        guard band.isFirst || band.isLast else { return }
        let entry = slot(for: band.id)
        if entry.value != value { entry.value = value }
    }

    func remove(_ band: DeckBandCards) {
        guard band.isFirst || band.isLast else { return }
        if let existing = slots[band.id], existing.value != 1 {
            existing.value = 1
        }
    }

    func strength(in bands: [DeckBandCards]) -> CGFloat {
        guard let first = bands.first, let last = bands.last else { return 0 }
        return min(slot(for: first.id).value, slot(for: last.id).value)
    }

    func prune(keeping sections: [DeckSection]) {
        guard !slots.isEmpty else { return }
        var active = Set<String>()
        active.reserveCapacity(sections.count * 2)
        for section in sections {
            if let first = section.bands.first { active.insert(first.id) }
            if let last = section.bands.last { active.insert(last.id) }
        }
        slots = slots.filter { active.contains($0.key) }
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
