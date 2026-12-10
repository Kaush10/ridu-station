import StationCore
import StationDesignKit
import SwiftUI

/// The Agents root (02.1–02.10): the head, then one pinned deck inside the head's own scroll view, so section headers
/// pin under the head's lip.
struct AgentsScreen: View {
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var list = AgentsList.agents
    @State private var face = AgentsHeadFace.levels
    @State private var agentSearch = AgentSearchQuery()
    @State private var bangbooSearch = AgentSearchQuery()
    @State private var starredFirst = true
    @State private var selection: AgentsSelection?
    @State private var searching = false
    @State private var opened: [String: String] = [:]
    @AppStorage(CodexListScope.agents.layoutKey) private var agentsLayout = CodexListLayout.gallery
    @AppStorage(CodexListScope.agents.sortKey) private var agentsSort = "level"
    @AppStorage(CodexListScope.bangboos.layoutKey) private var bangboosLayout = CodexListLayout.gallery
    @AppStorage(CodexListScope.bangboos.sortKey) private var bangboosSort = "level"

    var body: some View {
        let inputs = station.inputs
        let board = station.agentsBoard
        let query = AgentsDeck.query(agentSearch, sort: agentsSort, starredFirst: starredFirst)
        let deck = deck(board, query: query)
        let wordmark = BrushWordmark.Name.agents
        let selected = selection?.agents.count
        ScrollViewReader { proxy in
            PublicHead(detent: navigation.detentBinding(for: .agents), lip: .unlit,
                       readout: AgentsFormat.readout(board, query: query, list: list, selected: selected,
                                                     linked: inputs.account.isLinked, reading: inputs.agentReads.isReading),
                       title: wordmark.title, pageContentOwnsLayout: true) {
                BrushWordmark(wordmark)
            } medium: {
                AgentsInstrument(board: board, face: $face, expanded: false)
                    .publicHeadReadout(AgentsFormat.headStatus(board, query: query, list: list, selected: selected,
                                                               linked: inputs.account.isLinked,
                                                               reading: inputs.agentReads.isReading)
                        .map(PublicHeadReadout.agents))
            } expanded: {
                AgentsInstrument(board: board, face: $face, expanded: true) { present(.discDomains) }
            } content: {
                DeckView(kind: deck.kind, sections: deck.sections, layout: layout.wrappedValue, proxy: proxy,
                         pinInset: PublicMetric.headPinLine,
                         selected: selectedCards(deck), onOpen: { open(deck.targets[$0.id]) },
                         menu: { menu(deck.targets[$0.id], board: board) }) {
                    onDeckAnchor
                    lead(board, deck: deck, query: query)
                } footer: { section in
                    if section.id == Self.showcaseID {
                        AgentsLinkRow { present(.accountPage(.signIn)) }
                            .padding(.horizontal, PublicMetric.gutter)
                            .padding(.bottom, 20)
                    }
                }
                .deckReflow(on: Reflow(sort: agentsSort, bangbooSort: bangboosSort, starredFirst: starredFirst,
                                       starred: board.starred),
                            reduceMotion: reduceMotion)
            }
        }
        .stationSearch(list == .agents ? $agentSearch : $bangbooSearch, in: searchFace(board),
                       isPresented: $searching, placesField: selection == nil) { open(deck.targets[$0]) }
        .safeAreaBar(edge: .bottom) {
            if let selection {
                AgentsCompareTray(agents: selection.agents.compactMap(board.agent)) { compare(selection) }
                    .transition(.opacity)
            }
        }
        .sensoryFeedback(PublicHaptics.selection, trigger: selection?.agents) { old, new in
            old != nil && new != nil
        }
        .task {
            await OfficialIcon.warm(AgentsStyle.attributes.map { CodexArtwork.icon(for: $0) }
                + AgentsStyle.specialties.map { CodexArtwork.icon(for: $0) })
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ViewSortMenu(layout: layout) {
                    AgentsViewMenu(list: list, sort: list == .agents ? $agentsSort : $bangboosSort,
                                   tokens: tokens, starredFirst: $starredFirst)
                }
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .sheet(item: navigation.sheet(of: .agents, where: { !$0.isAccount })) { route in
            AgentsSheet(route: route)
        }
        .task(id: inputs.uid) {
            open(navigation.extras(of: .agents))
            await station.readAgents()
        }
        .onChange(of: navigation.extras(of: .agents)) { _, extras in open(extras) }
    }

    /// W2's On Deck slab and tucked tab (02.1 "Anchor") go here, above the Select row. Nothing draws yet.
    @ViewBuilder private var onDeckAnchor: some View {
        EmptyView()
    }

    /// Everything above the first section that scrolls away with the page.
    @ViewBuilder
    private func lead(_ board: AgentsBoard, deck: AgentsDeck, query: AgentsQuery) -> some View {
        let reads = station.inputs.agentReads
        if list == .agents, !board.agents.isEmpty {
            AgentsSelectRow(selecting: selection != nil) { setSelecting(selection == nil) }
        }
        if list == .agents {
            Group {
                if board.source == .none {
                    AgentsColdStartCard(addUID: { present(.accountPage(.uid)) },
                                        signIn: { present(.accountPage(.signIn)) })
                }
                if station.inputs.account.isLinked, let buildsError = reads.buildsError {
                    AgentsBuildsErrorCard(error: buildsError, isReading: reads.isReading,
                                          retry: { Task { await station.readAgents(force: true) } }, present: present)
                }
            }
            .padding(.horizontal, PublicMetric.gutter)
            .padding(.top, 16)
            if deck.isEmpty, !query.text.isEmpty || query.isFiltered {
                emptySearch(board, query: query).padding(.horizontal, PublicMetric.gutter)
            }
        } else if board.bangboos.isEmpty {
            Text(station.inputs.account.isLinked ? "Bangboos show after HoYoLAB is read." : "Link HoYoLAB to read your Bangboos.")
                .publicText(DeckStyle.note)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, PublicMetric.gutter + DeckStyle.headerInset)
                .padding(.top, 22)
        }
    }

