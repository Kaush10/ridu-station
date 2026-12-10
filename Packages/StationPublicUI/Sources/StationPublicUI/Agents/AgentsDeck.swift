import StationCore

/// What a deck card stands for, so a tap or a menu acts on the right thing.
enum AgentsDeckTarget: Hashable {
    case agent(AgentID)
    case kit(AgentID)
    case coming
    case bangboo(Int)

    var agent: AgentID? {
        if case .agent(let id) = self { id } else { nil }
    }
}

/// The Agents page as deck sections: the roster's own order and sections, narrowed by the field's words and tokens.
struct AgentsDeck: Hashable {
    let kind: DeckKind
    let sections: [DeckSection]
    let targets: [String: AgentsDeckTarget]

    var isEmpty: Bool { sections.allSatisfy(\.cards.isEmpty) }

    /// The roster query the field and the view menu add up to.
    static func query(_ search: AgentSearchQuery, sort: String, starredFirst: Bool) -> AgentsQuery {
        var query = AgentsQuery()
        query.text = search.text.trimmingCharacters(in: .whitespacesAndNewlines)
        query.sort = AgentsQuery.Sort(rawValue: sort) ?? .level
        query.starredFirst = starredFirst
        for token in search.tokens {
            switch token {
            case .attribute(let attribute): query.attributes.insert(attribute)
            case .specialty(let specialty): query.specialties.insert(specialty)
            case .rank(let rarity): query.rarities.insert(rarity)
            case .built: query.builtOnly = true
            }
        }
        return query
    }

    /// `opens` words a coming agent's arrival; `selecting` hides Coming, which can't be compared.
    static func agents(_ board: AgentsBoard, query: AgentsQuery, selecting: Bool = false,
                       opens: (AgentsBoard.Coming) -> String? = { _ in nil }) -> AgentsDeck {
        var targets: [String: AgentsDeckTarget] = [:]
        var sections = board.sections(query).map { section in
            let title = AgentsFormat.sectionTitle(section.kind)
            let cards = section.agents.map { agent in
                let card = section.kind == .kits ? DeckCard(kit: agent) : DeckCard(agent: agent)
                targets[card.id] = section.kind == .kits ? .kit(agent.id) : .agent(agent.id)
                return card
            }
            return DeckSection(id: "agents-\(title)", title: title, count: "\(cards.count)",
                               icon: section.kind == .starred ? .star : nil, cards: cards,
                               note: section.kind == .starred ? "Star agents from their build page to pin them here." : nil)
        }
        let coming = selecting ? [] : board.comingShown(query)
        if !coming.isEmpty {
            let cards = coming.map { DeckCard(coming: $0, opens: opens($0)) }
            for card in cards { targets[card.id] = .coming }
            sections.append(DeckSection(id: "agents-coming", title: "Coming", count: "\(cards.count)", icon: nil,
                                        cards: cards))
        }
        return AgentsDeck(kind: .agents, sections: sections, targets: targets)
    }

    /// By level the Bangboos split at 60; by name they read as one list. Words or an attribute narrow them.
    static func bangboos(_ board: AgentsBoard, catalog: [CatalogBangboo], search: AgentSearchQuery,
                         sort: String) -> AgentsDeck {
        let text = search.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let attributes = Set(search.tokens.compactMap { if case .attribute(let a) = $0 { a } else { nil } })
        let known = Dictionary(catalog.compactMap { bangboo in bangboo.id.map { ($0, bangboo) } },
                               uniquingKeysWith: { first, _ in first })
        let groups: [(title: String, bangboos: [AgentsBoard.Bangboo])] = if sort == "name", text.isEmpty {
            [("Bangboos", board.bangboos.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })]
        } else {
            board.bangbooSections(matching: text)
        }
        var targets: [String: AgentsDeckTarget] = [:]
        let sections = groups.compactMap { group -> DeckSection? in
            let shown = group.bangboos.filter { bangboo in
                attributes.isEmpty || known[bangboo.id]?.attribute.map(attributes.contains) == true
            }
            guard !shown.isEmpty else { return nil }
            let cards = shown.map { bangboo in
                let card = DeckCard(bangboo: bangboo, catalog: known[bangboo.id])
                targets[card.id] = .bangboo(bangboo.id)
                return card
            }
            return DeckSection(id: "bangboos-\(group.title)", title: group.title, count: "\(cards.count)", icon: nil,
                               cards: cards)
        }
        return AgentsDeck(kind: .bangboos, sections: sections, targets: targets)
    }
}
