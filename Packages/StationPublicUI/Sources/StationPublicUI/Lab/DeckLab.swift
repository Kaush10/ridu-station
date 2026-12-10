#if DEBUG
import StationCore
import StationDesignKit
import SwiftUI

struct DeckLab: View {
    enum Page: String, CaseIterable, Identifiable {
        case agents, bangboos, bosses, wEngines, driveDiscs, codexBangboos, codexAgents, family, ledger
        var id: Self { self }

        var kind: DeckKind? { DeckKind(rawValue: rawValue) }

        var title: String {
            switch self {
            case .agents: "Agents"
            case .bangboos: "Bangboos"
            case .bosses: "Codex · Bosses"
            case .wEngines: "Codex · W-Engines"
            case .driveDiscs: "Codex · Drive Discs"
            case .codexBangboos: "Codex · Bangboos"
            case .codexAgents: "Codex · Agents"
            case .family: "01.2 Tile family"
            case .ledger: "01.3 Ledger rows"
            }
        }
    }

    @State private var page: Page
    @State private var codexQuery: CodexSearchQuery
    @State private var slow = false
    @State private var selecting = false
    @Environment(PublicStation.self) private var station

    init(page: Page) {
        _page = State(initialValue: page)
        _codexQuery = State(initialValue: CodexSearchQuery(category: page.kind?.codexCategory ?? .bosses))
    }

    var body: some View {
        let data = DeckLabData(station)
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Menu {
                        Picker("Page", selection: $page) {
                            ForEach(Page.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        HStack(spacing: 4) {
                            Text(page.title).publicText(DeckLabStyle.pageTitle).lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down").publicText(DeckLabStyle.chevron)
                        }
                        .fixedSize()
                    }
                    .accessibilityLabel("Lab page")
                    Spacer(minLength: 0)
                    Toggle("Select", isOn: $selecting).toggleStyle(.button).buttonStyle(.plain)
                        .publicText(DeckLabStyle.toggle(selecting))
                    Toggle("0.25×", isOn: $slow).toggleStyle(.button).buttonStyle(.plain)
                        .publicText(DeckLabStyle.toggle(slow))
                }
                .padding(.horizontal, 16)
                .frame(height: 44)
                switch page {
                case .family: DeckLabFamily(data: data)
                case .ledger: DeckLabLedger(data: data)
                default:
                    if let kind = page.kind {
                        DeckLabList(kind: kind, data: data, codexQuery: $codexQuery, pace: slow ? 0.25 : 1,
                                    selecting: selecting).id(kind)
                    }
                }
            }
            .background(PublicColor.ground)
            #if os(iOS)
            .toolbarVisibility(.hidden, for: .navigationBar)
            #endif
        }
        .accessibilityAddTraits(.isModal)
        .task { await station.readAgents() }
        .onChange(of: page) { _, next in
            if let category = next.kind?.codexCategory { codexQuery.selectCategory(category) }
        }
    }
}

enum DeckLabStyle {
    static let pageTitle = PublicTextStyle(15, .semibold)
    static let chevron = PublicTextStyle(11, .semibold, color: PublicColor.detail)
    static let slot = PublicTextStyle(10, .medium, tracking: 0.1, color: PublicColor.faint)
    static func toggle(_ on: Bool) -> PublicTextStyle {
        PublicTextStyle(13, .semibold, color: on ? PublicColor.liveGreen : PublicColor.detail)
    }
}

private struct DeckLabList: View {
    let kind: DeckKind
    let data: DeckLabData
    let pace: Double
    let selecting: Bool

    @AppStorage private var layout: CodexListLayout
    @AppStorage private var sort: String
    @State private var group: String
    @State private var agentQuery = AgentSearchQuery()
    @Binding var codexQuery: CodexSearchQuery
    @State private var searching = false
    @State private var starredFirst = true
    @State private var equippedOnly: Bool
    @State private var selected: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(kind: DeckKind, data: DeckLabData, codexQuery: Binding<CodexSearchQuery>, pace: Double, selecting: Bool) {
        self.kind = kind
        self.data = data
        _codexQuery = codexQuery
        self.pace = pace
        self.selecting = selecting
        _layout = AppStorage(wrappedValue: .gallery, kind.scope.layoutKey)
        _sort = AppStorage(wrappedValue: DeckLabMenus.defaultSort(kind), kind.scope.sortKey)
        let preferences = CodexListPreferences()
        _group = State(initialValue: kind.listCategory.flatMap { preferences[groupBy: $0] } ?? DeckLabMenus.defaultGroup(kind))
        _equippedOnly = State(initialValue: kind.listCategory.map { preferences[equippedOnly: $0] } ?? false)
    }

