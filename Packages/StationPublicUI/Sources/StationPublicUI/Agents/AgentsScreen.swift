import StationCore
import StationDesignKit
import SwiftUI

struct AgentsScreen: View {
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @State private var query = AgentsQuery()
    @State private var list = AgentsList.agents
    @State private var face = AgentsHeadFace.levels
    @State private var selection: AgentsSelection?
    @State private var searching = false
    @State private var opened: [String: String] = [:]

    var body: some View {
        let inputs = station.inputs
        let board = station.agentsBoard
        let wordmark = BrushWordmark.Name.agents
        PublicHead(detent: navigation.detentBinding(for: .agents), lip: .unlit,
                   readout: AgentsFormat.readout(board, query: query, list: list, selected: selection?.agents.count,
                                                 linked: inputs.account.isLinked, reading: inputs.agentReads.isReading),
                   title: wordmark.title) {
            BrushWordmark(wordmark)
        } medium: {
            AgentsInstrument(board: board, face: $face, expanded: false)
                .publicHeadReadout(AgentsFormat.headStatus(board, query: query, list: list,
                                                           selected: selection?.agents.count,
                                                           linked: inputs.account.isLinked,
                                                           reading: inputs.agentReads.isReading)
                    .map(PublicHeadReadout.agents))
        } expanded: {
            AgentsInstrument(board: board, face: $face, expanded: true) { present(.discDomains) }
        } content: {
            AgentsRoster(board: board, query: $query, list: $list, selection: $selection, region: inputs.region,
                         linked: inputs.account.isLinked, present: present)
        }
        .searchable(text: $query.text, tokens: tokens, isPresented: $searching,
                    prompt: list == .agents ? "Find an agent" : "Find a Bangboo") { token in
            if let symbol = token.symbol {
                Label(token.title, systemImage: symbol)
            } else {
                Label { Text(token.title) } icon: { token.icon }
            }
        }
        .searchPresentationToolbarBehavior(.avoidHidingContent)
        .task {
            await OfficialIcon.warm(AgentsStyle.attributes.map { CodexArtwork.icon(for: $0) }
                + AgentsStyle.specialties.map { CodexArtwork.icon(for: $0) })
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { AgentsFilterMenu(query: $query, list: list) }
            #if os(iOS)
            if let selection {
                ToolbarItem(placement: .bottomBar) { AgentsCompareTray(agents: selection.agents.compactMap(board.agent)) }
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) {
                    Button { compare(selection) } label: {
                        Text("Compare").publicText(AgentsStyle.selectKey, color: PublicColor.onLit)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(PublicColor.white)
                    .disabled(!selection.canCompare)
                }
            } else {
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
            }
            #endif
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

    private var tokens: Binding<[AgentsToken]> {
        Binding(get: { AgentsToken.tokens(of: query) }, set: { query = AgentsToken.query(query, keeping: $0) })
    }

    private func present(_ route: PublicSheetRoute) {
        navigation.present(route, on: .agents)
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
        query = options.applied(to: query)
        if options.search != nil { searching = true }
        if let select = options.select { selection = AgentsSelection(select) }
    }
}

enum AgentsToken: Hashable, Identifiable {
    case attribute(Attribute)
    case specialty(Specialty)
    case rarity(Rarity)
    case built

    var id: Self { self }

    var title: String {
        switch self {
        case .attribute(let attribute): attribute.rawValue
        case .specialty(let specialty): specialty.rawValue
        case .rarity(let rarity): "\(rarity.rawValue)-rank"
        case .built: "Built"
        }
    }

    /// Official art for attributes and specialties. They never fall back to a symbol.
    var icon: Image? {
        switch self {
        case .attribute(let attribute): OfficialIcon.cachedImage(CodexArtwork.icon(for: attribute))
        case .specialty(let specialty): OfficialIcon.cachedImage(CodexArtwork.icon(for: specialty))
        case .rarity, .built: nil
        }
    }

    var symbol: String? {
        switch self {
        case .attribute, .specialty: nil
        case .rarity: "star.fill"
        case .built: "circle.hexagongrid.fill"
        }
    }

    static func tokens(of query: AgentsQuery) -> [AgentsToken] {
        AgentsStyle.attributes.filter(query.attributes.contains).map(AgentsToken.attribute)
            + query.attributes.subtracting(AgentsStyle.attributes).sorted { $0.rawValue < $1.rawValue }.map(AgentsToken.attribute)
            + AgentsStyle.specialties.filter(query.specialties.contains).map(AgentsToken.specialty)
            + Rarity.allCases.reversed().filter(query.rarities.contains).map(AgentsToken.rarity)
            + (query.builtOnly ? [.built] : [])
    }

    static func query(_ query: AgentsQuery, keeping tokens: [AgentsToken]) -> AgentsQuery {
        var query = query
        query.attributes = Set(tokens.compactMap { if case .attribute(let value) = $0 { value } else { nil } })
        query.specialties = Set(tokens.compactMap { if case .specialty(let value) = $0 { value } else { nil } })
        query.rarities = Set(tokens.compactMap { if case .rarity(let value) = $0 { value } else { nil } })
        query.builtOnly = tokens.contains(.built)
        return query
    }
}

struct AgentsFilterMenu: View {
    @Binding var query: AgentsQuery
    let list: AgentsList
    @State private var sortTouches = 0

    var body: some View {
        Menu {
            Section("Sort") {
                Toggle("Level", isOn: sort(.level))
                Toggle("Build grade", isOn: sort(.grade))
                Toggle("Recently changed", isOn: sort(.changed))
            }
            Section {
                Menu {
                    ForEach(AgentsStyle.attributes, id: \.self) { attribute in
                        Toggle(isOn: member(attribute, in: \.attributes)) {
                            Label { Text(attribute.rawValue) } icon: {
                                OfficialIcon.cachedImage(CodexArtwork.icon(for: attribute))
                            }
                        }
                    }
                } label: {
                    Text("Attribute")
                    Text(AgentsFormat.picked(AgentsStyle.attributes.filter(query.attributes.contains).map(\.rawValue)))
                }
                Menu {
                    ForEach(AgentsStyle.specialties, id: \.self) { specialty in
                        Toggle(isOn: member(specialty, in: \.specialties)) {
                            Label { Text(specialty.rawValue) } icon: {
                                OfficialIcon.cachedImage(CodexArtwork.icon(for: specialty))
                            }
                        }
                    }
                } label: {
                    Text("Specialty")
                    Text(AgentsFormat.picked(AgentsStyle.specialties.filter(query.specialties.contains).map(\.rawValue)))
                }
                Menu {
                    ForEach(AgentsFormat.ranks, id: \.self) { rarity in
                        Toggle("\(rarity.rawValue)-rank", isOn: member(rarity, in: \.rarities))
                    }
                } label: {
                    Text("Rank")
                    Text(AgentsFormat.rankSummary(query.rarities))
                }
            }
            Section {
                Toggle("Starred first", isOn: $query.starredFirst)
                Toggle("Built only", isOn: $query.builtOnly)
            }
            if query.isFiltered {
                Button("Clear filters", systemImage: "xmark.circle", role: .destructive) {
                    query = AgentsToken.query(query, keeping: [])
                }
            }
        } label: {
            Label("Sort and filter", systemImage: query.isFiltered ? "line.3.horizontal.decrease.circle.fill"
                                                                   : "line.3.horizontal.decrease")
        }
        .disabled(list == .bangboos)
        .sensoryFeedback(PublicHaptics.selection, trigger: sortTouches)
    }

    private func sort(_ sort: AgentsQuery.Sort) -> Binding<Bool> {
        Binding(get: { query.sort == sort }, set: {
            guard $0 else { return }
            query.sort = sort
            sortTouches += 1
        })
    }

    private func member<Value: Hashable>(_ value: Value, in set: WritableKeyPath<AgentsQuery, Set<Value>>) -> Binding<Bool> {
        Binding(get: { query[keyPath: set].contains(value) }, set: { on in
            if on { query[keyPath: set].insert(value) } else { query[keyPath: set].remove(value) }
        })
    }
}

struct AgentsCompareTray: View {
    let agents: [AgentsBoard.Agent]

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: -8) {
                ForEach(agents) { agent in
                    AgentsPortrait(name: agent.name, art: agent.art, attribute: agent.attribute, radius: 14, depth: .strip)
                        .frame(width: 28, height: 28)
                        .clipShape(Circle())
                        .overlay { Circle().strokeBorder(PublicColor.black, lineWidth: 1.5) }
                }
            }
            Text(agents.isEmpty ? "Pick agents" : agents.map(\.name).formatted(.list(type: .and, width: .narrow)))
                .publicText(AgentsStyle.compareNames, color: agents.isEmpty ? PublicColor.muted : nil)
                .lineLimit(1)
        }
        .fixedSize()
    }
}
