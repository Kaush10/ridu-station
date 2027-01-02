import StationCore
import StationDesignKit
import SwiftUI

struct CodexScreen: View {
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var read = CodexRead()
    @AppStorage("codex.lastCategory") private var lastCategory = CodexCategory.bosses.rawValue
    @State private var searching = false
    @State private var opened: [String: String] = [:]
    @State private var marks = UnobservedScrollMarks()
    @State private var position = ScrollPosition()
    @State private var arriving: (category: CodexCategory, fromCover: Bool)?
    @State private var fill = CodexSwitchFill()
    @State private var switches = 0
    @State private var opens = 0
    @State private var browse: CodexBrowse?
    @State private var builds: AgentsBrowse?
    @State private var deckMemo = CodexDeck.Memo()
    private let preferences = CodexPreferences()

    var body: some View {
        @Bindable var navigation = navigation
        let inputs = station.inputs
        let codex = station.codex
        let board = codex.board
        let query = navigation.codexSearch
        let category = CodexCategory(query.category)
        let surface = codex.surface
        let projected = deckMemo.value(
            codex: codex, query: query, sort: preferences.sort(category).wrappedValue,
            group: preferences.group(category)?.wrappedValue,
            equippedOnly: preferences.equippedOnly.wrappedValue, now: inputs.now
        )
        let matches = projected.matches
        let deck = projected.deck
        let searched = matches != nil
        let loading = loadingSubject(category, board: board)
        let layout = preferences.layout(category)
        let wordmark = BrushWordmark.Name.codex
        let counts = Self.counts(board)
        let showStatus = counts[category] == 0 && (read.loading || read.failed)
        let readout = loading?.uppercased() ?? deck.readout
        let nextCycle = nextAssaultCycle(board, inputs: inputs)
        ScrollViewReader { proxy in
            PublicHead(detent: navigation.detentBinding(for: .codex), lip: .unlit,
                       readout: readout, title: wordmark.title, pageContentOwnsLayout: true) {
                BrushWordmark(wordmark)
            } medium: {
                instrument(board, category: category, next: nextCycle, expanded: false)
            } expanded: {
                instrument(board, category: category, next: nextCycle, expanded: true)
            } content: {
                VStack(spacing: 0) {
                    if showStatus {
                        CodexStatusRow(subject: "Codex", loading: read.loading) { read.retry() }
                            .padding(.horizontal, PublicMetric.gutter).padding(.top, 12)
                    }
                    lead(deck, counts: counts, surface: surface, matches: matches, loading: loading)
                    // Clear the old rows before the new labels settle into the same space.
                    DeckView(kind: deck.kind, sections: deck.sections, layout: layout.wrappedValue, proxy: proxy,
                             chrome: .codex, marks: marks, onOpen: { open(deck.targets[$0.id], from: deck) },
                             onTrailing: { _ in openStageBuffs() }, menu: { _ -> EmptyView? in nil }) {
                        EmptyView()
                    } footer: { _ in
                        EmptyView()
                    }
                    .id(category)
                    .transition(CodexCoverLayout.replaceText(reduceMotion: reduceMotion, enter: PublicMotion.todayScreenIn))
                }
                .sensoryFeedback(PublicHaptics.selection, trigger: Reflow(category: category, sort: preferences.sort(category).wrappedValue,
                                                                         group: preferences.group(category)?.wrappedValue,
                                                                         equippedOnly: preferences.equippedOnly.wrappedValue)) {
                    $0.category == $1.category
                }
                .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: searched)
                .stationSearchResults()
                .coordinateSpace(.deckPage)
            }
            .scrollPosition($position)
            .modifier(DeckRestore(scope: .codex(category.listScope), sections: deck.sections,
                                  marks: marks, position: $position,
                                  session: arriving?.category == category ? navigation.codexPlaces[category] : nil,
                                  skipRestore: arriving?.fromCover == true))
            .onChange(of: category) { _, next in
                if CodexListPreferences.restoresLists { lastCategory = next.rawValue }
                guard let arrival = arriving, arrival.category == next else { return }
                arriving = nil
                // A tab or swipe on the cover must keep the controls under the finger.
                if arrival.fromCover {
                    position.scrollTo(edge: .top)
                    return
                }
                let place = navigation.codexPlaces[next].flatMap { place in
                    deck.sections.contains { DeckBandCards.bands(in: $0).contains { $0.id == place.id } } ? place : nil
                }
                marks.settled = place
                withAnimation(reduceMotion ? PublicMotion.wellReduced : PublicMotion.land) {
                    if let place {
                        position.scrollTo(id: place.id, anchor: place.anchor)
                    } else {
                        position.scrollTo(edge: .top)
                    }
                }
            }
        }
        .stationSearch($navigation.codexSearch, in: StationSearchFace(surface), isPresented: $searching,
                       open: { open(board.searchTarget($0), from: deck) }) {
            ViewSortMenu(layout: layout) {
                CodexViewMenu(category: category, preferences: preferences, tokens: tokens,
                              animation: PublicMotion.unlessReduced(PublicMotion.land, reduceMotion))
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .sensoryFeedback(PublicHaptics.segment, trigger: switches)
        .sensoryFeedback(PublicHaptics.selection, trigger: opens)
        .modifier(CodexSheets(browse: $browse, builds: $builds) { page, opening, uid in
            guard inputs.uid == uid, navigation.extras(of: .codex) == opened,
                  let band = deck.band(returningTo: page, from: opening, catalog: inputs.catalog,
                                       ledger: layout.wrappedValue == .ledger, marks: marks) else { return }
            withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) {
                position.scrollTo(id: band, anchor: .center)
            }
        })
        .onDisappear { navigation.dropJump(from: .codex) }
        .onAppear {
            let extras = navigation.extras(of: .codex)
            if CodexListPreferences.restoresLists, extras.isEmpty, let last = CodexCategory(rawValue: lastCategory) {
                navigation.codexSearch = CodexListPreferences().codexSearch(last)
            }
            apply(extras)
        }
        .onChange(of: query) { _, next in
            guard CodexListPreferences.restoresLists else { return }
            let store = CodexListPreferences()
            let category = CodexCategory(next.category)
            guard store.codexSearch(category) != next else { return }
            store[restore: .codex(category.listScope)] = ListRestore(text: next.text, filters: .codex(next.tokens))
        }
        .codexRead($read, resource: inputs.region, offline: inputs.isOffline) {
            await station.readCodex()
        }
        .task(id: station.inputs.uid) {
            if station.inputs.roster?.builtAgents.isEmpty ?? true {
                await station.readAgents()
            }
        }
        .onChange(of: navigation.extras(of: .codex)) { _, extras in apply(extras) }
    }

