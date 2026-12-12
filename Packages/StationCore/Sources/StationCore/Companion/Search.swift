import Foundation

public protocol SearchToken: Identifiable, Hashable, Sendable {
    var label: String { get }
}

public enum SearchText {
    public static func matchedPrefixRange(in text: String, query: String) -> Range<String.Index>? {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        return text.range(of: query, options: [.anchored, .caseInsensitive])
    }

    fileprivate enum Match: Int {
        case exact, prefix, substring
    }

    fileprivate static func bestMatch(for query: String, in terms: some Sequence<String>, allowsSubstring: Bool = false) -> Match? {
        var best: Match?
        for term in terms {
            if let prefix = term.range(of: query, options: [.anchored, .caseInsensitive]) {
                if prefix.upperBound == term.endIndex { return .exact }
                best = .prefix
            } else if allowsSubstring, best == nil, term.range(of: query, options: .caseInsensitive) != nil {
                best = .substring
            }
        }
        return best
    }
}

public struct SearchResults<Item: Sendable, Token: SearchToken>: Sendable {
    public let filterSuggestions: [Token]
    public let matches: [Item]
    public let totalCount: Int
    public let recovery: SearchRecovery<Item, Token>?

    public var countLabel: String { "\(matches.count) of \(totalCount)" }
}

public struct SearchRecovery<Item: Sendable, Token: SearchToken>: Sendable {
    public struct Candidate: Sendable {
        public let item: Item
        public let action: SearchRecoveryAction<Token>
    }

    public let title: String
    public let nearMiss: Candidate?
    public let tokenMatch: Candidate?
    public let tokenMatchCount: Int
    public let actions: [SearchRecoveryAction<Token>]
}

public enum SearchRecoveryAction<Token: SearchToken>: Hashable, Sendable {
    case replaceToken(Token, with: Token)
    case removeToken(Token)
    case clearText(String)
    case clearFilters
    case searchAll(Int)
    case searchAllKeepingQuery(Int, query: String)

    public var label: String {
        switch self {
        case let .replaceToken(_, replacement): "Use \(replacement.label)"
        case let .removeToken(token): "Remove \(token.label)"
        case let .clearText(text): "Clear “\(text)”"
        case .clearFilters: "Clear filters"
        case let .searchAll(count): "Search all \(count)"
        case let .searchAllKeepingQuery(count, query): "Search all \(count) for “\(query)”"
        }
    }

    func apply(text: inout String, tokens: inout [Token]) {
        switch self {
        case let .replaceToken(token, replacement):
            guard let index = tokens.firstIndex(of: token) else { return }
            if tokens.contains(replacement) {
                if token != replacement { tokens.remove(at: index) }
            } else {
                tokens[index] = replacement
            }
        case let .removeToken(token):
            tokens.removeAll { $0 == token }
        case .clearText:
            text = ""
        case .searchAllKeepingQuery:
            tokens.removeAll()
        case .clearFilters, .searchAll:
            text = ""
            tokens.removeAll()
        }
    }
}

enum SearchFacet: Int {
    case attribute, specialty, rank, built, weakness, resistance, domain, faction
}

protocol FacetedSearchToken: SearchToken {
    var facet: SearchFacet { get }
}

struct SearchDocument<Item: Sendable, Token: FacetedSearchToken> {
    let item: Item
    let name: String
    let aliases: [String]
    let terms: [Token: [String]]

    init(_ item: Item, name: String, aliases: [String] = [], tokens: [Token], tokenAliases: [Token: [String]] = [:]) {
        self.item = item
        self.name = name
        self.aliases = aliases
        terms = Dictionary(tokens.map { ($0, [$0.label] + (tokenAliases[$0] ?? [])) }, uniquingKeysWith: { first, _ in first })
    }

    fileprivate func textRank(for query: String, excluding token: Token?) -> (quality: Int, field: Int)? {
        if query.isEmpty { return (0, 0) }
        let nameMatch = SearchText.bestMatch(for: query, in: [name] + aliases, allowsSubstring: true)
        return [nameMatch.map { ($0.rawValue, 0) }, tokenRank(for: query, excluding: token).map { ($0, 1) }]
            .compactMap { $0 }.min(by: <)
    }

    fileprivate func tokenRank(for query: String, excluding token: Token?) -> Int? {
        let searchableTerms = terms.lazy.filter { $0.key != token }.map(\.value).joined()
        return SearchText.bestMatch(for: query, in: searchableTerms)?.rawValue
    }
}

