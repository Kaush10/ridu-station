import StationCore
import SwiftUI

struct SearchSuggestions<Token: SearchToken>: Hashable {
    struct Filter: Hashable, Identifiable {
        let token: Token
        let title: String
        let icon: SearchTokenIcon
        let facet: String
        let count: String

        var id: Token { token }
    }

    struct Match: Hashable, Identifiable {
        let row: SearchRowFacts
        let matched: Range<String.Index>?

        var id: String { row.id }
    }

    struct Matches: Hashable {
        let title: String
        let count: String
        let rows: [Match]
    }

    struct Fix: Hashable, Identifiable {
        let label: String
        let icon: SearchTokenIcon
        let action: SearchRecoveryAction<Token>

        var id: String { label }
    }

    struct Miss: Hashable {
        let match: Match
        let reason: String
        let fix: Fix
    }

    let filters: [Filter]
    let matches: Matches
    let outside: Miss?
    let recovery: SearchRecoveryCardModel<Token>?

    let isEmpty: Bool
}

struct SearchRecoveryCardModel<Token: SearchToken>: Hashable {
    struct FixRow: Hashable, Identifiable {
        let row: SearchRowFacts
        let fix: SearchSuggestions<Token>.Fix

        var id: String { row.id }
    }

    let kicker: String
    let title: String
    let body: String
    let fixes: [FixRow]
    let actions: [SearchSuggestions<Token>.Fix]
}

extension StationSearchSurface {
    func suggestions(for query: Query) -> SearchSuggestions<Query.Token> {
        typealias Model = SearchSuggestions<Query.Token>
        let results = search(query)
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let total = results.totalCount

        let filters = results.filterSuggestions.map { token in
            Model.Filter(token: token, title: chipTitle(of: token), icon: icon(of: token), facet: facet(of: token),
                         count: "\(count(query, text: "", tokens: query.tokens + [token])) of \(total)")
        }
        let focus = query.tokens.first ?? results.filterSuggestions.first
        let rows = results.matches.map { match($0, focus: focus, text: text) }
        let matches = Model.Matches(title: heading(matchesTitled(query, results: results, text: text), in: query),
                                    count: matchCount(rows.count, text: text, tokens: query.tokens),
                                    rows: rows)

        let outside = results.recovery?.nearMiss.map { candidate in
            Model.Miss(match: match(candidate.item, focus: focus, text: text), reason: reason(candidate.action),
                       fix: fix(candidate.action))
        }
        return Model(filters: filters, matches: matches, outside: outside,
                     recovery: results.recovery.map { card($0, query: query, total: total) },
                     isEmpty: text.isEmpty)
    }

    private func matchesTitled(_ query: Query, results: SearchResults<Item, Query.Token>, text: String) -> [Query.Token] {
        guard query.tokens.isEmpty, let top = results.filterSuggestions.first, !results.matches.isEmpty else {
            return query.tokens
        }
        return count(query, text: text, tokens: [top]) == results.matches.count ? [top] : []
    }

    private func matchCount(_ count: Int, text: String, tokens: [Query.Token]) -> String {
        tokens.isEmpty || text.isEmpty ? "\(count)" : "\(count) named \u{201C}\(text)\u{201D}"
    }

    private func count(_ query: Query, text: String, tokens: [Query.Token]) -> Int {
        var narrowed = query
        narrowed.text = text
        narrowed.setTokens(tokens)
        return search(narrowed).matches.count
    }

    private func match(_ item: Item, focus: Query.Token?, text: String) -> SearchSuggestions<Query.Token>.Match {
        let row = row(item, focus: focus)
        return .init(row: row, matched: SearchText.matchedPrefixRange(in: row.name, query: text))
    }

    private func fix(_ action: SearchRecoveryAction<Query.Token>) -> SearchSuggestions<Query.Token>.Fix {
        if case let .replaceToken(_, replacement) = action {
            return .init(label: action.label, icon: icon(of: replacement), action: action)
        }
        return .init(label: action.label, icon: .none, action: action)
    }

    private func reason(_ action: SearchRecoveryAction<Query.Token>) -> String {
        switch action {
        case let .replaceToken(token, replacement): "\(title(of: replacement)), not \(title(of: token))"
        case let .removeToken(token): "Not \(title(of: token))"
        default: action.label
        }
    }

    private func card(_ recovery: SearchRecovery<Item, Query.Token>, query: Query, total: Int)
        -> SearchRecoveryCardModel<Query.Token>
    {
        typealias Card = SearchRecoveryCardModel<Query.Token>
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines: [String] = []
        var fixes: [Card.FixRow] = []
        if let miss = recovery.nearMiss {
            let row = row(miss.item, focus: nil)
            let named = SearchText.matchedPrefixRange(in: row.name, query: text) != nil
            let matches = named ? "matches the name" : "matches \u{201C}\(text)\u{201D}"
            switch miss.action {
            case let .replaceToken(_, replacement): lines.append("\(row.name) \(matches), but is \(trait(of: replacement)).")
            case let .removeToken(token): lines.append("\(row.name) \(matches), but is not \(trait(of: token)).")
            default: break
            }
            fixes.append(.init(row: row, fix: fix(miss.action)))
        }
        if let candidate = recovery.tokenMatch {
            let row = row(candidate.item, focus: nil)
            let nouns = nouns(query)
            let kind = query.tokens.map(title(of:)).joined(separator: " ")
            let kept = count(query, text: "", tokens: query.tokens)
            lines.append(kept == 1 ? "\(row.name) is \(owner) only \(kind) \(nouns.singular)."
                                   : "\(row.name) is one of \(kept) \(kind) \(nouns.plural).")
            fixes.append(.init(row: row, fix: fix(candidate.action)))
        }
        return Card(kicker: "NO MATCH IN \(total)", title: recovery.title, body: lines.joined(separator: " "),
                    fixes: fixes, actions: recovery.actions.map(fix))
    }
}
