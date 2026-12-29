import StationCore
import StationDesignKit
import SwiftUI

struct AgentsScreen: View {
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var marks = UnobservedScrollMarks()
    @AppStorage("agents.lastList") private var lastList = AgentsList.agents.rawValue
    @State private var list = AgentsList.agents
    @State private var agentSearch = AgentSearchQuery()
    @State private var bangbooSearch = AgentSearchQuery()
    @State private var starredFirst = true
    @State private var searching = false
    @State private var opened: [String: String] = [:]
    @AppStorage("agents.onDeck.collapsed") private var collapsed = false
    @State private var tucked = false
    @State private var revealedDuringSearch = false
    @State private var crtLit = false
    @State private var position = ScrollPosition()
    private var highlights = DeckHighlights()
    @State private var tabFeedback = DeckTabFeedback()
    @State private var opens = 0
    @State private var browse: AgentsBrowse?
    @State private var paged = DeckPageMark<AgentsDeckTarget>()
    @State private var deckMemo = AgentsDeck.Memo()
    @State private var facesMemo = AgentsDeckFaces.Memo()
    @AppStorage(CodexListScope.agents.layoutKey) private var agentsLayout = CodexListLayout.gallery
    @AppStorage(CodexListScope.agents.sortKey) private var agentsSort = "level"
    @AppStorage(CodexListScope.bangboos.layoutKey) private var bangboosLayout = CodexListLayout.gallery
    @AppStorage(CodexListScope.bangboos.sortKey) private var bangboosSort = "level"