    @ViewBuilder
    private func emptySearch(_ board: AgentsBoard, query: AgentsQuery) -> some View {
        if let card = agentSurface(board).suggestions(for: agentSearch).recovery {
            SearchRecoveryCard(card, query: $agentSearch).padding(.top, 12)
        } else {
            AgentsEmptySearch(board: board, query: query) { agentSearch.setTokens([]) }
        }
    }

    private static let showcaseID = "agents-" + AgentsFormat.sectionTitle(.showcase)

    private func deck(_ board: AgentsBoard, query: AgentsQuery) -> AgentsDeck {
        switch list {
        case .agents:
            let region = station.inputs.region
            return AgentsDeck.agents(board, query: query, selecting: selection != nil) {
                AgentsFormat.opens($0, region: region)
            }
        case .bangboos:
            return AgentsDeck.bangboos(board, catalog: station.inputs.catalog.bangboos, search: bangbooSearch,
                                       sort: bangboosSort)
        }
    }

    private var layout: Binding<CodexListLayout> {
        list == .agents ? $agentsLayout : $bangboosLayout
    }

    private var tokens: Binding<[AgentSearchToken]> {
        let query = list == .agents ? $agentSearch : $bangbooSearch
        return Binding { query.wrappedValue.tokens } set: { query.wrappedValue.setTokens($0) }
    }

    private func agentSurface(_ board: AgentsBoard) -> AgentSearchSurface {
        let catalog = station.inputs.catalog
        let roster = board.source == .none ? board.kits : board.agents
        return AgentSearchSurface(agents: roster.compactMap { catalog.agent($0.id) },
                                  builtAgentIDs: Set(board.agents.filter(\.isBuilt).map(\.id)),
                                  remoteArt: station.inputs.remoteArt)
    }