    private func loadingSubject(_ category: CodexCategory, board: CodexBoard) -> String? {
        let inputs = station.inputs
        switch category {
        case .bosses:
            return board.cycle == nil && (read.loading || inputs.companion.isLoadingCycle) ? "Loading cycle" : nil
        case .wEngines, .driveDiscs:
            return inputs.readingEquipment && inputs.roster?.builtAgents.isEmpty == true ? "Reading equipment" : nil
        case .agents:
            return inputs.readingRoster ? "Reading agents" : nil
        case .bangboos:
            return inputs.readingBangboos ? "Reading Bangboos" : nil
        }
    }

    @ViewBuilder
    private func lead(_ deck: CodexDeck, counts: [CodexCategory: Int], surface: CodexSearchSurface, matches: Set<String>?, loading: String?) -> some View {
        let searched = matches != nil
        if !searched || deck.isEmpty || deck.cover.specialty != nil {
            CodexCoverDeck(cover: deck.cover, category: deck.category, counts: counts, loading: loading, tokens: tokens) {
                select($0, fromCover: true)
            }
                .padding(.horizontal, PublicMetric.gutter)
                .padding(.top, AgentsOnDeckLayout.slabTop)
                .transition(.opacity)
        }
        let equippedOnly = deck.category == .wEngines && preferences.equippedOnly.wrappedValue
        if deck.isEmpty && equippedOnly && station.inputs.readingEquipment {
            if loading == nil || deck.cover.specialty != nil {
                AgentReadingRow(label: "Reading equipped W-Engines").padding(.horizontal, PublicMetric.gutter)
            }
        } else if deck.isEmpty && equippedOnly && station.inputs.equipmentUnavailable {
            let retry = station.inputs.canRetryEquipment
            StationGlyphCard(systemName: "icloud.and.arrow.down", title: "Can’t read equipped items",
                             message: retry ? "Refresh to see equipped W-Engines."
                                 : "Check Account to see equipped W-Engines.") {
                if retry {
                    MetalKey("Refresh equipment", fillsWidth: true) {
                        Task {
                            if station.inputs.account.isLinked {
                                await station.retryBuilds()
                            } else {
                                await station.readAgents(force: true)
                            }
                        }
                    }
                } else {
                    MetalKey("Show all W-Engines", fillsWidth: true) { preferences.equippedOnly.wrappedValue = false }
                }
            }
            .padding(.horizontal, PublicMetric.gutter)
            .padding(.top, 14)
        } else if deck.isEmpty && equippedOnly && (matches?.isEmpty == false || !searched) {
            StationGlyphCard(systemName: "line.3.horizontal.decrease", title: "No equipped W-Engines",
                             message: searched ? "None of the matching W-Engines are equipped." : "No agents have a W-Engine equipped.") {
                MetalKey("Show all W-Engines", fillsWidth: true) { preferences.equippedOnly.wrappedValue = false }
            }
            .padding(.horizontal, PublicMetric.gutter)
            .padding(.top, 14)
        } else if searched && deck.isEmpty && !(read.loading && counts[deck.category] == 0) {
            Group {
                if let card = surface.suggestions(for: navigation.codexSearch).recovery {
                    SearchRecoveryCard(card, query: Bindable(navigation).codexSearch)
                } else {
                    CodexEmptySearch(category: deck.category, hasTokens: !navigation.codexSearch.tokens.isEmpty) {
                        tokens.wrappedValue = []
                    }
                }
            }
            .padding(.horizontal, PublicMetric.gutter)
            .padding(.top, 14)
        }
        if searched { Color.clear.frame(height: AgentsOnDeckLayout.slabTop) }
    }

