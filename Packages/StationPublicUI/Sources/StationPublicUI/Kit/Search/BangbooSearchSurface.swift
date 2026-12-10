import StationCore
import SwiftUI

/// The owned Bangboos, found by name, narrowed by attribute or rank.
struct BangbooSearchSurface: StationSearchSurface {
    let bangboos: [CatalogBangboo]
    var remoteArt = true

    var prompt: String { "Find a Bangboo" }
    var owner: String { "your" }

    func nouns(_ query: AgentSearchQuery) -> SearchNouns { SearchNouns(singular: "Bangboo", plural: "Bangboos") }

    func search(_ query: AgentSearchQuery) -> SearchResults<CatalogBangboo, AgentSearchToken> {
        AgentSearchEngine.searchBangboos(query, in: bangboos)
    }

    func row(_ bangboo: CatalogBangboo, focus: AgentSearchToken?) -> SearchRowFacts {
        SearchRowFacts(id: "bangboo-\(bangboo.id.map(String.init) ?? bangboo.name)", name: bangboo.name,
                       avatar: .portrait(remoteArt ? CodexArtwork.bangbooPortrait(bangboo) ?? bangboo.portrait : nil,
                                         tint: bangboo.attribute),
                       icons: [bangboo.attribute.flatMap { CodexArtwork.icon(for: $0) }].compactMap(\.self),
                       detail: [bangboo.attribute?.rawValue, SearchRowFacts.rankTitle(bangboo.rarity)]
                           .compactMap(\.self).joined(separator: " · "))
    }

    func title(of token: AgentSearchToken) -> String {
        if case let .rank(rank) = token { return SearchRowFacts.rankTitle(rank) }
        return token.label
    }

    func facet(of token: AgentSearchToken) -> String {
        switch token {
        case .attribute: "Attribute"
        case .rank: "Rank"
        case .specialty: "Specialty"
        case .built: "Roster"
        }
    }

    func icon(of token: AgentSearchToken) -> SearchTokenIcon {
        switch token {
        case let .attribute(attribute): .art(CodexArtwork.icon(for: attribute))
        case let .rank(rank): .rank(rank)
        case .specialty, .built: .none
        }
    }

    func trait(of token: AgentSearchToken) -> String { title(of: token) }

    var tokenIcons: [URL?] {
        Set(bangboos.compactMap(\.attribute)).sorted { $0.rawValue < $1.rawValue }.map { CodexArtwork.icon(for: $0) }
    }
}
