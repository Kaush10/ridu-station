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
        VStack(spacing: 8) {
            Image(systemName: "magnifyingglass").publicText(PublicTextStyle(34, .regular, color: PublicColor.muted, maxScale: 1.2))
                .padding(.bottom, 6)
            Text(empty.title).publicText(AgentsStyle.emptyTitle).multilineTextAlignment(.center)
            if let detail = empty.detail {
                Text(detail).publicText(AgentsStyle.emptyDetail).multilineTextAlignment(.center)
            }
            if query.isFiltered {
                Button("Search all agents", action: clearFilters)
                    .buttonStyle(.publicKey(.metal, compact: true))
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 110)
    }
}

struct AgentsSelectRow: View {
    let selecting: Bool
    let toggle: () -> Void

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            Button(action: toggle) {
                Text(selecting ? "Done" : "Select").publicText(AgentsStyle.selectKey)
                    .frame(minHeight: PublicMetric.tap - AgentsStyle.selectRowTop)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, AgentsStyle.selectRowTop)
        .padding(.horizontal, PublicMetric.gutter + DeckStyle.headerInset)
        .frame(height: PublicMetric.tap)
    }
}

struct AgentsCompareTray: View {
    let agents: [AgentsBoard.Agent]
    let compare: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if !agents.isEmpty {
                HStack(spacing: -AgentsStyle.trayOverlap) {
                    ForEach(agents) { agent in
                        AgentsPortrait(name: agent.name, art: agent.art, attribute: agent.attribute,
                                       radius: AgentsStyle.trayAvatar / 2, depth: .strip, monogram: 11,
                                       framing: AgentArtFraming(agent.face, role: .avatar))
                            .frame(width: AgentsStyle.trayAvatar, height: AgentsStyle.trayAvatar)
                            .clipShape(.circle)
                            .padding(AgentsStyle.trayRing)
                            .background(PublicColor.unlit, in: .circle)
                            .padding(-AgentsStyle.trayRing)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(AgentsFormat.trayNames(agents.map(\.name))).publicText(AgentsStyle.trayNames).lineLimit(1)
                if !agents.isEmpty {
                    Text("\(agents.count) selected").publicText(AgentsStyle.trayCount).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: compare) {
                Text("Compare").publicText(AgentsStyle.compareKey, color: PublicColor.ground)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(PublicColor.text)
            .disabled(agents.count < 2)
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(height: AgentsStyle.trayHeight)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, PublicMetric.gutter)
        .padding(.bottom, 8)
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