    var body: some View {
        let isCodex = kind.codexCategory != nil
        let options = DeckLabData.Options(sort: sort, group: group, agentTokens: agentQuery.tokens,
                                          codexTokens: codexQuery.tokens, starredFirst: starredFirst,
                                          equippedOnly: equippedOnly, text: isCodex ? codexQuery.text : agentQuery.text)
        let sections = data.sections(kind, options).map(counted)
        let agentCard = kind == .agents ? data.agentSurfaceWithBurnice.suggestions(for: agentQuery).recovery : nil
        let codexCard = isCodex ? data.codexSurface.suggestions(for: codexQuery).recovery : nil
        VStack(spacing: 0) {
            HStack {
                Text("\(sections.reduce(0) { $0 + $1.cards.count }) items").publicText(DeckLabStyle.slot)
                Spacer()
                ViewSortMenu(layout: $layout) {
                    DeckLabMenus(kind: kind, data: data, sort: $sort, group: $group, agentTokens: agentTokens,
                                 codexTokens: codexTokens, starredFirst: $starredFirst, equippedOnly: $equippedOnly)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            if let agentCard {
                DeckLabRecovery { SearchRecoveryCard(agentCard, query: $agentQuery) }
            } else if let codexCard {
                DeckLabRecovery { SearchRecoveryCard(codexCard, query: $codexQuery) }
            } else {
                DeckView(kind: kind, sections: sections, layout: layout, selected: selected, pace: pace) { card in
                    guard selecting else { return }
                    withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) {
                        if selected.contains(card.id) { selected.remove(card.id) } else { selected.insert(card.id) }
                    }
                }
                .deckReflow(on: DeckLabReflow(sort: sort, group: group, agentTokens: agentQuery.tokens,
                                              codexTokens: codexQuery.tokens, starredFirst: starredFirst,
                                              equippedOnly: equippedOnly),
                            reduceMotion: reduceMotion)
                .sensoryFeedback(PublicHaptics.selection, trigger: selected)
            }
        }
        .onChange(of: selecting) { _, on in if !on { selected = [] } }
        .onChange(of: group) { _, group in
            if let category = kind.listCategory { CodexListPreferences()[groupBy: category] = group }
        }
        .onChange(of: equippedOnly) { _, on in
            if let category = kind.listCategory { CodexListPreferences()[equippedOnly: category] = on }
        }
        .modifier(DeckLabSearch(kind: kind, data: data, agentQuery: $agentQuery, codexQuery: $codexQuery,
                                searching: $searching))
    }

    private var agentTokens: Binding<[AgentSearchToken]> {
        Binding { agentQuery.tokens } set: { agentQuery.setTokens($0) }
    }

    private var codexTokens: Binding<[CodexSearchToken]> {
        Binding { codexQuery.tokens } set: { codexQuery.setTokens($0) }
    }

    private func counted(_ section: DeckSection) -> DeckSection {
        guard !selected.isEmpty else { return section }
        let picked = section.cards.filter { selected.contains($0.id) }.count
        return DeckSection(id: section.id, title: section.title, count: "\(picked) of \(section.cards.count)",
                           icon: section.icon, cards: section.cards)
    }
}

private struct DeckLabSearch: ViewModifier {
    let kind: DeckKind
    let data: DeckLabData
    @Binding var agentQuery: AgentSearchQuery
    @Binding var codexQuery: CodexSearchQuery
    @Binding var searching: Bool

    func body(content: Content) -> some View {
        if kind == .agents {
            content.stationSearch($agentQuery, in: data.agentSurfaceWithBurnice, isPresented: $searching)
        } else if kind.codexCategory != nil {
            content.stationSearch($codexQuery, in: data.codexSurface, isPresented: $searching)
        } else {
            content
        }
    }
}

private struct DeckLabRecovery<Card: View>: View {
    @ViewBuilder let card: Card

