import StationCore
import SwiftUI

struct AgentSearchSurface: StationSearchSurface {
    @MainActor final class Memo {
        private struct Key: Equatable {
            let board: AgentsBoard
            let catalog: PublicCatalog
            let remoteArt: Bool

            static func == (lhs: Self, rhs: Self) -> Bool {
                guard lhs.remoteArt == rhs.remoteArt, lhs.catalog == rhs.catalog else { return false }
                let sameAgents = lhs.board.agents.count == rhs.board.agents.count
                    && (lhs.board.agents.isEmpty || lhs.board.agents.withUnsafeBufferPointer { l in
                        rhs.board.agents.withUnsafeBufferPointer { r in l.baseAddress == r.baseAddress }
                    })
                let sameKits = lhs.board.kits.count == rhs.board.kits.count
                    && (lhs.board.kits.isEmpty || lhs.board.kits.withUnsafeBufferPointer { l in
                        rhs.board.kits.withUnsafeBufferPointer { r in l.baseAddress == r.baseAddress }
                    })
                if sameAgents && sameKits { return true }
                return lhs.board == rhs.board
            }
        }

        private var live = StationLiveMemo<Key, AgentSearchSurface>()

        func value(board: AgentsBoard, catalog: PublicCatalog, remoteArt: Bool) -> AgentSearchSurface {
            live.value(for: Key(board: board, catalog: catalog, remoteArt: remoteArt)) {
                let roster = board.agents.isEmpty ? board.kits : board.agents
                return AgentSearchSurface(
                    agents: roster.compactMap { catalog.agent($0.id) },
                    builtAgentIDs: Set(board.agents.filter(\.isBuilt).map(\.id)),
                    remoteArt: remoteArt
                )
            }
        }
    }

    let agents: [CatalogAgent]
    var builtAgentIDs: Set<AgentID> = []
    var remoteArt = true

    var prompt: String { "Find an agent" }
    var owner: String { "your" }

    func nouns(_ query: AgentSearchQuery) -> SearchNouns { SearchNouns(singular: "agent", plural: "agents") }

    func search(_ query: AgentSearchQuery) -> SearchResults<CatalogAgent, AgentSearchToken> {
        AgentSearchEngine.search(query, in: agents, builtAgentIDs: builtAgentIDs)
    }

    func row(_ agent: CatalogAgent, focus: AgentSearchToken?) -> SearchRowFacts {
        SearchRowFacts.agent(agent, remoteArt: remoteArt)
    }

    func title(of token: AgentSearchToken) -> String {
        if case let .rank(rank) = token { return SearchRowFacts.rankTitle(rank) }
        return token.label
    }

    func facet(of token: AgentSearchToken) -> String {
        switch token {
        case .attribute: "Attribute"
        case .specialty: "Specialty"
        case .rank: "Rank"
        case .built: "Roster"
        }
    }

    func icon(of token: AgentSearchToken) -> SearchTokenIcon {
        switch token {
        case let .attribute(attribute): .art(CodexArtwork.icon(for: attribute))
        case let .specialty(specialty): .art(CodexArtwork.icon(for: specialty))
        case let .rank(rank): .rank(rank)
        case .built: .none
        }
    }

    func trait(of token: AgentSearchToken) -> String {
        token == .built ? "built" : title(of: token)
    }
}

extension SearchRowFacts {
    static func agent(_ agent: CatalogAgent, remoteArt: Bool) -> SearchRowFacts {
        SearchRowFacts(id: "agent-\(agent.id.rawValue)", name: agent.name,
                       avatar: .portrait(remoteArt ? agent.circleIcon : nil, tint: agent.attribute),
                       icons: [CodexArtwork.icon(for: agent.attribute, subAttribute: agent.subAttribute),
                               CodexArtwork.icon(for: agent.specialty)].compactMap(\.self),
                       detail: "\(agent.attribute.rawValue) · \(agent.specialty.rawValue)", pronoun: agent.pronoun)
    }

    static func rankTitle(_ rank: Rarity) -> String { "\(rank.rawValue)-rank" }
}
