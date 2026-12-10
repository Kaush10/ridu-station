import StationCore
import StationDesignKit
import SwiftUI

struct DeckView: View {
    let kind: DeckKind
    let sections: [DeckSection]
    let layout: CodexListLayout
    var selected: Set<String> = []
    var pace: Double = 1
    var onOpen: (DeckCard) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawnLayout: CodexListLayout?
    @State private var visible = UnobservedCardSet()
    @State private var order: [String: Int] = [:]

    private var drawn: CodexListLayout { drawnLayout ?? layout }

    private var crossfadeIdentity: CodexListLayout? { reduceMotion ? drawn : nil }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                ZStack {
                    LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                        ForEach(sections) { section in
                            Section {
                                ForEach(DeckBandCards.bands(section.cards)) { band($0) }
                            } header: {
                                DeckHeader(section: section, lanes: kind.lanes, showsLanes: drawn == .ledger,
                                           lanesAnimation: lead.morph)
                                    .id(section.id)
                            }
                        }
                    }
                    .padding(.bottom, 8)
                    .id(crossfadeIdentity)
                    .transition(.opacity)
                }
            }
            .scrollIndicators(.hidden)
            .onAppear { if drawnLayout == nil { drawnLayout = layout } }
            .onChange(of: layout) { _, next in
                let ids = sections.flatMap(\.cards).map(\.id).filter(visible.cards.contains)
                order = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
                let anchor = sections.first { $0.cards.contains { visible.cards.contains($0.id) } }?.id
                withAnimation(lead.crossfade) { drawnLayout = next }
                if let anchor { proxy.scrollTo(anchor, anchor: .top) }
            }
            .sensoryFeedback(PublicHaptics.segment, trigger: layout)
        }
    }

    private var lead: DeckMorph.Timing { DeckMorph.Timing(visibleIndex: 0, reduceMotion: reduceMotion, pace: pace) }

    private func band(_ band: DeckBandCards) -> some View {
        let top = band.isFirst ? DeckBand.lead : 0
        return DeckBand(top: top, rowHeight: kind.rowHeight) {
            ForEach(Array(band.cards.enumerated()), id: \.element.id) { column, card in
                item(card, column: column, top: top)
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
        .opacity(!selected.isEmpty && !isSelected ? DeckStyle.dim : 1)
        .onScrollVisibilityChange(threshold: 0.01) { isVisible in
            if isVisible { visible.cards.insert(card.id) } else { visible.cards.remove(card.id) }
        }
        .modifier(DeckProgress(progress: drawn == .ledger ? 1 : 0))
        .animation(timing.morph, value: drawn)
        .zIndex(Double(-column))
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