    var body: some View {
        ScrollView {
            card.padding(.horizontal, PublicMetric.gutter).padding(.top, 12)
        }
        .scrollIndicators(.hidden)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

extension DeckKind {
    var listCategory: CodexListScope.Category? {
        if case .codex(let category) = scope { category } else { nil }
    }

    var codexCategory: CodexSearchCategory? {
        switch self {
        case .agents, .bangboos: nil
        case .bosses: .bosses
        case .wEngines: .wEngines
        case .driveDiscs: .driveDiscs
        case .codexBangboos: .bangboos
        case .codexAgents: .agents
        }
    }
}

private struct DeckLabReflow: Equatable {
    let sort: String
    let group: String
    let agentTokens: [AgentSearchToken]
    let codexTokens: [CodexSearchToken]
    let starredFirst: Bool
    let equippedOnly: Bool
}

private struct DeckLabMenus: View {
    let kind: DeckKind
    let data: DeckLabData
    @Binding var sort: String
    @Binding var group: String
    @Binding var agentTokens: [AgentSearchToken]
    @Binding var codexTokens: [CodexSearchToken]
    @Binding var starredFirst: Bool
    @Binding var equippedOnly: Bool

    static func defaultSort(_ kind: DeckKind) -> String {
        switch kind {
        case .agents, .bangboos: "level"
        case .bosses: "cycle"
        case .wEngines, .codexBangboos: "rank"
        case .driveDiscs: "domain"
        case .codexAgents: "name"
        }
    }

    static func defaultGroup(_ kind: DeckKind) -> String {
        switch kind {
        case .bosses: "cycle"
        case .wEngines: "specialty"
        default: ""
        }
    }

    var body: some View {
        switch kind {
        case .agents:
            DeckChoiceSection(title: "Sort by", options: [("level", "Level"), ("grade", "Build grade"),
                                                          ("changed", "Recently changed")], selection: $sort)
            Section {
                DeckTokenMenu(title: "Attribute", options: AgentsStyle.attributes.map(AgentSearchToken.attribute),
                              tokens: $agentTokens)
                DeckTokenMenu(title: "Specialty", options: CodexStyle.filterSpecialties.map(AgentSearchToken.specialty),
                              tokens: $agentTokens)
                DeckTokenMenu(title: "Rank", options: [.rank(.s), .rank(.a)], tokens: $agentTokens)
            }
            Section {
                Toggle("Starred first", isOn: $starredFirst)
                Toggle("Built only", isOn: Binding { agentTokens.contains(.built) } set: { on in
                    agentTokens.removeAll { $0 == .built }
                    if on { agentTokens.append(.built) }
                })
            }
            DeckClearFilters(tokens: $agentTokens)
        case .bangboos:
            DeckChoiceSection(title: "Sort by", options: [("level", "Level"), ("name", "Name")], selection: $sort)
            Section {
                DeckTokenMenu(title: "Attribute", options: AgentsStyle.attributes.map(AgentSearchToken.attribute),
                              tokens: $agentTokens)
            }
            DeckClearFilters(tokens: $agentTokens)
        case .bosses:
            DeckChoiceSection(title: "Sort by",
                              options: [("cycle", "Cycle order"), ("name", "Name")] + (data.hasHP ? [("hp", "Most HP")] : []),
                              selection: $sort)
            DeckChoiceSection(title: "Group by", options: [("cycle", "This cycle first"), ("tier", "Tier")],
                              selection: $group)
            Section {
                DeckTokenMenu(title: "Weakness", options: AgentsStyle.attributes.map(CodexSearchToken.weakness),
                              tokens: $codexTokens, name: CodexSearchSurface.shortTitle)
                DeckTokenMenu(title: "Resists", options: AgentsStyle.attributes.map(CodexSearchToken.resists),
                              tokens: $codexTokens, name: CodexSearchSurface.shortTitle)
            }
            DeckClearFilters(tokens: $codexTokens)
        case .wEngines:
            DeckChoiceSection(title: "Sort by",
                              options: [("rank", "Rank"), ("name", "Name")] + (data.hasBaseATK ? [("baseATK", "Base ATK")] : []),
                              selection: $sort)
            DeckChoiceSection(title: "Group by", options: [("specialty", "Specialty"), ("rank", "Rank"), ("none", "None")],
                              selection: $group)
            Section {
                DeckTokenMenu(title: "Rank", options: [.rank(.s), .rank(.a), .rank(.b)], tokens: $codexTokens)
                DeckTokenMenu(title: "Specialty", options: CodexStyle.filterSpecialties.map(CodexSearchToken.specialty),
                              tokens: $codexTokens)
            }
            Section { Toggle("Equipped only", isOn: $equippedOnly) }
            DeckClearFilters(tokens: $codexTokens)
        case .driveDiscs:
            DeckChoiceSection(title: "Sort by", options: [("name", "Name"), ("domain", "Domain")], selection: $sort)
            Section {
                DeckTokenMenu(title: "Domain", options: data.domains.map(CodexSearchToken.domain), tokens: $codexTokens)
            }
            DeckClearFilters(tokens: $codexTokens)
        case .codexBangboos:
            DeckChoiceSection(title: "Sort by", options: [("rank", "Rank"), ("name", "Name")], selection: $sort)
            Section {
                DeckTokenMenu(title: "Attribute", options: AgentsStyle.attributes.map(CodexSearchToken.attribute),
                              tokens: $codexTokens)
                DeckTokenMenu(title: "Faction", options: data.factions.map(CodexSearchToken.faction), tokens: $codexTokens)
            }
            DeckClearFilters(tokens: $codexTokens)
        case .codexAgents:
            DeckChoiceSection(title: "Sort by", options: [("name", "Name"), ("rank", "Rank")], selection: $sort)
            Section {
                DeckTokenMenu(title: "Specialty", options: CodexStyle.filterSpecialties.map(CodexSearchToken.specialty),
                              tokens: $codexTokens)
                DeckTokenMenu(title: "Attribute", options: AgentsStyle.attributes.map(CodexSearchToken.attribute),
                              tokens: $codexTokens)
                DeckTokenMenu(title: "Rank", options: [.rank(.s), .rank(.a)], tokens: $codexTokens)
            }
            DeckClearFilters(tokens: $codexTokens)
        }
    }
}

public extension View {
    /// Covers the app with the deck lab when launched with `-deckLab <page>`, or with `deckLab` set in its defaults.
    func deckLabLaunch() -> some View {
        overlay {
            if let name = UserDefaults.standard.string(forKey: "deckLab") {
                DeckLab(page: DeckLab.Page(rawValue: name) ?? .agents)
            }
        }
    }
}
#endif