enum SearchEngine {
    static func search<Item, Token>(_ documents: [SearchDocument<Item, Token>], text: String, tokens: [Token],
                                    singular: String, plural: String, excludingTextToken: Token? = nil,
                                    preferTokenMatchesIn context: ((Item) -> Bool)? = nil) -> SearchResults<Item, Token> {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let ranked = documents.map { document in
            (document: document, rank: document.textRank(for: query, excluding: excludingTextToken),
             missing: tokens.filter { document.terms[$0] == nil })
        }.sorted { lhs, rhs in
            let left = lhs.rank ?? (Int.max, 0)
            let right = rhs.rank ?? (Int.max, 0)
            return (left.quality, left.field, lhs.document.name.lowercased(), lhs.document.name)
                < (right.quality, right.field, rhs.document.name.lowercased(), rhs.document.name)
        }
        let tokenMatches = ranked.filter { $0.missing.isEmpty }
        let textMatches = tokenMatches.filter { $0.rank != nil }
        let matchRows = context.map { includes in
            let hasNamePrefix = textMatches.contains {
                $0.rank?.field == 0 && $0.rank?.quality != SearchText.Match.substring.rawValue
            }
            guard !query.isEmpty, !hasNamePrefix else { return textMatches }
            let contextualMatches = textMatches.filter {
                includes($0.document.item) && $0.document.tokenRank(for: query, excluding: excludingTextToken) != nil
            }
            return contextualMatches.isEmpty ? textMatches : contextualMatches
        } ?? textMatches
        let matches = matchRows.map(\.document.item)
        let suggestions = filterSuggestions(query, in: tokenMatches.map(\.document), excluding: tokens)

        var recovery: SearchRecovery<Item, Token>?
        if matches.isEmpty, !query.isEmpty || !tokens.isEmpty {
            let heading = (["No"] + tokens.map(\.label) + [query.isEmpty ? plural : singular]).joined(separator: " ")
            let title = query.isEmpty ? heading : "\(heading) named “\(query)”"
            let nearMiss = ranked.first { $0.rank != nil && $0.missing.count == 1 }.map {
                SearchRecovery<Item, Token>.Candidate(item: $0.document.item,
                                                      action: repair($0.missing[0], using: $0.document))
            }
            let tokenMatch = tokens.isEmpty ? nil : tokenMatches.first { $0.rank == nil }.map {
                SearchRecovery<Item, Token>.Candidate(item: $0.document.item, action: .clearText(query))
            }
            let actions: [SearchRecoveryAction<Token>]
            if tokens.isEmpty {
                actions = [.searchAll(documents.count)]
            } else if query.isEmpty {
                actions = [.clearFilters]
            } else {
                actions = [.clearFilters, .searchAllKeepingQuery(documents.count, query: query)]
            }
            recovery = SearchRecovery(title: title, nearMiss: nearMiss, tokenMatch: tokenMatch,
                                      tokenMatchCount: tokenMatches.count, actions: actions)
        }

        return SearchResults(filterSuggestions: suggestions, matches: matches, totalCount: documents.count, recovery: recovery)
    }

    private static func filterSuggestions<Item, Token>(_ query: String, in documents: [SearchDocument<Item, Token>],
                                                       excluding active: [Token]) -> [Token] {
        guard !query.isEmpty else { return [] }
        var ranks: [Token: Int] = [:]
        for document in documents {
            for (token, terms) in document.terms where !active.contains(token) {
                if let match = SearchText.bestMatch(for: query, in: terms) {
                    ranks[token] = min(ranks[token] ?? match.rawValue, match.rawValue)
                }
            }
        }
        return ranks.sorted { lhs, rhs in
            (lhs.value, lhs.key.facet.rawValue, lhs.key.label) < (rhs.value, rhs.key.facet.rawValue, rhs.key.label)
        }.map(\.key)
    }

    private static func repair<Item, Token>(_ token: Token, using document: SearchDocument<Item, Token>)
        -> SearchRecoveryAction<Token>
    {
        let replacement = document.terms.keys.filter { $0.facet == token.facet }.min { $0.label < $1.label }
        return replacement.map { .replaceToken(token, with: $0) } ?? .removeToken(token)
    }
}

extension Sequence where Element: Hashable {
    func uniqueSearchValues() -> [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
