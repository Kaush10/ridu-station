#if DEBUG
import StationCore
import StationDesignKit
import SwiftUI

@MainActor
struct DeckLabData {
    let agents: AgentsBoard
    let codex: CodexBoard
    let catalog: PublicCatalog
    let remoteArt: Bool
    private let inputs: PublicInputs

    init(_ station: PublicStation) {
        agents = station.agentsBoard
        codex = station.codexBoard
        inputs = station.inputs
        catalog = inputs.catalog
        remoteArt = inputs.remoteArt
    }

    var agentSurfaceWithBurnice: AgentSearchSurface {
        var roster = agents.agents.compactMap { catalog.agent($0.id) }
        if let burnice = catalog.agent(AgentID(1171)), !roster.contains(where: { $0.id == burnice.id }) {
            roster.append(burnice)
        }
        return AgentSearchSurface(agents: roster, builtAgentIDs: Set(agents.agents.filter(\.isBuilt).map(\.id)),
                                  remoteArt: remoteArt)
    }

    var codexSurface: CodexSearchSurface {
        CodexSearchSurface(engine: CodexSearchEngine(inputs), remoteArt: remoteArt)
    }

    struct Options {
        var sort: String
        var group: String
        var agentTokens: [AgentSearchToken]
        var codexTokens: [CodexSearchToken]
        var starredFirst: Bool
        var equippedOnly: Bool
        var text: String
    }

    func card(bangboo: AgentsBoard.Bangboo) -> DeckCard {
        DeckCard(bangboo: bangboo, catalog: catalog.bangboos.first { $0.id == bangboo.id })
    }

    func card(disc: CodexBoard.DriveDiscRow) -> DeckCard {
        let set = catalog.discSets.first { $0.id == disc.id }
        let face = remoteArt ? set.flatMap { DiscFace.url(for: $0, detail: nil, size: DeckStyle.object) } : nil
        return DeckCard(disc: disc, face: disc.icon ?? face)
    }

    func card(codexAgent row: CodexBoard.AgentRow) -> DeckCard {
        let known = catalog.agent(row.id)
        return DeckCard(codexAgent: row, rarity: known?.rarity, portrait: remoteArt ? known?.portrait : nil,
                        face: remoteArt ? catalog.artFace(for: row.id) : nil, owned: agents.agent(row.id))
    }

    func sections(_ kind: DeckKind, _ options: Options) -> [DeckSection] {
        switch kind {
        case .agents: agentSections(options)
        case .bangboos: bangbooSections(options)
        case .bosses: codexSections(.bosses, options)
        case .wEngines: codexSections(.wEngines, options)
        case .driveDiscs: codexSections(.driveDiscs, options)
        case .codexBangboos: codexSections(.bangboos, options)
        case .codexAgents: codexSections(.agents, options)
        }
    }

    /// The Codex root's own deck for `category`, so the lab draws what the screen draws.
    private func codexSections(_ category: CodexCategory, _ options: Options) -> [DeckSection] {
        let query = CodexSearchQuery(category: category.searchCategory, text: options.text, tokens: options.codexTokens)
        let matches = CodexDeck.matches(query, engine: CodexSearchEngine(inputs), board: codex)
        return CodexDeck.make(codex, query: query, matches: matches,
                              sort: options.sort.isEmpty ? CodexDeck.defaultSort(category) : options.sort,
                              group: options.group.isEmpty ? nil : options.group, equippedOnly: options.equippedOnly,
                              now: inputs.now).sections
    }

    private func agentSections(_ options: Options) -> [DeckSection] {
        let search = AgentSearchQuery(text: options.text, tokens: options.agentTokens)
        return AgentsDeck.agents(agents, query: AgentsDeck.query(search, sort: options.sort,
                                                                 starredFirst: options.starredFirst)).sections
    }

    private func bangbooSections(_ options: Options) -> [DeckSection] {
        AgentsDeck.bangboos(agents, catalog: catalog.bangboos,
                            search: AgentSearchQuery(text: options.text, tokens: options.agentTokens),
                            sort: options.sort).sections
    }

    var hasHP: Bool { codex.bosses.contains { $0.hp != nil } }

    var hasBaseATK: Bool { codex.wEngines.contains { $0.baseATK != nil } }

    var domains: [String] { Array(Set(codex.driveDiscs.map(\.domainName))).sorted() }

    var factions: [String] { Array(Set(codex.bangboos.compactMap(\.faction))).sorted() }
}
#endif