    static func counts(_ board: CodexBoard) -> [CodexCategory: Int] {
        [.bosses: board.bosses.count, .wEngines: board.wEngines.count, .driveDiscs: board.driveDiscs.count,
         .bangboos: board.bangboos.count, .agents: board.agents.count]
    }

    private var tokens: Binding<[CodexSearchToken]> {
        Binding { navigation.codexSearch.tokens } set: { navigation.codexSearch.setTokens($0) }
    }

    private func nextAssaultCycle(_ board: CodexBoard, inputs: PublicInputs) -> CodexNextCycle? {
        let catalog = inputs.catalog.endgame
        guard let lineup = catalog.nextAssaultLineup(after: inputs.now)
            ?? PublicCatalog.bundled.endgame.nextAssaultLineup(after: inputs.now) else { return nil }
        let bosses = lineup.bosses.compactMap { name in
            let canonical = catalog.boss(named: name)?.name ?? PublicCatalog.bundled.endgame.boss(named: name)?.name ?? name
            return board.bosses.first { $0.name == canonical }
        }
        return bosses.isEmpty ? nil : CodexNextCycle(opens: lineup.opens, bosses: bosses)
    }

    private func instrument(_ board: CodexBoard, category: CodexCategory, next: CodexNextCycle?, expanded: Bool) -> some View {
        let inputs = station.inputs
        return CodexInstrument(board: board, category: category, next: next,
                               linked: inputs.account.isLinked, expanded: expanded,
                               readingCycle: read.loading || inputs.companion.isLoadingCycle, fill: fill) { place in
            switch place {
            case .sheet(let route):
                opens += 1
                navigation.jump(from: .codex, reduceMotion: reduceMotion) { navigation.present(route, on: .codex) }
            case .category(let next):
                guard next != CodexCategory(navigation.codexSearch.category) else {
                    navigation.setDetent(.compact, of: .codex)
                    return
                }
                fill.jump(to: next, on: navigation, reduceMotion: reduceMotion) {
                    select(next, fromCover: false)
                }
            }
        }
    }

    private func select(_ next: CodexCategory, fromCover: Bool) {
        let current = CodexCategory(navigation.codexSearch.category)
        guard next != current else { return }
        navigation.codexPlaces[current] = fromCover ? nil : marks.settled
        marks.settled = nil
        marks.pinned.removeAll()
        marks.bands.removeAll()
        if fromCover { switches += 1 }
        arriving = (next, fromCover)
        withAnimation(reduceMotion ? PublicMotion.wellReduced : PublicMotion.land) {
            navigation.codexSearch = CodexListPreferences.restoresLists
                ? CodexListPreferences().codexSearch(next) : CodexSearchQuery(category: next.searchCategory)
        }
    }

