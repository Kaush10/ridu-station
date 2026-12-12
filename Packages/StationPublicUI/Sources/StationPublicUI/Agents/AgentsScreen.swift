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
    @State private var selection: AgentsSelection?
    @State private var searching = false
    @State private var opened: [String: String] = [:]
    @State private var crtLit = false
    @State private var strip = AgentsStripProgress()
    @State private var stripBand = AgentsOnDeckLayout.stripBand
    @State private var position = ScrollPosition()
    @State private var swaps = 0
    @State private var stripTaps = 0
    @State private var opens = 0
    @AppStorage(CodexListScope.agents.layoutKey) private var agentsLayout = CodexListLayout.gallery
    @AppStorage(CodexListScope.agents.sortKey) private var agentsSort = "level"
    @AppStorage(CodexListScope.bangboos.layoutKey) private var bangboosLayout = CodexListLayout.gallery
    @AppStorage(CodexListScope.bangboos.sortKey) private var bangboosSort = "level"

    var body: some View {
        let inputs = station.inputs
        let board = station.agentsBoard
        let state = board.loadState(inputs)
        let query = AgentsDeck.query(agentSearch, sort: agentsSort, starredFirst: starredFirst)
        let deck = deck(board, query: query)
        let searched = isSearched
        let onDeck = searched ? nil : onDeck(board, query: query)
        let band = onDeck?.deck == nil || board.source == .showcase ? 0 : stripBand
        let wordmark = BrushWordmark.Name.agents
        let selected = selection?.agents.count
        ScrollViewReader { proxy in
            PublicHead(detent: navigation.detentBinding(for: .agents), lip: .unlit,
                       readout: AgentsFormat.readout(board, query: query, list: list, selected: selected,
                                                     linked: inputs.account.isLinked, reading: inputs.agentReads.isReading),
                       title: wordmark.title, pageContentOwnsLayout: true, backdrop: .scrim) {
                BrushWordmark(wordmark, finish: .white)
            } medium: {
                instrument(board, expanded: false)
                    .publicHeadReadout(state == .firstRead ? .readingAgents : AgentsFormat.headStatus(board, query: query, list: list, selected: selected,
                                                               linked: inputs.account.isLinked,
                                                               reading: inputs.agentReads.isReading)
                        .map(PublicHeadReadout.agents))
            } expanded: {
                instrument(board, expanded: true)
            } content: {
                Group {
                    if state == .firstRead && !searched {
                        AgentsReadingDeck(layout: layout.wrappedValue, present: present)
                            .onAppear { navigation.markEntered(.agents) }
                    } else {
                        DeckView(kind: deck.kind, sections: deck.sections, layout: layout.wrappedValue, proxy: proxy,
                                 selected: selectedCards(deck), chrome: chrome(board, searched: searched),
                                 marks: marks, onOpen: { open(deck.targets[$0.id]) },
                                 menu: { menu(deck.targets[$0.id], board: board) }) {
                            if let onDeck {
                                anchor(onDeck, band: band)
                            }
                            if !searched, list == .agents, [.coldStart, .unread, .emptyShowcase, .emptyRoster].contains(state) {
                                AgentsReadSlab(state: state, kits: board.kits.count, present: present)
                                    .padding(.bottom, layout.wrappedValue == .gallery ? 30 : 20)
                            }
                            lead(board, deck: deck, query: query, searched: searched)
                        } footer: { section in
                            footer(section, deck: deck)
                        }
                        .deckReflow(on: Reflow(sort: agentsSort, bangbooSort: bangboosSort, starredFirst: starredFirst,
                                               starred: board.starred),
                                    settled: board.source, reduceMotion: reduceMotion)
                    }
                }
                .animation(PublicMotion.headFade, value: state)
                .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: searched)
                .stationSearchResults()
                .coordinateSpace(.deckPage)
            } pinned: {
                if let deck = onDeck?.deck, board.source != .showcase {
                    AgentsStripBand(deck: deck, progress: strip) {
                        stripTaps += 1
                        withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) {
                            position.scrollTo(edge: .top)
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { stripBand = $0 }
                }
            }
            // Scrolling to the anchor by id snapped the next drag back to it; the edge does not.
            .scrollPosition($position)
            .modifier(DeckRestore(scope: list.scope, sections: deck.sections, marks: marks, position: $position))
            .onChange(of: list) { _, next in
                if CodexListPreferences.restoresLists { lastList = next.rawValue }
                position.scrollTo(edge: .top)
            }
        }
        .stationSearch(list == .agents ? $agentSearch : $bangbooSearch, in: searchFace(board),
                       isPresented: $searching, placesField: selection == nil, underHead: .agents) {
            open(deck.targets[$0])
        }
        .safeAreaBar(edge: .bottom) {
            if let selection {
                AgentsCompareTray(agents: selection.agents.compactMap(board.agent)) { compare(selection) }
                    .transition(.opacity)
            }
        }
        .sensoryFeedback(PublicHaptics.selection, trigger: selection?.agents) { old, new in
            old != nil && new != nil
        }
        .sensoryFeedback(PublicHaptics.segment, trigger: swaps)
        .sensoryFeedback(PublicHaptics.selection, trigger: stripTaps)
        .sensoryFeedback(PublicHaptics.selection, trigger: opens)
        .sensoryFeedback(trigger: rosterFailures, Self.failureHaptic)
        .task {
            await OfficialIcon.warm(AgentsStyle.attributes.map { CodexArtwork.icon(for: $0) }
                + AgentsStyle.specialties.map { CodexArtwork.icon(for: $0) })
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ViewSortMenu(layout: layout) {
                    AgentsViewMenu(list: list, owned: board.source == .hoyolab, sort: list == .agents ? $agentsSort : $bangboosSort,
                                   tokens: tokens, starredFirst: $starredFirst)
                }
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .sheet(item: navigation.sheet(of: .agents, where: { !$0.isAccount })) { route in
            AgentsSheet(route: route, root: .agents)
        }
        .sheet(item: navigation.codexSheetBinding(of: .agents)) { route in
            CodexPresentedSheet(route: route, root: .agents)
        }
        // A jump left pending when the page goes away must not land a sheet on a root no one is looking at.
        .onDisappear { navigation.dropJump() }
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

    /// The slab names the current list's subject; the tab under it names the other list, while it has one to swap to.
    /// A list with no subject keeps only the tab, so the swap back is never lost.
    private func onDeck(_ board: AgentsBoard, query: AgentsQuery) -> (deck: AgentsOnDeck?, tab: AgentsDeckTab?)? {
        let inputs = station.inputs
        let sections = board.sections(query)
        let hasAgents = board.source != .none && !board.agents.isEmpty
        switch list {
        case .agents:
            let deck = AgentsOnDeck(agentsIn: board, sections: sections, inputs: inputs)
            let tab = board.source == .showcase && deck != nil
                ? AgentsDeckTab(lockedWhileReading: false, showcase: true)
                : (board.bangboos.isEmpty ? nil : AgentsDeckTab(bangboosIn: board, inputs: inputs))
            return deck == nil && tab == nil ? nil : (deck, tab)
        case .bangboos:
            let deck = AgentsOnDeck(bangboosIn: board, agentSections: sections, inputs: inputs)
            let tab = hasAgents ? AgentsDeckTab(agentsIn: board, sections: sections) : nil
            return deck == nil && tab == nil ? nil : (deck, tab)
        }
    }

    /// The strip's band is always in the page's top inset while there is a slab, so the anchor starts that far up to
    /// sit where Paper puts it.
    @ViewBuilder
    private func anchor(_ onDeck: (deck: AgentsOnDeck?, tab: AgentsDeckTab?), band: CGFloat) -> some View {
        Group {
            if let deck = onDeck.deck {
                AgentsOnDeckAnchor(deck: deck, tab: onDeck.tab, lit: reduceMotion || crtLit || navigation.hasEntered(.agents),
                                   onOpen: { openOnDeck(deck) }, onSwap: swap)
                    .onAppear(perform: powerOn)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        AgentsStripProgress.progress(slab: proxy.frame(in: .scrollView), band: band)
                    } action: { strip.value = $0 }
            } else if let tab = onDeck.tab {
                AgentsTuckedTab(tab: tab, onSwap: swap)
                    .modifier(AgentsDeckFit(height: AgentsOnDeckLayout.tabHeight))
            }
        }
        .padding(.horizontal, PublicMetric.gutter)
        .padding(.top, AgentsOnDeckLayout.slabTop - band)
    }

    private func powerOn() {
        guard !navigation.hasEntered(.agents) else { return }
        navigation.markEntered(.agents)
        crtLit = true
    }

    private func swap() {
        if station.agentsBoard.source == .showcase {
            present(.accountPage(.signIn))
            return
        }
        swaps += 1
        withAnimation(reduceMotion ? PublicMotion.wellReduced : PublicMotion.land) {
            selection = nil
            list = list == .agents ? .bangboos : .agents
        }
    }

    private func openOnDeck(_ deck: AgentsOnDeck) {
        opens += 1
        switch deck.subject {
        case .agent(let id): navigation.presentBuild(of: id, on: .agents)
        case .bangboo(let id): present(.bangboo(id))
        }
    }

    @ViewBuilder
    private func lead(_ board: AgentsBoard, deck: AgentsDeck, query: AgentsQuery, searched: Bool) -> some View {
        let reads = station.inputs.agentReads
        if list == .agents, !board.agents.isEmpty, !searched {
            AgentsSelectRow(selecting: selection != nil) { setSelecting(selection == nil) }
                .padding(.bottom, board.source == .showcase && layout.wrappedValue == .gallery ? 10 : 0)
        }
        if let summary = deck.summary {
            AgentsSearchSummary(summary: summary, layout: layout.wrappedValue)
        }
        if list == .agents {
            if station.inputs.account.isLinked, let error = reads.buildsError {
                BuildReadErrorCard(error: error, isReading: reads.isReading, singleAgent: false,
                                   retry: { Task { await station.retryBuilds() } }, present: present)
                    .padding(.horizontal, PublicMetric.gutter)
                    .padding(.top, 16)
            }
            if deck.isEmpty, searched {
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
        switch list {
        case .agents:
            let inputs = station.inputs
            return AgentsDeck.agents(board, query: query, selecting: selection != nil, catalog: inputs.catalog,
                                     remoteArt: inputs.remoteArt) {
                AgentsFormat.opens($0, region: inputs.region)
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

    private func instrument(_ board: AgentsBoard, expanded: Bool) -> some View {
        let inputs = station.inputs
        return AgentsInstrument(board: board, expanded: expanded, reading: inputs.agentReads.isReading,
                                format: EndgameFormat(region: inputs.region),
                                doubleDropEnds: expanded ? DomainsBoard.doubleDropEnds(inputs) : nil, now: inputs.now,
                                go: go)
    }

    /// 08.14: a sheet or a page switch waits for the head to land on compact.
    private func go(_ place: AgentsDrawerPlace) {
        opens += 1
        switch place {
        case .build(let agent): jump(.build(agent, .discs))
        case .history(let agent): jump(.buildHistory(agent))
        case .compare(let agents) where agents.count >= 2: jump(.compare(Array(agents.prefix(AgentsFormat.compareLimit))))
        case .compare(let agents):
            navigation.jump(from: .agents, reduceMotion: reduceMotion) {
                list = .agents
                setSelecting(true, picking: agents.first)
            }
        case .bangboos:
            navigation.jump(from: .agents, reduceMotion: reduceMotion) {
                withAnimation(reduceMotion ? PublicMotion.wellReduced : PublicMotion.land) {
                    selection = nil
                    list = .bangboos
                }
            }
        case .domains: jump(.discDomains)
        case .kit(let name):
            navigation.jump(from: .agents, reduceMotion: reduceMotion) {
                navigation.present(CodexSheetRoute.agentKit(name: name), on: .agents)
            }
        case .account: jump(.account)
        }
    }

    private func jump(_ route: PublicSheetRoute) {
        navigation.jump(from: .agents, reduceMotion: reduceMotion) { present(route) }
    }

    private func open(_ target: AgentsDeckTarget?) {
        switch target {
        case .agent(let id):
            if selection != nil { toggle(id) } else { opens += 1; navigation.presentBuild(of: id, on: .agents) }
        case .kit(let id):
            if selection == nil { opens += 1; navigation.presentBuild(of: id, on: .agents) }
        case .bangboo(let id):
            opens += 1
            present(.bangboo(id))
        case .codexAgent(let name):
            opens += 1
            navigation.present(CodexSheetRoute.agentKit(name: name), on: .agents)
        case .coming, nil:
            break
        }
    }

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
        if let sort = options.sort { agentsSort = sort.rawValue }
        agentSearch = options.applied(to: agentSearch)
        if options.opensSearch { searching = true }
        if let select = options.select { selection = AgentsSelection(select) }
    }

    private struct Reflow: Equatable {
        let sort: String
        let bangbooSort: String
        let starredFirst: Bool
        let starred: [AgentID]
    }
}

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