    var body: some View {
        let inputs = station.inputs
        let board = station.agentsBoard
        let state = board.loadState(inputs)
        let firstRead = list == .agents && state == .firstRead
        let query = AgentsDeck.query(agentSearch, sort: agentsSort, starredFirst: starredFirst)
        let deck = deck(board, query: query)
        let searched = isSearched
        let choices = highlights.deckChoices(for: inputs.uid)
        let onDeck = collapsed || (searched && !revealedDuringSearch) ? nil
            : facesMemo.value(for: board, inputs: inputs, choices: choices)
        let wordmark = BrushWordmark.Name.agents
        let reading = list == .bangboos ? inputs.readingBangboos : inputs.readingRoster
        let shownCount = list == .agents && (!query.text.isEmpty || query.isFiltered)
            ? deck.sections.reduce(0) { $0 + $1.cards.count } : nil
        let readout = list == .agents && !reading && inputs.showcaseFailure != nil
            ? "SHOWCASE UNAVAILABLE"
            : AgentsFormat.readout(board, query: query, list: list, selected: nil, linked: inputs.account.isLinked,
                                   reading: reading, shownCount: shownCount)
        ScrollViewReader { proxy in
            PublicHead(detent: navigation.detentBinding(for: .agents), lip: .unlit,
                       readout: readout, title: wordmark.title, pageContentOwnsLayout: true) {
                BrushWordmark(wordmark)
            } medium: {
                instrument(board, expanded: false)
                    .publicHeadReadout(firstRead ? .readingAgents :
                        AgentsFormat.headStatus(board, query: query, list: list, selected: nil,
                                                linked: inputs.account.isLinked, reading: inputs.agentReads.isReading)
                            .map(PublicHeadReadout.agents))
            } expanded: {
                instrument(board, expanded: true)
            } content: {
                Group {
                    if firstRead && !searched {
                        AgentsReadingDeck(layout: layout.wrappedValue, present: present)
                            .onAppear { navigation.markEntered(.agents) }
                    } else {
                        DeckView(kind: deck.kind, sections: deck.sections, layout: layout.wrappedValue, proxy: proxy,
                                 selected: [], chrome: chrome(board, searched: searched),
                                 marks: marks, onOpen: { open(deck.targets[$0.id], from: deck) },
                                 menu: { menu(deck.targets[$0.id], board: board) }) {
                            // Keep one stable first row in the lazy stack as the TV slides under the drawer.
                            VStack(spacing: 0) {
                                if let onDeck {
                                    anchor(onDeck, board: board, choices: choices)
                                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                                }
                            }
                            if !searched, list == .agents, !inputs.readingRoster, inputs.showcaseFailure == nil,
                               [.coldStart, .unread, .emptyShowcase, .emptyRoster].contains(state) {
                                AgentsReadSlab(state: state, kits: board.kits.count, present: present)
                                    .padding(.bottom, layout.wrappedValue == .gallery ? 8 : 10)
                            }
                            lead(board, deck: deck, query: query, searched: searched)
                        } footer: { section in
                            footer(section, deck: deck)
                        }
                        .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: board.starred)
                        .deckReflow(on: Reflow(sort: agentsSort, bangbooSort: bangboosSort, starredFirst: starredFirst),
                                    settled: board.source, reduceMotion: reduceMotion)
                    }
                }
                .animation(PublicMotion.headFade, value: state)
                .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: searched)
                .stationSearchResults()
                .coordinateSpace(.deckPage)
            }
            .scrollPosition($position)
            .scrollDismissesKeyboard(.immediately)
            .modifier(DeckRestore(scope: list.scope, sections: deck.sections, marks: marks, position: $position))
            .onChange(of: list) { _, next in
                if CodexListPreferences.restoresLists { lastList = next.rawValue }
                position.scrollTo(edge: .top)
            }
        }
        .stationSearch(list == .agents ? $agentSearch : $bangbooSearch, in: searchFace(board),
                       isPresented: $searching, open: { open(deck.searchTarget($0, in: board), from: deck) },
                       accessory: listSwitcher) {
            ViewSortMenu(layout: layout) {
                AgentsViewMenu(list: list, owned: board.source == .hoyolab, sort: list == .agents ? $agentsSort : $bangboosSort,
                               tokens: tokens, starredFirst: $starredFirst)
            }
        }
        .animation(PublicMotion.unlessReduced(PublicMotion.channelSwitch, reduceMotion), value: collapsed)
        .toolbar {
            if collapsed && !searching {
                StationDrawerItem {
                    Menu("Roster options", systemImage: "ellipsis") {
                        Button("Show main card", systemImage: "tv", action: restoreCard)
                    }
                    .accessibilityIdentifier("agents.onDeck.options")
                }
            }
        }
        .modifier(DeckTabHaptics(feedback: tabFeedback))
        .sensoryFeedback(PublicHaptics.passTuck, trigger: collapsed)
        .sensoryFeedback(PublicHaptics.selection, trigger: choices)
        .sensoryFeedback(PublicHaptics.selection, trigger: opens)
        .sensoryFeedback(trigger: rosterFailures, Self.failureHaptic)
        .task {
            await OfficialIcon.warm(AgentsStyle.attributes.map { CodexArtwork.icon(for: $0) }
                + AgentsStyle.specialties.map { CodexArtwork.icon(for: $0) })
        }
        .sheet(item: navigation.sheet(of: .agents, where: { !$0.isAccount })) { [browse, paged] route in
            AgentsSheet(route: route, root: .agents, browse: browse?.route == route ? browse : nil) { paged.item = $0 }
        }
        .onChange(of: navigation.sheet(of: .agents)) { _, route in
            if !navigation.hasSheet(on: .agents) { returnToPaged(in: deck) }
            if browse?.route != route { browse = nil }
        }
        .sheet(item: navigation.codexSheetBinding(of: .agents)) { route in
            CodexPresentedSheet(route: route, root: .agents)
        }
        .onDisappear { navigation.dropJump(from: .agents) }
        .onAppear {
            guard CodexListPreferences.restoresLists, navigation.extras(of: .agents).isEmpty else { return }
            let store = CodexListPreferences()
            agentSearch = store.agentSearch(.agents)
            bangbooSearch = store.agentSearch(.bangboos)
            if inputs.account.isLinked { list = AgentsList(rawValue: lastList) ?? .agents }
        }
        .onChange(of: inputs.account.isLinked) { _, linked in
            if !linked { list = .agents }
        }
        #if DEBUG
        .task(id: board.source) {
            guard StationStateFixture.current == .enka, board.source == .showcase else { return }
            await Task.yield()
            position.scrollTo(y: 262)
        }
        #endif
        .onChange(of: searching) { _, active in
            if active { revealedDuringSearch = false }
        }
        .onChange(of: agentSearch) { _, query in save(query, in: .agents) }
        .onChange(of: bangbooSearch) { _, query in save(query, in: .bangboos) }
        .task(id: inputs.uid) {
            open(navigation.extras(of: .agents))
            await station.readAgents()
        }
        .onChange(of: navigation.extras(of: .agents)) { _, extras in open(extras) }
    }

    /// M12: the roster read's second failure in a row plays PublicHaptics.failure once. A reset never does.
    private var rosterFailures: Int { station.inputs.agentReads.rosterFailures.feedback }

    private static func failureHaptic(_ old: Int, _ new: Int) -> SensoryFeedback? {
        new > old ? PublicHaptics.failure : nil
    }

    private func save(_ query: AgentSearchQuery, in scope: CodexListScope) {
        guard CodexListPreferences.restoresLists else { return }
        let store = CodexListPreferences()
        guard store.agentSearch(scope) != query else { return }
        store[restore: scope] = ListRestore(text: query.text, filters: .agents(query.tokens))
    }

    private var isSearched: Bool {
        let search = list == .agents ? agentSearch : bangbooSearch
        return !search.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !search.tokens.isEmpty
    }

    @ViewBuilder
    private func anchor(_ faces: AgentsDeckFaces, board: AgentsBoard, choices: AgentsDeckChoices) -> some View {
        Group {
            if let deck = faces[list] {
                AgentsOnDeckAnchor(faces: faces, list: list,
                                   lit: !tucked && (reduceMotion || crtLit || navigation.hasEntered(.agents)), tucked: tucked,
                                   menu: AgentsDeckMenu(list: list, board: board,
                                                        choice: highlights.selection(for: list, uid: station.inputs.uid, choices: choices),
                                                        collapse: collapseCard),
                                   onOpen: { openOnDeck(deck) }, onSwap: swap)
                    .scaleEffect(tucked ? 0.97 : 1, anchor: .top)
                    .allowsHitTesting(!tucked)
                    .onAppear(perform: powerOn)
            } else if let tab = faces.tab(under: list) {
                AgentsTuckedTab(tab: tab, onSwap: swap)
                    .modifier(AgentsDeckFit(height: AgentsOnDeckLayout.tabHeight))
                    .padding(.bottom, AgentsOnDeckLayout.tabClearance)
            }
        }
        .padding(.horizontal, PublicMetric.gutter)
        .padding(.top, AgentsOnDeckLayout.slabTop)
    }

    @ViewBuilder private var listSwitcher: some View {
        if collapsed {
            AgentsListSwitcher(list: list, swap: swap)
                .padding(.top, 10)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func collapseCard() {
        guard !tucked else { return }
        if reduceMotion {
            collapsed = true
            return
        }
        // Finish the CRT beam and pull the tab inside the bezel before moving the roster.
        withAnimation(TodayMotion.pace(PublicMotion.todayScreenOut)) { tucked = true }
        Task {
            guard (try? await TodayMotion.sleep(0.15)) != nil else { return }
            collapsed = true
        }
    }

    private func restoreCard() {
        navigation.setDetent(.compact, of: .agents)
        tucked = !reduceMotion
        revealedDuringSearch = isSearched
        withAnimation(PublicMotion.unlessReduced(PublicMotion.channelSwitch, reduceMotion)) {
            collapsed = false
            position.scrollTo(edge: .top)
        }
    }

    private func powerOn() {
        if tucked { withAnimation(PublicMotion.land) { tucked = false } }
        guard !navigation.hasEntered(.agents) else { return }
        navigation.markEntered(.agents)
        crtLit = true
    }

    private func swap() {
        if list == .agents && station.agentsBoard.source == .showcase {
            opens += 1
            present(.accountPage(.signIn))
            return
        }
        list = list == .agents ? .bangboos : .agents
    }

    private func openOnDeck(_ deck: AgentsOnDeck) {
        opens += 1
        switch deck.subject {
        case .agent(let id): openListed(id, fromOnDeck: true)
        case .bangboo(let id): present(.bangboo(id))
        }
    }

    @ViewBuilder
    private func lead(_ board: AgentsBoard, deck: AgentsDeck, query: AgentsQuery, searched: Bool) -> some View {
        let reads = station.inputs.agentReads
        if let summary = deck.summary {
            AgentsSearchSummary(summary: summary, layout: layout.wrappedValue)
        }
        if list == .agents {
            if let error = board.buildsFailure(station.inputs) {
                BuildReadErrorCard(error: error, isReading: reads.isReading, singleAgent: false,
                                   retry: { Task { await station.retryBuilds() } }, present: present)
                    .padding(.horizontal, PublicMetric.gutter)
                    .padding(.top, 16)
            }
            if station.inputs.readingRoster && reads.buildsError == nil {
                AgentReadingRow(label: "Reading agents").padding(.horizontal, PublicMetric.gutter)
            } else if let error = station.inputs.showcaseFailure {
                HStack(spacing: 12) {
                    Text(AccountBoard.enkaProblem(error)).publicText(BuildStyle.body)
                    Spacer()
                    Button("Retry") { Task { await station.readAgents(force: true) } }
                        .buttonStyle(.publicKey(.metal, compact: true))
                }
                .padding(.horizontal, PublicMetric.gutter)
            } else if deck.isEmpty, searched {
                emptySearch(board, query: query).padding(.horizontal, PublicMetric.gutter)
            }
        } else if station.inputs.readingBangboos {
            AgentReadingRow(label: "Reading Bangboos").padding(.horizontal, PublicMetric.gutter)
        } else if board.bangboos.isEmpty {
            Text(station.inputs.account.isLinked ? "Bangboos appear after HoYoLAB syncs." : "Link HoYoLAB to load Bangboos.")
                .publicText(DeckStyle.note)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, PublicMetric.gutter + DeckStyle.headerInset)
                .padding(.top, 22)
        } else if deck.isEmpty, searched {
            Group {
                if let card = searchFace(board).suggestions(bangbooSearch).recovery {
                    SearchRecoveryCard(card, query: $bangbooSearch)
                } else {
                    StationGlyphCard(systemName: "minus.magnifyingglass", title: "No matching Bangboos",
                                     message: "Try a different name or remove a filter.") {
                        MetalKey("Clear search", fillsWidth: true) { bangbooSearch = AgentSearchQuery() }
                    }
                }
            }
            .padding(.horizontal, PublicMetric.gutter)
            .padding(.top, 12)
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

    @ViewBuilder
    private func footer(_ section: DeckSection, deck: AgentsDeck) -> some View {
        if section.id == Self.showcaseID {
            AgentsLinkRow {
                opens += 1
                present(.accountPage(.signIn))
            }
                .padding(.horizontal, PublicMetric.gutter)
                .padding(.bottom, 64)
        } else if section.id == AgentsDeck.codexSectionID, let note = deck.codexNote {
            AgentsCodexNote(note: note, layout: layout.wrappedValue, beside: section.cards.count == 1)
        }
    }

    private func chrome(_ board: AgentsBoard, searched: Bool) -> DeckChrome {
        guard list == .agents, !searched else { return .agents }
        if board.agents.isEmpty { return .kits }
        return board.source == .showcase ? .showcase : .agents
    }

    private func deck(_ board: AgentsBoard, query: AgentsQuery) -> AgentsDeck {
        let inputs = station.inputs
        return deckMemo.value(
            board: board, list: list, query: query, bangbooSearch: bangbooSearch,
            bangboosSort: bangboosSort, catalog: inputs.catalog, remoteArt: inputs.remoteArt,
            region: inputs.region
        )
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
        let roster = board.agents.isEmpty ? board.kits : board.agents
        return AgentSearchSurface(agents: roster.compactMap { catalog.agent($0.id) },
                                  builtAgentIDs: Set(board.agents.filter(\.isBuilt).map(\.id)),
                                  remoteArt: station.inputs.remoteArt)
    }

    private func searchFace(_ board: AgentsBoard) -> StationSearchFace<AgentSearchQuery> {
        switch list {
        case .agents:
            return StationSearchFace(agentSurface(board))
        case .bangboos:
            let catalog = station.inputs.catalog
            let owned = board.bangboos.compactMap { catalog.bangboo($0.id) }
            return StationSearchFace(BangbooSearchSurface(bangboos: owned, remoteArt: station.inputs.remoteArt))
        }
    }

    private func present(_ route: PublicSheetRoute) {
        navigation.present(route, on: .agents)
    }

    private func instrument(_ board: AgentsBoard, expanded: Bool) -> some View {
        let inputs = station.inputs
        let failure = inputs.showcaseFailure.map(AccountBoard.enkaProblem) ?? board.buildsFailure(inputs).map {
            AgentsFormat.buildsError($0).title
        }
        let doubleDropDetail: String? = expanded
            ? DomainsBoard.doubleDropEnds(inputs).map { "Double drops · \(EndgameFormat.spanText($0.timeIntervalSince(inputs.now))) left" }
            : nil
        return AgentsInstrument(board: board, expanded: expanded, reading: inputs.readingRoster || inputs.readingEquipment,
                                failure: failure,
                                format: EndgameFormat(region: inputs.region),
                                doubleDropDetail: doubleDropDetail,
                                reduceMotion: reduceMotion,
                                go: go).equatable()
    }

    private func go(_ place: AgentsDrawerPlace) {
        opens += 1
        navigation.jump(from: .agents, reduceMotion: reduceMotion) {
            switch place {
            case .build(let agent): navigation.presentBuild(of: agent, on: .agents)
            case .bangboos:
                withAnimation(reduceMotion ? PublicMotion.wellReduced : PublicMotion.land) {
                    list = .bangboos
                }
            case .domains: present(.discDomains)
            case .kit(let name): navigation.present(CodexSheetRoute.agentKit(name: name), on: .agents)
            case .account: present(.account)
            }
        }
    }

    private func open(_ target: AgentsDeckTarget?, from deck: AgentsDeck) {
        switch target {
        case .agent(let id), .kit(let id):
            opens += 1
            openListed(id)
        case .bangboo(let id):
            opens += 1
            browse = AgentsBrowse(bangboo: id, from: deck, uid: station.inputs.uid)
            paged.item = nil
            present(.bangboo(id))
        case .codexAgent(let name):
            opens += 1
            navigation.present(CodexSheetRoute.agentKit(name: name), on: .agents)
        case .coming, nil:
            break
        }
    }

    /// Opens a build from the list on screen, so its pager follows the same filters, sort and search.
    private func openListed(_ agent: AgentID, fromOnDeck: Bool = false) {
        let query = AgentsDeck.query(agentSearch, sort: agentsSort, starredFirst: starredFirst)
        let browse = AgentsBrowse(opening: agent, from: station.agentsBoard, query: query, uid: station.inputs.uid,
                                  fromOnDeck: fromOnDeck)
        self.browse = browse
        paged.item = nil
        present(browse.route)
    }

    /// Brings the last card shown in the drawer back into view. A link that closes the sheet with its own list
    /// options decides the list itself.
    private func returnToPaged(in deck: AgentsDeck) {
        guard navigation.extras(of: .agents) == opened,
              let band = browse?.band(returningTo: paged.item, on: station.inputs.uid, in: deck,
                                      ledger: layout.wrappedValue == .ledger, marks: marks) else { return }
        withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) {
            position.scrollTo(id: band, anchor: .center)
        }
    }

    private func menu(_ target: AgentsDeckTarget?, board: AgentsBoard) -> AgentsCardMenu? {
        guard let id = target?.agent, let agent = board.agent(id) else { return nil }
        return AgentsCardMenu(agent: agent, onAction: { opens += 1 }, present: present)
    }

    /// The roster outlives a tab switch, so a link's options apply once and later changes survive coming back.
    private func open(_ extras: [String: String]) {
        guard extras != opened else { return }
        opened = extras
        let options = AgentsLinkOptions(extras: extras)
        if let list = options.list { self.list = list }
        if let sort = options.sort { agentsSort = sort.rawValue }
        agentSearch = options.applied(to: agentSearch)
        if options.opensSearch { searching = true }
    }

    private struct Reflow: Equatable {
        let sort: String
        let bangbooSort: String
        let starredFirst: Bool
    }
}

struct AgentsCardMenu: View {
    let agent: AgentsBoard.Agent
    let onAction: () -> Void
    let present: (PublicSheetRoute) -> Void
    @Environment(PublicStation.self) private var station

    var body: some View {
        Button(agent.isStarred ? "Unstar" : "Star", systemImage: agent.isStarred ? "star.slash" : "star") {
            onAction()
            Task { await station.setStarred(!agent.isStarred, agent: agent.id) }
        }
        HighlightAgentButton(id: agent.id)
        if agent.build != nil {
            Button("Share build", systemImage: "square.and.arrow.up") {
                onAction()
                present(.shareBuild(agent.id))
            }
        }
    }
}
