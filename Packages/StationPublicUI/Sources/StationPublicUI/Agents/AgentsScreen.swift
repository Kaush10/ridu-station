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
    @State private var crtLit = false
    @State private var strip = AgentsStripProgress()
    @State private var stripBand = AgentsOnDeckLayout.stripBand
    @State private var position = ScrollPosition()
    @State private var swaps = 0
    @State private var featuredAgent: AgentID?
    @State private var featuredBangboo: Int?
    @State private var stripTaps = 0
    @State private var opens = 0
    @State private var browse: AgentsBrowse?
    @State private var paged = DeckPageMark<AgentsDeckTarget>()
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
        let onDeck = searched ? nil : onDeck(board, query: query)
        let band = onDeck?.deck == nil || board.source == .showcase ? 0 : stripBand
        let wordmark = BrushWordmark.Name.agents
        let reading = list == .bangboos ? inputs.readingBangboos : inputs.readingRoster
        let readout = list == .agents && !reading && inputs.showcaseFailure != nil
            ? "SHOWCASE UNAVAILABLE"
            : AgentsFormat.readout(board, query: query, list: list, selected: nil, linked: inputs.account.isLinked, reading: reading)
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
                            if let onDeck {
                                anchor(onDeck, band: band)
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
            .scrollDismissesKeyboard(.immediately)
            .modifier(DeckRestore(scope: list.scope, sections: deck.sections, marks: marks, position: $position))
            .onChange(of: list) { _, next in
                if CodexListPreferences.restoresLists { lastList = next.rawValue }
                position.scrollTo(edge: .top)
            }
        }
        .stationSearch(list == .agents ? $agentSearch : $bangbooSearch, in: searchFace(board),
                       isPresented: $searching, open: { open(deck.searchTarget($0, in: board), from: deck) }) {
            ViewSortMenu(layout: layout) {
                AgentsViewMenu(list: list, owned: board.source == .hoyolab, sort: list == .agents ? $agentsSort : $bangboosSort,
                               tokens: tokens, starredFirst: $starredFirst)
            }
        }
        .sensoryFeedback(PublicHaptics.segment, trigger: swaps)
        .sensoryFeedback(PublicHaptics.selection, trigger: stripTaps)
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
        .onAppear {
            guard CodexListPreferences.restoresLists, navigation.extras(of: .agents).isEmpty else { return }
            let store = CodexListPreferences()
            agentSearch = store.agentSearch(.agents)
            bangbooSearch = store.agentSearch(.bangboos)
            if inputs.account.isLinked { list = AgentsList(rawValue: lastList) ?? .agents }
        }
        .onChange(of: inputs.uid) {
            featuredAgent = nil
            featuredBangboo = nil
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
        switch list {
        case .agents:
            let deck = AgentsOnDeck(agentsIn: board, sections: sections, inputs: inputs, selected: featuredAgent)
            let tab = board.source == .showcase && deck != nil
                ? AgentsDeckTab(lockedWhileReading: false, showcase: true)
                : (board.bangboos.isEmpty ? nil : AgentsDeckTab(bangboosIn: board, inputs: inputs, selected: featuredBangboo))
            return deck == nil && tab == nil ? nil : (deck, tab)
        case .bangboos:
            let deck = AgentsOnDeck(bangboosIn: board, agentSections: sections, inputs: inputs, selected: featuredBangboo)
            return (deck, AgentsDeckTab(agentsIn: board, sections: sections, selected: featuredAgent))
        }
    }

    /// The strip's band is always in the page's top inset while there is a slab, so the anchor starts that far up to
    /// sit where Paper puts it.
    @ViewBuilder
    private func anchor(_ onDeck: (deck: AgentsOnDeck?, tab: AgentsDeckTab?), band: CGFloat) -> some View {
        Group {
            if let deck = onDeck.deck {
                AgentsOnDeckAnchor(deck: deck, tab: onDeck.tab, lit: reduceMotion || crtLit || navigation.hasEntered(.agents),
                                   onOpen: { openOnDeck(deck) }, onSwap: swap) { subject in
                    switch subject {
                    case .agent(let id): featuredAgent = id
                    case .bangboo(let id): featuredBangboo = id
                    }
                }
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
        if list == .agents && station.agentsBoard.source == .showcase {
            opens += 1
            present(.accountPage(.signIn))
            return
        }
        swaps += 1
        withAnimation(reduceMotion ? PublicMotion.wellReduced : PublicMotion.land) {
            list = list == .agents ? .bangboos : .agents
        }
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
        switch list {
        case .agents:
            let inputs = station.inputs
            return AgentsDeck.agents(board, query: query, catalog: inputs.catalog,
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

    private func present(_ route: PublicSheetRoute) {
        navigation.present(route, on: .agents)
    }

    private func instrument(_ board: AgentsBoard, expanded: Bool) -> some View {
        let inputs = station.inputs
        let failure = inputs.showcaseFailure.map(AccountBoard.enkaProblem) ?? board.buildsFailure(inputs).map {
            AgentsFormat.buildsError($0).title
        }
        return AgentsInstrument(board: board, expanded: expanded, reading: inputs.readingRoster || inputs.readingEquipment,
                                failure: failure,
                                format: EndgameFormat(region: inputs.region),
                                doubleDropEnds: expanded ? DomainsBoard.doubleDropEnds(inputs) : nil, now: inputs.now,
                                go: go)
    }

    private func go(_ place: AgentsDrawerPlace) {
        opens += 1
        switch place {
        case .build(let agent): navigation.presentBuild(of: agent, on: .agents)
        case .history(let agent): present(.buildHistory(agent))
        case .bangboos:
            navigation.setDetent(.compact, of: .agents)
            withAnimation(reduceMotion ? PublicMotion.wellReduced : PublicMotion.land) {
                list = .bangboos
            }
        case .domains: present(.discDomains)
        case .kit(let name): navigation.present(CodexSheetRoute.agentKit(name: name), on: .agents)
        case .account: present(.account)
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
        if agent.build != nil {
            Button("Build history", systemImage: "clock.arrow.circlepath") {
                onAction()
                present(.buildHistory(agent.id))
            }
            Button("Share build", systemImage: "square.and.arrow.up") {
                onAction()
                present(.shareBuild(agent.id))
            }
        }
    }
}