    /// Opens a card from the deck on screen, so its pager follows the same filters, sort and search.
    private func open(_ target: CodexDeckTarget?, from deck: CodexDeck) {
        let inputs = station.inputs
        switch target {
        case .route(let route):
            opens += 1
            browse = CodexBrowse(opening: route, from: deck, catalog: inputs.catalog, uid: inputs.uid)
            navigation.present(route, on: .codex)
        case .build(let agent):
            opens += 1
            builds = AgentsBrowse(opening: agent, from: deck, uid: inputs.uid)
            navigation.presentBuild(of: agent, on: .codex)
        case nil:
            break
        }
    }

    private func openStageBuffs() {
        opens += 1
        navigation.present(CodexSheetRoute.stageBuffs(cycleId: station.inputs.companion.currentAssaultBrief?.cycleId),
                           on: .codex)
    }

    private func apply(_ extras: [String: String]) {
        guard extras != opened else { return }
        opened = extras
        var query = navigation.codexSearch
        if let raw = extras["category"], let parsed = CodexCategory(rawValue: raw) {
            query.selectCategory(parsed.searchCategory)
        }
        if let search = extras["search"] {
            query.text = search
        }
        var tokens = query.tokens
        if let weakness = extras["weakness"].flatMap(Attribute.init(rawValue:)) { tokens.append(.weakness(weakness)) }
        if let specialty = extras["specialty"].flatMap(Specialty.init(rawValue:)) { tokens.append(.specialty(specialty)) }
        query.setTokens(tokens)
        navigation.codexSearch = query
    }

    private struct Reflow: Equatable {
        let category: CodexCategory
        let sort: String
        let group: String?
        let equippedOnly: Bool
    }
}

/// The sheets the Codex presents. One opened from the deck keeps that deck's order; a link, the head or another sheet
/// opens with none and pages everything.
private struct CodexSheets: ViewModifier {
    @Binding var browse: CodexBrowse?
    @Binding var builds: AgentsBrowse?
    let onReturn: (CodexPage, CodexDeckTarget, GameUID?) -> Void
    @State private var paged = DeckPageMark<CodexPage>()
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    func body(content: Content) -> some View {
        content
            .sheet(item: navigation.codexSheetBinding(of: .codex)) { [browse] route in
                CodexPresentedSheet(route: route, root: .codex, browse: browse?.route == route ? browse : nil) {
                    paged.item = $0
                }
            }
            .sheet(item: navigation.sheet(of: .codex, where: { !$0.isAccount })) { [builds] route in
                AgentsSheet(route: route, root: .codex, browse: builds?.route == route ? builds : nil) { target in
                    if case .agent(let id) = target {
                        paged.item = station.inputs.catalog.agent(id).map { CodexPage($0) }
                    }
                }
            }
            .onChange(of: navigation.codexSheet(of: .codex)) { old, route in
                if let browse, browse.route == old, let page = paged.item, !navigation.hasSheet(on: .codex) {
                    onReturn(page, .route(browse.route), browse.uid)
                }
                paged.item = nil
                if browse?.route != route { browse = nil }
            }
            .onChange(of: navigation.sheet(of: .codex)) { old, route in
                if let builds, builds.route == old, case .build(let id, _) = builds.route,
                   let page = paged.item, !navigation.hasSheet(on: .codex) {
                    onReturn(page, .build(id), builds.uid)
                }
                paged.item = nil
                if builds?.route != route { builds = nil }
            }
    }
}

private struct CodexEmptySearch: View {
    let category: CodexCategory
    let hasTokens: Bool
    let clearTokens: () -> Void

    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        StationGlyphCard(systemName: "minus.magnifyingglass", title: "No \(category.title) match",
                         message: hasTokens ? "Try removing a filter." : "Try a shorter name or check the spelling.") {
            if hasTokens {
                MetalKey("Clear tokens", fillsWidth: true, action: clearTokens)
            } else {
                MetalKey("Clear search", fillsWidth: true) { navigation.codexSearch.text = "" }
            }
        }
    }
}

