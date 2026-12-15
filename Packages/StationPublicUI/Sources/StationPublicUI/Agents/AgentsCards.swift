import StationCore
import StationDesignKit
import SwiftUI

struct AgentsLinkRow: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("See all your agents").publicText(AgentsStyle.rowTitle)
                    Text("Link HoYoLAB to add the rest of your roster").publicText(AgentsStyle.rowDetail).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").publicText(PublicTextStyle(15, .semibold, color: PublicColor.detail, maxScale: 1.2))
            }
            .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
            .background { PublicSurface.metalKey(shape: .rounded(16)).equatable() }
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(AgentsPressStyle())
    }
}

struct AgentsEmptySearch: View {
    let board: AgentsBoard
    let query: AgentsQuery
    let clearFilters: () -> Void

    var body: some View {
        let empty = AgentsFormat.empty(board, query: query)
        StationGlyphCard(systemName: "minus.magnifyingglass", title: empty.title,
                         message: empty.detail ?? "Try a shorter name or check the spelling.") {
            if query.isFiltered {
                MetalKey("Search all agents", fillsWidth: true, action: clearFilters)
            }
        }
        .padding(.top, 12)
    }
}

struct AgentsSearchSummary: View {
    let summary: AgentsDeck.Summary
    let layout: CodexListLayout

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(summary.filters).publicText(AgentsStyle.summaryFilters).lineLimit(1)
            Spacer(minLength: 0)
            Text(summary.count).publicText(AgentsStyle.summaryCount).lineLimit(1)
        }
        .padding(.horizontal, PublicMetric.gutter + DeckStyle.headerInset)
        .padding(.top, 16)
        // 18 to the next title: the Gallery header carries 10 of it above its title, the Ledger strip none.
        .padding(.bottom, layout == .ledger ? 18 : 8)
    }
}

struct AgentsCodexNote: View {
    let note: AgentsDeck.CodexNote
    let layout: CodexListLayout
    let beside: Bool
    @State private var width: CGFloat = 0

    var body: some View {
        if layout == .ledger {
            Text(note.ledger).publicText(AgentsStyle.codexNote).lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: 12, leading: 72, bottom: 20, trailing: 20))
        } else if beside {
            // Drawn up against the band above, beside its one tile, at no height of its own.
            let tile = (width - 2 * DeckBand.gutter - 2 * DeckBand.gap) / 3
            galleryText
                .frame(width: 200, alignment: .leading)
                .padding(.leading, DeckBand.gutter + tile + 14)
                .frame(maxWidth: .infinity, maxHeight: 0, alignment: .topLeading)
                .offset(y: 8 - GlassTileMetric.height - DeckBand.trail)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        } else {
            galleryText
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: 0, leading: PublicMetric.gutter + DeckStyle.headerInset, bottom: 20,
                                    trailing: PublicMetric.gutter))
        }
    }

    private var galleryText: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(note.title).publicText(AgentsStyle.codexNoteTitle)
            Text(note.gallery).publicText(AgentsStyle.codexNote).lineSpacing(3)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