    private func searchFace(_ board: AgentsBoard) -> StationSearchFace<AgentSearchQuery> {
        switch list {
        case .agents:
            return StationSearchFace(agentSurface(board))
        case .bangboos:
            let catalog = station.inputs.catalog.bangboos
            let owned = board.bangboos.compactMap { bangboo in catalog.first { $0.id == bangboo.id } }
            return StationSearchFace(BangbooSearchSurface(bangboos: owned, remoteArt: station.inputs.remoteArt))
        }
    }

    private func selectedCards(_ deck: AgentsDeck) -> Set<String> {
        guard let selection else { return [] }
        let picked = Set(selection.agents)
        return Set(deck.targets.compactMap { id, target in target.agent.map(picked.contains) == true ? id : nil })
    }

    private func present(_ route: PublicSheetRoute) {
        navigation.present(route, on: .agents)
    }

    /// M1: a card opens what it stands for. In select mode an agent card toggles instead (M6).
    private func open(_ target: AgentsDeckTarget?) {
        switch target {
        case .agent(let id):
            if selection != nil { toggle(id) } else { present(.build(id, .overview)) }
        case .kit(let id):
            if selection == nil { present(.build(id, .overview)) }
        case .bangboo(let id):
            present(.bangboo(id))
        case .coming, nil:
            break
        }
    }

    /// P5: only what can run is offered. Kits, coming agents and Bangboos have no menu, and none while selecting.
    private func menu(_ target: AgentsDeckTarget?, board: AgentsBoard) -> AgentsCardMenu? {
        guard selection == nil, let id = target?.agent, let agent = board.agent(id) else { return nil }
        return AgentsCardMenu(agent: agent, present: present) { setSelecting(true, picking: id) }
    }

    private func setSelecting(_ on: Bool, picking agent: AgentID? = nil) {
        withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) {
            selection = on ? AgentsSelection(agent.map { [$0] } ?? []) : nil
        }
    }

    private func toggle(_ agent: AgentID) {
        guard var next = selection else { return }
        next.toggle(agent)
        withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) { selection = next }
    }

    private func compare(_ selection: AgentsSelection) {
        guard selection.canCompare else { return }
        present(.compare(selection.agents))
        self.selection = nil
    }

    /// The roster outlives a tab switch, so a link's options apply once and later changes survive coming back.
    private func open(_ extras: [String: String]) {
        guard extras != opened else { return }
        opened = extras
        let options = AgentsLinkOptions(extras: extras)
        if let list = options.list { self.list = list }
        if let face = options.face { self.face = face }
        if let sort = options.sort { agentsSort = sort.rawValue }
        agentSearch = options.applied(to: agentSearch)
        if options.search != nil { searching = true }
        if let select = options.select { selection = AgentsSelection(select) }
    }

    private struct Reflow: Equatable {
        let sort: String
        let bangbooSort: String
        let starredFirst: Bool
        let starred: [AgentID]
    }
}

/// An owned agent's long-press menu (02.10). With no saved build there is no history and nothing to share.
struct AgentsCardMenu: View {
    let agent: AgentsBoard.Agent
    let present: (PublicSheetRoute) -> Void
    let compare: () -> Void
    @Environment(PublicStation.self) private var station

    var body: some View {
        Button(agent.isStarred ? "Unstar" : "Star", systemImage: agent.isStarred ? "star.slash" : "star") {
            Task { await station.setStarred(!agent.isStarred, agent: agent.id) }
        }
        if agent.build != nil {
            Button("Build history", systemImage: "clock.arrow.circlepath") { present(.buildHistory(agent.id)) }
            Button("Share build", systemImage: "square.and.arrow.up") { present(.shareBuild(agent.id)) }
        }
        Button("Compare", systemImage: "square.split.2x1", action: compare)
    }
}