struct CodexPreferences: DynamicProperty {
    @AppStorage(CodexListScope.codex(.bosses).layoutKey) private var bossesLayout = CodexListLayout.gallery
    @AppStorage(CodexListScope.codex(.wEngines).layoutKey) private var wEnginesLayout = CodexListLayout.gallery
    @AppStorage(CodexListScope.codex(.driveDiscs).layoutKey) private var discsLayout = CodexListLayout.gallery
    @AppStorage(CodexListScope.codex(.bangboos).layoutKey) private var bangboosLayout = CodexListLayout.gallery
    @AppStorage(CodexListScope.codex(.agents).layoutKey) private var agentsLayout = CodexListLayout.gallery
    @AppStorage(CodexListScope.codex(.bosses).sortKey) private var bossesSort = CodexDeck.defaultSort(.bosses)
    @AppStorage(CodexListScope.codex(.wEngines).sortKey) private var wEnginesSort = CodexDeck.defaultSort(.wEngines)
    @AppStorage(CodexListScope.codex(.driveDiscs).sortKey) private var discsSort = CodexDeck.defaultSort(.driveDiscs)
    @AppStorage(CodexListScope.codex(.bangboos).sortKey) private var bangboosSort = CodexDeck.defaultSort(.bangboos)
    @AppStorage(CodexListScope.codex(.agents).sortKey) private var agentsSort = CodexDeck.defaultSort(.agents)
    @AppStorage(CodexCategory.bosses.groupByKey ?? "") private var bossesGroup = CodexDeck.defaultGroup(.bosses) ?? ""
    @AppStorage(CodexCategory.wEngines.groupByKey ?? "") private var wEnginesGroup = CodexDeck.defaultGroup(.wEngines) ?? ""
    @AppStorage(CodexCategory.driveDiscs.groupByKey ?? "") private var discsGroup = CodexDeck.defaultGroup(.driveDiscs) ?? ""
    @AppStorage(CodexListScope.Category.wEngines.equippedOnlyKey ?? "") private var equipped = false

    func layout(_ category: CodexCategory) -> Binding<CodexListLayout> {
        switch category {
        case .bosses: $bossesLayout
        case .wEngines: $wEnginesLayout
        case .driveDiscs: $discsLayout
        case .bangboos: $bangboosLayout
        case .agents: $agentsLayout
        }
    }

    func sort(_ category: CodexCategory) -> Binding<String> {
        switch category {
        case .bosses: $bossesSort
        case .wEngines: $wEnginesSort
        case .driveDiscs: $discsSort
        case .bangboos: $bangboosSort
        case .agents: $agentsSort
        }
    }

    func group(_ category: CodexCategory) -> Binding<String>? {
        switch category {
        case .bosses: $bossesGroup
        case .wEngines: $wEnginesGroup
        case .driveDiscs: $discsGroup
        case .bangboos, .agents: nil
        }
    }

    var equippedOnly: Binding<Bool> { $equipped }
}

extension CodexCategory {
    var groupByKey: String? {
        self == .driveDiscs ? "codex.groupBy.driveDiscs" : listScope.groupByKey
    }
}

struct CodexPresentedSheet: View {
    let route: CodexSheetRoute
    let root: PublicRoot
    var browse: CodexBrowse? = nil
    var onPage: (CodexPage) -> Void = { _ in }

    var body: some View {
        #if DEBUG
        if let board = CodexDrawerFixture.board, ["07.8", "08.8d"].contains(board) {
            CodexDrawerStateBoard(board: board)
        } else {
            drawer.gameDrawer()
        }
        #else
        drawer.gameDrawer()
        #endif
    }

    @ViewBuilder
    private var drawer: some View {
        switch route {
        case .bossDossier(let bossName, let cycleId, let tab):
            BossDossierSheet(bossName: bossName, cycleId: cycleId, initialTab: tab, root: root)
        case .wEngine(let id, let name):
            WEngineInspectSheet(engineID: id, engineName: name, root: root)
        case .driveDisc(let id, let name):
            DriveDiscInspectSheet(discID: id, discName: name, root: root)
        case .bangboo(let name):
            CodexBangbooSheet(name: name, browse: browse, onPage: onPage)
        case .agentKit(let name):
            CodexAgentKitSheet(name: name, root: root, browse: browse, onPage: onPage)
        case .shiyuFrontiers(let cycleID):
            ShiyuFrontierSheet(cycleID: cycleID)
        case .stageBuffs(let cycleId, let buffName):
            StageBuffsSheet(cycleId: cycleId, buffName: buffName)
        }
    }
}

