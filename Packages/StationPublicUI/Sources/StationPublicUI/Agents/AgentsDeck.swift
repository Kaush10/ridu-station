import Foundation
import StationCore

/// What a deck card stands for, so a tap or a menu acts on the right thing.
enum AgentsDeckTarget: Hashable {
    case agent(AgentID)
    case kit(AgentID)
    case coming
    case bangboo(Int)
    /// A catalog agent the roster doesn't hold, by the name its kit sheet looks up.
    case codexAgent(name: String)

    var agent: AgentID? {
        if case .agent(let id) = self { id } else { nil }
    }
}

/// The Agents page as deck sections: the roster's own order and sections, narrowed by the field's words and tokens.
struct AgentsDeck: Hashable {
    /// 02.4: the filters on the left, what of the roster they leave on the right.
    struct Summary: Hashable {
        let filters: String
        let count: String
    }

    /// 02.4 / 02.5: why the Codex answers a roster miss. Gallery puts a title over it, Ledger words the tap for a row.
    struct CodexNote: Hashable {
        let title: String
        let gallery: String
        let ledger: String
    }

    let kind: DeckKind
    let sections: [DeckSection]
    let targets: [String: AgentsDeckTarget]
    var summary: Summary?
    var codexNote: CodexNote?

    var isEmpty: Bool { sections.allSatisfy(\.cards.isEmpty) }

    static let codexSectionID = "agents-codex"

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

    /// `opens` words a coming agent's arrival; `selecting` hides Coming, which can't be compared. A search that leaves
    /// none of the roster answers from `catalog` instead: the released agents it matches, under "In the Codex".
    static func agents(_ board: AgentsBoard, query: AgentsQuery, selecting: Bool = false, catalog: PublicCatalog? = nil,
                       remoteArt: Bool = false, opens: (AgentsBoard.Coming) -> String? = { _ in nil }) -> AgentsDeck {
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
        var deck = AgentsDeck(kind: .agents, sections: sections, targets: targets)
        guard board.source != .none, !query.text.isEmpty || query.isFiltered else { return deck }
        let owned = sections.reduce(0) { $0 + $1.cards.count }
        let named = query.text.isEmpty ? "" : " · “\(query.text)”"
        deck.summary = Summary(filters: filterWords(query).joined(separator: " · "),
                               count: "\(owned) of \(board.searchable) yours\(named)")
        if owned == 0, let catalog, var codex = codex(board, query: query, catalog: catalog, remoteArt: remoteArt) {
            codex.summary = deck.summary
            return codex
        }
        return deck
    }

    /// The words a query's tokens add up to, in the field's order: "Fire", "Anomaly", "S-rank", "Built".
    static func filterWords(_ query: AgentsQuery) -> [String] {
        AgentsStyle.attributes.filter(query.attributes.contains).map(\.rawValue)
            + query.attributes.subtracting(AgentsStyle.attributes).map(\.rawValue).sorted()
            + AgentsStyle.specialties.filter(query.specialties.contains).map(\.rawValue)
            + query.specialties.subtracting(AgentsStyle.specialties).map(\.rawValue).sorted()
            + Rarity.allCases.reversed().filter(query.rarities.contains).map { "\($0.rawValue)-rank" }
            + (query.builtOnly ? ["Built"] : [])
    }

    /// Released agents the roster doesn't hold that the query admits. "Built" can only mean the roster, so it has none.
    private static func codex(_ board: AgentsBoard, query: AgentsQuery, catalog: PublicCatalog,
                              remoteArt: Bool) -> AgentsDeck? {
        guard !query.builtOnly else { return nil }
        let owned = Set(board.agents.map(\.id))
        let coming = Set(board.coming.map(\.name))
        let matches = catalog.codexAgents.released
            .filter { agent in
                !owned.contains(agent.id) && !coming.contains(agent.name)
                    && (query.text.isEmpty || agent.name.localizedStandardContains(query.text)
                        || agent.fullName.localizedStandardContains(query.text))
                    && (query.attributes.isEmpty || query.attributes.contains(agent.attribute))
                    && (query.specialties.isEmpty || query.specialties.contains(agent.specialty))
                    && (query.rarities.isEmpty || query.rarities.contains(agent.rarity))
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        guard !matches.isEmpty else { return nil }
        var targets: [String: AgentsDeckTarget] = [:]
        let cards = matches.map { agent in
            let row = CodexBoard.AgentRow(id: agent.id, name: agent.name, referenceName: agent.fullName,
                                          attribute: agent.attribute, specialty: agent.specialty, faction: agent.faction,
                                          art: remoteArt ? agent.circleIcon : nil)
            let card = DeckCard(codexAgent: row, rarity: agent.rarity, portrait: remoteArt ? agent.portrait : nil,
                                face: remoteArt ? catalog.artFace(for: agent.id) : nil, owned: nil)
            targets[card.id] = .codexAgent(name: row.referenceName)
            return card
        }
        let section = DeckSection(id: codexSectionID, title: "In the Codex", count: "\(cards.count)", icon: nil,
                                  cards: cards)
        return AgentsDeck(kind: .codexAgents, sections: [section], targets: targets,
                          codexNote: codexNote(board, query: query, matches: matches.map(\.name)))
    }

    private static func codexNote(_ board: AgentsBoard, query: AgentsQuery, matches: [String]) -> CodexNote {
        let words = filterWords(query)
        let miss = switch words.count {
        case 0: "“\(query.text)”"
        case 1, 2: words.joined(separator: " and ")
        default: words.dropLast().joined(separator: ", ") + " and " + words[words.count - 1]
        }
        let verb = words.isEmpty ? "matches" : "is"
        let none = board.searchable == 1
            ? "Your one agent \(words.isEmpty ? "doesn’t match" : "isn’t") \(miss)."
            : "None of your \(board.searchable) agents \(verb) \(miss)."
        let gallery: String, ledger: String
        if matches.count == 1 {
            gallery = "\(matches[0]) is, in the Codex: tap for the kit."
            ledger = "\(matches[0]) is in the Codex: tap the row for the kit."
        } else {
            gallery = "\(matches.count) are, in the Codex: tap one for its kit."
            ledger = "\(matches.count) are in the Codex: tap a row for its kit."
        }
        return CodexNote(title: "Not in your roster", gallery: "\(none) \(gallery)", ledger: "\(none) \(ledger)")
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
