import StationCore
import SwiftUI

struct AgentSearchSurface: StationSearchSurface {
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

    var tokenIcons: [URL?] {
        Set(agents.map(\.attribute)).sorted { $0.rawValue < $1.rawValue }.map { CodexArtwork.icon(for: $0) }
            + Set(agents.map(\.specialty)).sorted { $0.rawValue < $1.rawValue }.map { CodexArtwork.icon(for: $0) }
    }
}

extension SearchRowFacts {
    static func agent(_ agent: CatalogAgent, remoteArt: Bool) -> SearchRowFacts {
        SearchRowFacts(id: "agent-\(agent.id.rawValue)", name: agent.name,
                       avatar: .portrait(remoteArt ? agent.circleIcon : nil, tint: agent.attribute),
                       icons: [CodexArtwork.icon(for: agent.attribute, subAttribute: agent.subAttribute),
                               CodexArtwork.icon(for: agent.specialty)].compactMap(\.self),
                       detail: "\(agent.attribute.rawValue) · \(agent.specialty.rawValue)")
    }

    static func rankTitle(_ rank: Rarity) -> String { "\(rank.rawValue)-rank" }
}
