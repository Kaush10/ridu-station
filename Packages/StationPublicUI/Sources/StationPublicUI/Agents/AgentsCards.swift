import StationCore
import StationDesignKit
import SwiftUI

struct AgentsColdStartCard: View {
    let addUID: () -> Void
    let signIn: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Grade your own builds").publicText(AgentsStyle.cardTitle)
            Text("Add a UID to read your showcase, or sign in to HoYoLAB for the full roster.")
                .publicText(AgentsStyle.cardDetail)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(action: addUID) { Text("Add UID").minimumScaleFactor(0.8) }
                    .buttonStyle(.publicKey(.lit, fillsWidth: true))
                Button(action: signIn) { Text("HoYoLAB sign-in").minimumScaleFactor(0.8) }
                    .buttonStyle(.publicKey(.metal, fillsWidth: true))
            }
            .padding(.top, 12)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { AgentsStyle.card.equatable() }
    }
}

struct AgentsBuildsErrorCard: View {
    let error: HoYoLABError
    let isReading: Bool
    let retry: () -> Void
    let present: (PublicSheetRoute) -> Void

    var body: some View {
        let copy = AgentsFormat.buildsError(error)
        VStack(alignment: .leading, spacing: 6) {
            Text(copy.title).publicText(AgentsStyle.cardTitle)
            Text(copy.detail)
                .publicText(AgentsStyle.cardDetail)
                .fixedSize(horizontal: false, vertical: true)
            Button(copy.actionTitle) {
                switch copy.action {
                case .retry: retry()
                case .signIn: present(.accountPage(.signIn))
                case .verify, .openHoYoLAB: present(.accountPage(.verify))
                }
            }
            .buttonStyle(.publicKey(.metal, compact: true))
            .disabled(copy.action == .retry && isReading)
            .padding(.top, 6)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { AgentsStyle.card.equatable() }
    }
}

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

/// The bare Select / Done key over the deck, right-aligned in a 44 pt row (02.1, 02.9).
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

/// The glass tray that stands in for the field while picking agents to compare (02.9).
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
