import StationCore
import SwiftUI

protocol StationSearchQuery: Hashable, Sendable {
    associatedtype Token: SearchToken
    var text: String { get set }
    var tokens: [Token] { get }
    mutating func setTokens(_ tokens: [Token])
    mutating func apply(_ action: SearchRecoveryAction<Token>)
}

extension AgentSearchQuery: StationSearchQuery {}
extension CodexSearchQuery: StationSearchQuery {}

protocol StationSearchSurface {
    associatedtype Query: StationSearchQuery
    associatedtype Item: Sendable

    var prompt: String { get }
    var owner: String { get }
    func nouns(_ query: Query) -> SearchNouns
    func clash(_ results: SearchResults<Item, Query.Token>, query: Query) -> (title: String, detail: String)?
    func search(_ query: Query) -> SearchResults<Item, Query.Token>
    func row(_ item: Item, focus: Query.Token?) -> SearchRowFacts
    func title(of token: Query.Token) -> String
    func chipTitle(of token: Query.Token) -> String
    func facet(of token: Query.Token) -> String
    func icon(of token: Query.Token) -> SearchTokenIcon
    func trait(of token: Query.Token) -> String
    func heading(_ tokens: [Query.Token], in query: Query) -> String
}

extension StationSearchSurface {
    func clash(_ results: SearchResults<Item, Query.Token>, query: Query) -> (title: String, detail: String)? { nil }

    func chipTitle(of token: Query.Token) -> String { title(of: token) }

    func heading(_ tokens: [Query.Token], in query: Query) -> String {
        let nouns = nouns(query)
        guard !tokens.isEmpty else { return nouns.plural.prefix(1).uppercased() + nouns.plural.dropFirst() }
        return tokens.map(title(of:)).joined(separator: " · ") + " " + nouns.plural
    }
}

struct SearchNouns: Hashable, Sendable {
    let singular: String
    let plural: String
}

enum SearchTokenIcon: Hashable, Sendable {
    case art(URL?)
    case rank(Rarity)
    case none
}

enum SearchAvatar: Hashable, Sendable {
    case portrait(URL?, tint: Attribute?)
    case tile(URL?, fit: Bool, monogram: String)
}

struct SearchFigure: Hashable, Sendable {
    let icon: URL?
    let value: String
    let isGood: Bool
}

struct SearchRowFacts: Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let avatar: SearchAvatar
    let icons: [URL]
    let detail: String
    var figure: SearchFigure?
    var pronoun: CatalogAgent.Pronoun?
    var sharesID = false
}
