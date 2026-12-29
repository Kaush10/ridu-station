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

        struct ID: Hashable {
            let key: String
            let occurrence: Int
        }

        var occurrence = 0
        var id: ID { ID(key: row.id, occurrence: occurrence) }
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

    /// Whether typing has something to suggest over the results. Filters that keep nothing named by the text leave
    /// the results' own recovery to speak, unless a near miss sits outside them.
    var offers: Bool {
        !isEmpty && (!filters.isEmpty || !matches.rows.isEmpty || outside != nil)
    }
}

struct SearchRecoveryCardModel<Token: SearchToken>: Hashable {
    struct FixRow: Hashable, Identifiable {
        let row: SearchRowFacts
        let fix: SearchSuggestions<Token>.Fix

        // The two repairs change a token or clear the text, even when both refer to the same masked boss.
        var id: SearchRecoveryAction<Token> { fix.action }
    }

    let plural: String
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

        var titles: Set<String> = []
        let offered = results.filterSuggestions.filter { titles.insert(chipTitle(of: $0)).inserted }
        let filters = offered.map { token in
            let matchCount = results.filterMatchCounts[token]
                ?? count(query, text: "", tokens: query.tokens + [token])
            return Model.Filter(token: token, title: chipTitle(of: token), icon: icon(of: token), facet: facet(of: token),
                                count: "\(matchCount) of \(total)")
        }
        let focus = query.tokens.first ?? offered.first
        let hidden = results.filterSuggestions.filter { !offered.contains($0) }
        // Masked trials can share a navigation key even when contextual ranking hides the catalog row.
        var occurrences: [String: Int] = [:]
        let candidates = results.matches.map { item in
            var candidate = match(item, focus: focus, text: text)
            if candidate.row.sharesID {
                occurrences[candidate.row.id, default: 0] += 1
                candidate.occurrence = occurrences[candidate.row.id, default: 0]
            }
            return candidate
        }
        let rows: [Model.Match]
        if hidden.isEmpty {
            rows = candidates
        } else if occurrences.isEmpty, results.matchFilterTokens.count == candidates.count {
            let hiddenSet = Set(hidden)
            let offeredSet = Set(offered)
            rows = zip(candidates, results.matchFilterTokens).compactMap { candidate, tokens in
                if tokens.contains(where: hiddenSet.contains), !tokens.contains(where: offeredSet.contains),
                   !candidate.row.name.localizedStandardContains(text) { return nil }
                return candidate
            }
        } else {
            let strays = strays(of: hidden, besides: offered, in: query)
            rows = candidates.filter { !strays.contains($0.row.id) || $0.row.name.localizedStandardContains(text) }
        }
        let titled = matchesTitled(query, top: offered.first, topCount: results.topFilterTextMatchCount,
                                   rows: rows.count, text: text)
        let matches = Model.Matches(title: heading(titled, in: query),
                                    count: matchCount(rows.count, text: text, tokens: query.tokens),
                                    rows: rows)

