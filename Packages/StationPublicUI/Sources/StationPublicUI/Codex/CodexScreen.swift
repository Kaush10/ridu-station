import StationCore
import StationDesignKit
import SwiftUI

struct CodexScreen: View {
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var searching = false
    @State private var opened: [String: String] = [:]
    @State private var marks = UnobservedScrollMarks()
    @State private var position = ScrollPosition()
    @State private var arriving: CodexCategory?
    @State private var switches = 0
    @State private var opens = 0
    private let preferences = CodexPreferences()

    var body: some View {
        @Bindable var navigation = navigation
        let inputs = station.inputs
        let board = station.codexBoard
        let query = navigation.codexSearch
        let category = CodexCategory(query.category)
        let engine = CodexSearchEngine(inputs)
        let matches = CodexDeck.matches(query, engine: engine, board: board)
        let deck = CodexDeck.make(board, query: query, matches: matches, sort: preferences.sort(category).wrappedValue,
                                  group: preferences.group(category)?.wrappedValue,
                                  equippedOnly: preferences.equippedOnly.wrappedValue, now: inputs.now)
        let surface = CodexSearchSurface(engine: engine, remoteArt: inputs.remoteArt)
        let searched = matches != nil
        let layout = preferences.layout(category)
        let wordmark = BrushWordmark.Name.codex
        ScrollViewReader { proxy in
            PublicHead(detent: navigation.detentBinding(for: .codex), lip: board.isOffline ? .amber : .unlit,
                       readout: deck.readout, title: wordmark.title, pageContentOwnsLayout: true) {
                BrushWordmark(wordmark)
            } medium: {
                CodexInstrument(board: board, category: Binding { category } set: { select($0, from: deck) })
            } expanded: {
                EmptyView()
            } content: {
                VStack(spacing: 0) {
                    lead(deck, board: board, surface: surface, searched: searched)
                    // A category's sections are its own deck: a switch cross-fades them in place, where a lazy stack
                    // would hold the old sections' space as they fade and slide the new ones up.
                    DeckView(kind: deck.kind, sections: deck.sections, layout: layout.wrappedValue, proxy: proxy,
                             chrome: .codex, marks: marks, onOpen: { open(deck.targets[$0.id]) },
                             onTrailing: { _ in openStageBuffs() }, menu: { _ -> EmptyView? in nil }) {
                        EmptyView()
                    } footer: { _ in
                        EmptyView()
                    }
                    .id(category)
                }
                .sensoryFeedback(PublicHaptics.selection, trigger: Reflow(category: category, sort: preferences.sort(category).wrappedValue,
                                                                         group: preferences.group(category)?.wrappedValue,
                                                                         equippedOnly: preferences.equippedOnly.wrappedValue)) {
                    $0.category == $1.category
                }
                .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: searched)
                .stationSearchResults()
            }
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height } action: { _, height in
                marks.viewport = height
            }
            .onChange(of: category) { _, next in
                guard arriving == next else { return }
                arriving = nil
                let place = navigation.codexPlaces[next].flatMap { place in
                    deck.sections.contains { DeckBandCards.bands(in: $0).contains { $0.id == place.id } } ? place : nil
                }
                withAnimation(reduceMotion ? PublicMotion.wellReduced : PublicMotion.land) {
                    if let place {
                        position.scrollTo(id: place.id, anchor: place.anchor)
                    } else {
                        position.scrollTo(edge: .top)
                    }
                }
            }
        }
        .stationSearch($navigation.codexSearch, in: surface, isPresented: $searching) { openSuggestion($0, deck: deck) }
        .scrollDismissesKeyboard(.immediately)
        .sensoryFeedback(PublicHaptics.segment, trigger: switches)
        .sensoryFeedback(PublicHaptics.selection, trigger: opens)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ViewSortMenu(layout: layout) {
                    CodexViewMenu(category: category, preferences: preferences, tokens: tokens,
                                  animation: PublicMotion.unlessReduced(PublicMotion.land, reduceMotion))
                }
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .sheet(item: navigation.codexSheetBinding(of: .codex)) { route in
            CodexPresentedSheet(route: route, root: .codex)
        }
        .sheet(item: navigation.sheet(of: .codex, where: { !$0.isAccount })) { route in
            AgentsSheet(route: route)
        }
        .task {
            apply(navigation.extras(of: .codex))
            await station.loadAssaultBriefs()
        }
        .task(id: station.inputs.uid) {
            if station.inputs.roster?.builtAgents.isEmpty ?? true {
                await station.readAgents()
            }
        }
        .onChange(of: navigation.extras(of: .codex)) { _, extras in apply(extras) }
    }

    @ViewBuilder
    private func lead(_ deck: CodexDeck, board: CodexBoard, surface: CodexSearchSurface, searched: Bool) -> some View {
        if !searched {
            CodexCoverDeck(cover: deck.cover, category: deck.category, counts: Self.counts(board)) { select($0, from: deck) }
                .padding(.horizontal, PublicMetric.gutter)
                .padding(.top, AgentsOnDeckLayout.slabTop)
                .transition(.opacity)
        } else if deck.isEmpty {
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
            .padding(.top, AgentsOnDeckLayout.slabTop)
        }
        Color.clear.frame(height: PublicMetric.sectionGap + (searched ? AgentsOnDeckLayout.slabTop : 0))
    }

    static func counts(_ board: CodexBoard) -> [CodexCategory: Int] {
        [.bosses: board.bosses.count, .wEngines: board.wEngines.count, .driveDiscs: board.driveDiscs.count,
         .bangboos: board.bangboos.count, .agents: board.agents.count]
    }

    private var tokens: Binding<[CodexSearchToken]> {
        Binding { navigation.codexSearch.tokens } set: { navigation.codexSearch.setTokens($0) }
    }

    private func select(_ next: CodexCategory, from deck: CodexDeck) {
        let current = CodexCategory(navigation.codexSearch.category)
        guard next != current else { return }
        navigation.codexPlaces[current] = marks.place(in: deck.sections)
        marks.pinned.removeAll()
        marks.bands.removeAll()
        switches += 1
        arriving = next
        withAnimation(reduceMotion ? PublicMotion.wellReduced : PublicMotion.land) {
            navigation.codexSearch.selectCategory(next.searchCategory)
        }
    }

    private func open(_ target: CodexDeckTarget?) {
        switch target {
        case .route(let route):
            opens += 1
            navigation.present(route, on: .codex)
        case .build(let agent):
            opens += 1
            navigation.present(PublicSheetRoute.build(agent, .overview), on: .codex)
        case nil:
            break
        }
    }

    private func openStageBuffs() {
        opens += 1
        navigation.present(CodexSheetRoute.stageBuffs(cycleId: station.inputs.companion.currentAssaultBrief?.cycleId),
                           on: .codex)
    }

    private func openSuggestion(_ id: String, deck: CodexDeck) {
        let card: String? = switch id {
        case let id where id.hasPrefix("boss-"):
            deck.targets.keys.first { deck.targets[$0] == .route(.bossDossier(bossName: String(id.dropFirst(5)))) }
        case let id where id.hasPrefix("engine-"): "wengine-" + id.dropFirst(7)
        case let id where id.hasPrefix("disc-"): id
        case let id where id.hasPrefix("bangboo-"): "codex-bangboo-" + id.dropFirst(8)
        case let id where id.hasPrefix("agent-"): "codex-agent-" + id.dropFirst(6)
        default: nil
        }
        if id.hasPrefix("boss-"), card == nil {
            open(.route(.bossDossier(bossName: String(id.dropFirst(5)))))
        } else {
            open(card.flatMap { deck.targets[$0] })
        }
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

private struct CodexEmptySearch: View {
    let category: CodexCategory
    let hasTokens: Bool
    let clearTokens: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Text("No \(category.title) match").publicText(CodexStyle.cardTitle).multilineTextAlignment(.center)
            if hasTokens {
                Button("Clear tokens", action: clearTokens)
                    .buttonStyle(.publicKey(.metal, compact: true))
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 96)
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

    var body: some View {
        switch route {
        case .bossDossier(let bossName, let cycleId, let tab):
            BossDossierSheet(bossName: bossName, cycleId: cycleId, initialTab: tab, root: root)
        case .wEngine(let id, let name):
            WEngineInspectSheet(engineID: id, engineName: name)
        case .driveDisc(let id, let name):
            DriveDiscInspectSheet(discID: id, discName: name, root: root)
        case .bangboo(let name):
            CodexBangbooSheet(name: name)
        case .agentKit(let name):
            CodexAgentKitSheet(name: name)
        case .shiyuFrontiers(let cycleID):
            ShiyuFrontierSheet(cycleID: cycleID)
        case .stageBuffs(let cycleId):
            StageBuffsSheet(cycleId: cycleId)
        }
    }
}

private struct CodexInstrument: View {
    let board: CodexBoard
    @Binding var category: CodexCategory

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                metric(.bosses, board.bosses.count)
                metric(.wEngines, board.wEngines.count)
            }
            HStack(spacing: 8) {
                metric(.driveDiscs, board.driveDiscs.count)
                metric(.bangboos, board.bangboos.count)
                metric(.agents, board.agents.count)
            }
        }
        .padding(EdgeInsets(top: 16, leading: PublicMetric.gutter, bottom: 6, trailing: PublicMetric.gutter))
    }

    private func metric(_ item: CodexCategory, _ count: Int) -> some View {
        let active = category == item
        // style: allow-top-drawer-nav: select a Codex category
        return Button {
            category = item
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title.uppercased())
                    .publicText(CodexStyle.kicker, color: active ? PublicColor.onLit : PublicColor.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                PublicFigure("\(count)", style: CodexStyle.statFigure,
                             color: active ? PublicColor.onLit : PublicColor.text)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: PublicMetric.tap, alignment: .leading)
            .background {
                if active {
                    PublicSurface.litKey(shape: .rounded(PublicRadius.instrument)).equatable()
                } else {
                    PublicSurface.well(radius: PublicRadius.instrument).equatable()
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

