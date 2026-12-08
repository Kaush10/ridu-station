import StationCore
import StationDesignKit
import SwiftUI

struct AgentsRoster: View {
    let board: AgentsBoard
    @Binding var query: AgentsQuery
    @Binding var list: AgentsList
    @Binding var selection: AgentsSelection?
    let region: ServerRegion
    let linked: Bool
    let present: (PublicSheetRoute) -> Void
    @Environment(PublicStation.self) private var station
    @State private var listTouches = 0
    @State private var pickTouches = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let sections = board.sections(query)
        VStack(alignment: .leading, spacing: 0) {
            controls
            switch list {
            case .agents:
                if board.source == .none {
                    AgentsColdStartCard(
                        addUID: { present(.accountPage(.uid)) },
                        signIn: { present(.accountPage(.signIn)) }
                    )
                    .padding(.top, 16)
                }
                if linked, let buildsError = station.inputs.agentReads.buildsError {
                    AgentsBuildsErrorCard(
                        error: buildsError,
                        isReading: station.inputs.agentReads.isReading,
                        retry: { Task { await station.readAgents(force: true) } },
                        present: present
                    )
                    .padding(.top, 16)
                }
                ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                    sectionView(section).padding(.top, index == 0 ? 22 : 26)
                    if section.kind == .showcase { AgentsLinkRow { present(.accountPage(.signIn)) }.padding(.top, 14) }
                }
                if sections.isEmpty, !query.text.isEmpty || query.isFiltered {
                    AgentsEmptySearch(board: board, query: $query)
                }
                let coming = board.comingShown(query)
                if !coming.isEmpty, selection == nil { comingSection(coming).padding(.top, 26) }
            case .bangboos:
                bangboos
            }
        }
        .padding(EdgeInsets(top: 14, leading: PublicMetric.gutter, bottom: 40, trailing: PublicMetric.gutter))
        .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: board.starred)
        .sensoryFeedback(PublicHaptics.segment, trigger: listTouches)
        .sensoryFeedback(PublicHaptics.selection, trigger: pickTouches)
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Picker("List", selection: Binding(get: { list }, set: { list = $0; listTouches += 1 })) {
                Text(board.agents.isEmpty ? "Agents" : "Agents  \(board.agents.count)").tag(AgentsList.agents)
                Text(board.bangboos.isEmpty ? "Bangboos" : "Bangboos  \(board.bangboos.count)").tag(AgentsList.bangboos)
            }
            .pickerStyle(.segmented)
            if list == .agents, !board.agents.isEmpty {
                Button {
                    selection = selection == nil ? AgentsSelection() : nil
                    pickTouches += 1
                } label: {
                    Text(selection == nil ? "Select" : "Cancel").publicText(AgentsStyle.selectKey)
                }
                .buttonStyle(.glass)
            }
        }
    }

    @ViewBuilder
    private func sectionView(_ section: AgentsBoard.Section) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            AgentsSectionHeader(title: AgentsFormat.sectionTitle(section.kind),
                                count: section.agents.isEmpty ? nil : section.agents.count)
            if section.agents.isEmpty {
                Text("Star agents from their build page to pin them here.").publicText(AgentsStyle.hint)
            } else {
                AgentsGrid {
                    ForEach(section.agents) { agent in tile(agent, kit: section.kind == .kits) }
                }
            }
        }
    }

    private func tile(_ agent: AgentsBoard.Agent, kit: Bool) -> some View {
        let isPicked = selection?.contains(agent.id) == true
        return Button {
            if selection != nil { toggle(agent.id) } else { present(.build(agent.id, .overview)) }
        } label: {
            AgentsTile(agent: agent, note: kit ? AgentsFormat.kitNote(agent) : nil)
                .overlay(alignment: .topLeading) {
                    if isPicked { AgentsCheck().padding(6).transition(.opacity) }
                }
                .opacity(selection?.leavesOut(agent.id) == true ? AgentsStyle.selectedDim : 1)
        }
        .buttonStyle(AgentsPressStyle())
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .contextMenu {
            if selection == nil, !kit {
                Button(agent.isStarred ? "Unstar" : "Star", systemImage: agent.isStarred ? "star.slash" : "star") {
                    Task { await station.setStarred(!agent.isStarred, agent: agent.id) }
                }
                if agent.build != nil {
                    Button("Build history", systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90") {
                        present(.buildHistory(agent.id))
                    }
                    Button("Share build", systemImage: "square.and.arrow.up") { present(.shareBuild(agent.id)) }
                }
                Button("Compare", systemImage: "square.split.2x1") {
                    selection = AgentsSelection([agent.id])
                    pickTouches += 1
                }
            }
        } preview: {
            AgentsTile(agent: agent).frame(width: 160).padding(12).background(PublicColor.ground)
        }
    }

    private func toggle(_ agent: AgentID) {
        guard var next = selection else { return }
        next.toggle(agent)
        withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) { selection = next }
        pickTouches += 1
    }

    private func comingSection(_ coming: [AgentsBoard.Coming]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            AgentsSectionHeader(title: "Coming", count: coming.count, dim: true)
            AgentsGrid {
                ForEach(coming) { AgentsComingTile(coming: $0, opens: AgentsFormat.opens($0, region: region)) }
            }
        }
    }

    @ViewBuilder
    private var bangboos: some View {
        let sections = board.bangbooSections(matching: query.text)
        if board.bangboos.isEmpty {
            Text(linked ? "Bangboos show after HoYoLAB is read." : "Link HoYoLAB to read your Bangboos.")
                .publicText(AgentsStyle.hint)
                .padding(.top, 22)
        }
        ForEach(Array(sections.enumerated()), id: \.element.title) { index, section in
            VStack(alignment: .leading, spacing: 10) {
                AgentsSectionHeader(title: section.title, count: section.bangboos.count)
                AgentsGrid {
                    ForEach(section.bangboos) { bangboo in
                        Button { present(.bangboo(bangboo.id)) } label: { AgentsBangbooTile(bangboo: bangboo) }
                            .buttonStyle(AgentsPressStyle())
                    }
                }
            }
            .padding(.top, index == 0 ? 22 : 26)
        }
    }
}

struct AgentsGrid<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: AgentsStyle.tileGap, alignment: .top),
                                 count: typeSize.publicStacks ? AgentsStyle.largeTextColumns : AgentsStyle.columns),
                  alignment: .leading, spacing: AgentsStyle.tileRowGap) {
            content
        }
    }
}

struct AgentsCheck: View {
    var body: some View {
        Image(systemName: "checkmark")
            .publicText(PublicTextStyle(11, .black, color: PublicColor.onLit, maxScale: 1))
            .frame(width: 22, height: 22)
            .background(PublicColor.white, in: Circle())
            .publicCastShadow(.black.opacity(0.5), radius: 3, y: 1, shape: .capsule)
            .accessibilityHidden(true)
    }
}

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
    @Binding var query: AgentsQuery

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
                Button("Search all agents") { query = AgentsToken.query(query, keeping: []) }
                    .buttonStyle(.publicKey(.metal, compact: true))
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 150)
    }
}