        let outside = results.recovery?.nearMiss.map { candidate in
            Model.Miss(match: match(candidate.item, focus: focus, text: text), reason: reason(candidate.action),
                       fix: fix(candidate.action))
        }
        return Model(filters: filters, matches: matches, outside: outside,
                     recovery: results.recovery.map { card($0, query: query, total: total, clash: clash(results, query: query)) },
                     isEmpty: text.isEmpty)
    }

    private func matchesTitled(_ query: Query, top: Query.Token?, topCount: Int?, rows: Int, text: String) -> [Query.Token] {
        guard query.tokens.isEmpty, let top, rows > 0 else { return query.tokens }
        let matched = topCount ?? count(query, text: text, tokens: [top])
        return matched == rows ? [top] : []
    }

    /// A filter that reads the same as a better one is not offered, so the rows only it kept are strays.
    /// Bosses typed "ic" offer Ice weakness alone, and a boss that only resists Ice no longer sits under it.
    private func strays(of hidden: [Query.Token], besides offered: [Query.Token], in query: Query) -> Set<String> {
        func ids(_ tokens: [Query.Token]) -> Set<String> {
            Set(tokens.flatMap { narrowed(query, text: "", tokens: query.tokens + [$0]).map { row($0, focus: nil).id } })
        }
        return hidden.isEmpty ? [] : ids(hidden).subtracting(ids(offered))
    }

    private func matchCount(_ count: Int, text: String, tokens: [Query.Token]) -> String {
        tokens.isEmpty || text.isEmpty ? "\(count)" : "\(count) named \u{201C}\(text)\u{201D}"
    }

    private func count(_ query: Query, text: String, tokens: [Query.Token]) -> Int {
        narrowed(query, text: text, tokens: tokens).count
    }

    private func narrowed(_ query: Query, text: String, tokens: [Query.Token]) -> [Item] {
        var narrowed = query
        narrowed.text = text
        narrowed.setTokens(tokens)
        return search(narrowed).matches
    }

    private func match(_ item: Item, focus: Query.Token?, text: String) -> SearchSuggestions<Query.Token>.Match {
        let row = row(item, focus: focus)
        return .init(row: row, matched: SearchText.matchedPrefixRange(in: row.name, query: text))
    }

    private func fix(_ action: SearchRecoveryAction<Query.Token>) -> SearchSuggestions<Query.Token>.Fix {
        if case let .replaceToken(_, replacement) = action {
            return .init(label: "Use \(title(of: replacement))", icon: icon(of: replacement), action: action)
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

    private func card(_ recovery: SearchRecovery<Item, Query.Token>, query: Query, total: Int,
                      clash: (title: String, detail: String)?)
        -> SearchRecoveryCardModel<Query.Token>
    {
        typealias Card = SearchRecoveryCardModel<Query.Token>
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let nouns = nouns(query)
        var lines: [String] = []
        var fixes: [Card.FixRow] = []
        if let miss = recovery.nearMiss {
            let row = row(miss.item, focus: nil)
            let named = SearchText.matchedPrefixRange(in: row.name, query: text) != nil
            let matches = named ? "matches the name" : "matches \u{201C}\(text)\u{201D}"
            switch miss.action {
            case let .replaceToken(_, replacement): lines.append("\(row.name) \(matches), but \(row.being) \(trait(of: replacement)).")
            case let .removeToken(token): lines.append("\(row.name) \(matches), but \(row.being) not \(trait(of: token)).")
            default: break
            }
            fixes.append(.init(row: row, fix: fix(miss.action)))
        }
        if let candidate = recovery.tokenMatch {
            let row = row(candidate.item, focus: nil)
            let kind = query.tokens.map(title(of:)).joined(separator: " ")
            let kept = recovery.tokenMatchCount
            lines.append(kept == 1 ? "\(row.name) is \(owner) only \(kind) \(nouns.singular)."
                                   : "\(row.name) is one of \(kept) \(kind) \(nouns.plural).")
            fixes.append(.init(row: row, fix: fix(candidate.action)))
        }
        if let clash {
            return Card(plural: nouns.plural, kicker: "NO MATCH IN \(total) \(nouns.plural.uppercased())", title: clash.title,
                        body: clash.detail, fixes: fixes, actions: recovery.actions.map(fix))
        }
        return Card(plural: nouns.plural, kicker: "NO MATCH IN \(total)", title: recovery.title, body: lines.joined(separator: " "),
                    fixes: fixes, actions: recovery.actions.map(fix))
    }
}

private extension SearchRowFacts {
    /// "she is" or "they are", and a plain "is" for a row with no pronoun or one this version can't conjugate.
    var being: String {
        switch pronoun {
        case .she: "she is"
        case .he: "he is"
        case .they: "they are"
        default: "is"
        }
    }
}
