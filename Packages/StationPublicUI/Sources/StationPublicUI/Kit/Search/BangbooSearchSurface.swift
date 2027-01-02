import StationCore
import SwiftUI

struct BangbooSearchSurface: StationSearchSurface {
    @MainActor final class Memo {
        private struct Key: Equatable {
            let board: AgentsBoard
            let catalog: PublicCatalog
            let remoteArt: Bool

            static func == (lhs: Self, rhs: Self) -> Bool {
                guard lhs.remoteArt == rhs.remoteArt, lhs.catalog == rhs.catalog else { return false }
                let sameBangboos = lhs.board.bangboos.count == rhs.board.bangboos.count
                    && (lhs.board.bangboos.isEmpty || lhs.board.bangboos.withUnsafeBufferPointer { l in
                        rhs.board.bangboos.withUnsafeBufferPointer { r in l.baseAddress == r.baseAddress }
                    })
                if sameBangboos { return true }
                return lhs.board == rhs.board
            }
        }

        private var live = StationLiveMemo<Key, BangbooSearchSurface>()

        func value(board: AgentsBoard, catalog: PublicCatalog, remoteArt: Bool) -> BangbooSearchSurface {
            live.value(for: Key(board: board, catalog: catalog, remoteArt: remoteArt)) {
                let owned = board.bangboos.compactMap { catalog.bangboo($0.id) }
                return BangbooSearchSurface(bangboos: owned, remoteArt: remoteArt)
            }
        }
    }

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
}
