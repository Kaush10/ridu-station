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

    /// Lowercased UTF-8 bytes when `text` is pure ASCII; nil when non-ASCII requires Foundation's locale-aware matching.
    fileprivate static func asciiLowercasedBytes(_ text: String) -> [UInt8]? {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(text.utf8.count)
        for byte in text.utf8 {
            if byte >= 0x80 { return nil }
            bytes.append((byte >= 0x41 && byte <= 0x5A) ? (byte &+ 32) : byte)
        }
        return bytes
    }

    fileprivate static func asciiLowercasedString(_ text: String) -> (lower: String, ascii: [UInt8]?) {
        if let bytes = asciiLowercasedBytes(text) {
            return (String(decoding: bytes, as: UTF8.self), bytes)
        }
        return (text.lowercased(), nil)
    }

    @inline(__always)
    fileprivate static func matchASCIIBytes(_ termBytes: [UInt8], queryBytes: [UInt8],
                                            allowsSubstring: Bool, needsSubstring: Bool) -> Match? {
        let tLen = termBytes.count
        let qLen = queryBytes.count
        guard qLen <= tLen else { return nil }
        return termBytes.withUnsafeBufferPointer { tBuf in
            queryBytes.withUnsafeBufferPointer { qBuf in
                guard let tPtr = tBuf.baseAddress, let qPtr = qBuf.baseAddress else { return nil }
                if qLen == 0 || memcmp(tPtr, qPtr, qLen) == 0 {
                    return qLen == tLen ? .exact : .prefix
                }
                guard allowsSubstring && needsSubstring && qLen > 0 else { return nil }
                let q0 = qPtr[0]
                let lastStart = tLen &- qLen
                var start = 1
                while start <= lastStart {
                    if tPtr[start] == q0 {
                        if qLen == 1 || memcmp(tPtr + start + 1, qPtr + 1, qLen - 1) == 0 {
                            return .substring
                        }
                    }
                    start &+= 1
                }
                return nil
            }
        }
    }

    @inline(__always)
    fileprivate static func matchTerm(_ term: SearchTerm, query: String, asciiQuery: [UInt8]?,
                                      allowsSubstring: Bool, needsSubstring: Bool) -> Match? {
        if let qBytes = asciiQuery, let tBytes = term.asciiLower {
            return matchASCIIBytes(tBytes, queryBytes: qBytes, allowsSubstring: allowsSubstring, needsSubstring: needsSubstring)
        }
        if let prefix = term.raw.range(of: query, options: [.anchored, .caseInsensitive]) {
            return prefix.upperBound == term.raw.endIndex ? .exact : .prefix
        }
        if allowsSubstring && needsSubstring && term.raw.range(of: query, options: .caseInsensitive) != nil {
            return .substring
        }
        return nil
    }

    fileprivate static func bestMatch(for query: String, asciiQuery: [UInt8]?,
                                      in terms: [SearchTerm], allowsSubstring: Bool = false) -> Match? {
        var best: Match?
        for term in terms {
            if let match = matchTerm(term, query: query, asciiQuery: asciiQuery,
                                     allowsSubstring: allowsSubstring, needsSubstring: best == nil) {
                if match == .exact { return .exact }
                if match == .prefix { best = .prefix }
                else if best == nil { best = .substring }
            }
        }
        return best
    }

    fileprivate static func trimWhitespace(_ text: String) -> String {
        var isASCII = true
        for byte in text.utf8 where byte >= 0x80 { isASCII = false; break }
        if !isASCII {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let utf8 = text.utf8
        var start = utf8.startIndex
        var end = utf8.endIndex
        while start < end {
            let b = utf8[start]
            if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0B || b == 0x0C {
                start = utf8.index(after: start)
            } else {
                break
            }
        }
        while end > start {
            let prev = utf8.index(before: end)
            let b = utf8[prev]
            if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0B || b == 0x0C {
                end = prev
            } else {
                break
            }
        }
        if start == utf8.startIndex && end == utf8.endIndex { return text }
        return String(text[start..<end])
    }
}

public struct SearchResults<Item: Sendable, Token: SearchToken>: Sendable {
    public let filterSuggestions: [Token]
    public let matches: [Item]
    public let totalCount: Int
    public let recovery: SearchRecovery<Item, Token>?
    /// Document count matching active tokens + each suggested filter token (with empty text).
    public let filterMatchCounts: [Token: Int]
    /// For each item in `matches`, the subset of `filterSuggestions` carried by that document.
    public let matchFilterTokens: [[Token]]
    /// When `tokens` is empty and text is non-empty, exact match count if narrowed to `[filterSuggestions[0]]`.
    public let topFilterTextMatchCount: Int?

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

fileprivate struct SearchTerm: Sendable {
    let raw: String
    let asciiLower: [UInt8]?

    init(_ raw: String) {
        self.raw = raw
        self.asciiLower = SearchText.asciiLowercasedBytes(raw)
    }

    init(raw: String, asciiLower: [UInt8]?) {
        self.raw = raw
        self.asciiLower = asciiLower
    }
}

struct SearchDocument<Item: Sendable, Token: FacetedSearchToken>: Sendable {
    let item: Item
    let name: String
    let lowercasedName: String
    fileprivate let nameTerm: SearchTerm
    fileprivate let aliasTerms: [SearchTerm]
    fileprivate let tokenTerms: [(token: Token, terms: [SearchTerm])]

    init(_ item: Item, name: String, aliases: [String] = [], tokens: [Token], tokenAliases: [Token: [String]] = [:]) {
        self.item = item
        self.name = name
        let (lower, ascii) = SearchText.asciiLowercasedString(name)
        self.lowercasedName = lower
        self.nameTerm = SearchTerm(raw: name, asciiLower: ascii)
        self.aliasTerms = aliases.map(SearchTerm.init)
        var built: [(token: Token, terms: [SearchTerm])] = []
        built.reserveCapacity(tokens.count)
        for token in tokens {
            if built.contains(where: { $0.token == token }) { continue }
            if let extra = tokenAliases[token], !extra.isEmpty {
                var terms: [SearchTerm] = []
                terms.reserveCapacity(1 + extra.count)
                terms.append(SearchTerm(token.label))
                for alias in extra { terms.append(SearchTerm(alias)) }
                built.append((token, terms))
            } else {
                built.append((token, [SearchTerm(token.label)]))
            }
        }
        tokenTerms = built
    }

    @inline(__always)
    func hasToken(_ token: Token) -> Bool {
        tokenTerms.contains { $0.token == token }
    }

    fileprivate func textRank(for query: String, asciiQuery: [UInt8]?, excluding token: Token?) -> (quality: Int, field: Int)? {
        if query.isEmpty { return (0, 0) }
        var nameMatch = SearchText.matchTerm(nameTerm, query: query, asciiQuery: asciiQuery,
                                             allowsSubstring: true, needsSubstring: true)
        if nameMatch != .exact {
            for alias in aliasTerms {
                if let match = SearchText.matchTerm(alias, query: query, asciiQuery: asciiQuery,
                                                    allowsSubstring: true, needsSubstring: nameMatch == nil) {
                    if match == .exact { nameMatch = .exact; break }
                    if match == .prefix { nameMatch = .prefix }
                    else if nameMatch == nil { nameMatch = .substring }
                }
            }
        }
        // If name already has an exact match (quality 0, field 0), token match (field 1) can never beat it.
        if nameMatch == .exact { return (0, 0) }
        let tokRank = tokenRank(for: query, asciiQuery: asciiQuery, excluding: token)
        switch (nameMatch, tokRank) {
        case (let n?, let t?):
            return n.rawValue <= t ? (n.rawValue, 0) : (t, 1)
        case (let n?, nil):
            return (n.rawValue, 0)
        case (nil, let t?):
            return (t, 1)
        case (nil, nil):
            return nil
        }
    }

    fileprivate func tokenRank(for query: String, asciiQuery: [UInt8]?, excluding token: Token?) -> Int? {
        var best: SearchText.Match?
        for entry in tokenTerms where entry.token != token {
            for term in entry.terms {
                if let match = SearchText.matchTerm(term, query: query, asciiQuery: asciiQuery,
                                                    allowsSubstring: false, needsSubstring: false) {
                    if match == .exact { return SearchText.Match.exact.rawValue }
                    best = .prefix
                }
            }
        }
        return best?.rawValue
    }
}

enum SearchEngine {
    private struct RankedIndex {
        let index: Int
        let quality: Int
        let field: Int
    }

    @inline(__always)
    private static func namePrecedes<Item, Token>(_ lhs: SearchDocument<Item, Token>, _ rhs: SearchDocument<Item, Token>,
                                                  lhsIndex: Int, rhsIndex: Int) -> Bool {
        if let lBytes = lhs.nameTerm.asciiLower, let rBytes = rhs.nameTerm.asciiLower {
            let cmp = lBytes.withUnsafeBufferPointer { lb in
                rBytes.withUnsafeBufferPointer { rb -> Int32 in
                    let minLen = min(lb.count, rb.count)
                    if minLen > 0, let lp = lb.baseAddress, let rp = rb.baseAddress {
                        let c = memcmp(lp, rp, minLen)
                        if c != 0 { return c }
                    }
                    return lb.count < rb.count ? -1 : (lb.count > rb.count ? 1 : 0)
                }
            }
            if cmp != 0 { return cmp < 0 }
            if lhs.name != rhs.name {
                return lhs.name.utf8.lexicographicallyPrecedes(rhs.name.utf8)
            }
            return lhsIndex < rhsIndex
        }
        if lhs.lowercasedName != rhs.lowercasedName {
            return lhs.lowercasedName < rhs.lowercasedName
        }
        if lhs.name != rhs.name {
            return lhs.name < rhs.name
        }
        return lhsIndex < rhsIndex
    }

    @inline(__always)
    private static func rankedPrecedes<Item, Token>(_ lhs: RankedIndex, _ rhs: RankedIndex,
                                                    in documents: [SearchDocument<Item, Token>]) -> Bool {
        if lhs.quality != rhs.quality { return lhs.quality < rhs.quality }
        if lhs.field != rhs.field { return lhs.field < rhs.field }
        return namePrecedes(documents[lhs.index], documents[rhs.index], lhsIndex: lhs.index, rhsIndex: rhs.index)
    }

    static func search<Item, Token>(_ documents: [SearchDocument<Item, Token>], text: String, tokens: [Token],
                                    singular: String, plural: String, excludingTextToken: Token? = nil,
                                    narrowedExcludingTextToken: Token? = nil,
                                    preferTokenMatchesIn context: ((Item) -> Bool)? = nil) -> SearchResults<Item, Token> {
        let query = SearchText.trimWhitespace(text)
        let asciiQuery = query.isEmpty ? nil : SearchText.asciiLowercasedBytes(query)
        let hasTokens = !tokens.isEmpty

        var tokenMatchIndices: [Int] = []
        tokenMatchIndices.reserveCapacity(documents.count)
        var textMatches: [RankedIndex] = []
        textMatches.reserveCapacity(query.isEmpty ? documents.count : min(documents.count, 32))

        // Track recovery candidates lazily (single O(N) min-scan, zero sorting of non-matches).
        var bestNearMiss: RankedIndex?
        var bestNearMissToken: Token?
        var bestTokenOnlyIndex: Int?

        for idx in documents.indices {
            let document = documents[idx]
            var missingCount = 0
            var firstMissing: Token?
            if hasTokens {
                for token in tokens where !document.hasToken(token) {
                    if missingCount == 0 { firstMissing = token }
                    missingCount &+= 1
                    if missingCount > 1 { break }
                }
            }
            if missingCount == 0 {
                tokenMatchIndices.append(idx)
                if let rank = document.textRank(for: query, asciiQuery: asciiQuery, excluding: excludingTextToken) {
                    textMatches.append(RankedIndex(index: idx, quality: rank.quality, field: rank.field))
                } else if hasTokens {
                    if let current = bestTokenOnlyIndex {
                        if namePrecedes(document, documents[current], lhsIndex: idx, rhsIndex: current) {
                            bestTokenOnlyIndex = idx
                        }
                    } else {
                        bestTokenOnlyIndex = idx
                    }
                }
            } else if missingCount == 1, !query.isEmpty {
                // Only needed if final matches are empty; compute only when missingCount == 1.
                if let rank = document.textRank(for: query, asciiQuery: asciiQuery, excluding: excludingTextToken) {
                    let candidate = RankedIndex(index: idx, quality: rank.quality, field: rank.field)
                    if let current = bestNearMiss {
                        if rankedPrecedes(candidate, current, in: documents) {
                            bestNearMiss = candidate
                            bestNearMissToken = firstMissing
                        }
                    } else {
                        bestNearMiss = candidate
                        bestNearMissToken = firstMissing
                    }
                }
            } else if missingCount == 1, query.isEmpty {
                let candidate = RankedIndex(index: idx, quality: 0, field: 0)
                if let current = bestNearMiss {
                    if rankedPrecedes(candidate, current, in: documents) {
                        bestNearMiss = candidate
                        bestNearMissToken = firstMissing
                    }
                } else {
                    bestNearMiss = candidate
                    bestNearMissToken = firstMissing
                }
            }
        }

        textMatches.sort { rankedPrecedes($0, $1, in: documents) }

        let matchRows = context.map { includes in
            let hasNamePrefix = textMatches.contains {
                $0.field == 0 && $0.quality != SearchText.Match.substring.rawValue
            }
            guard !query.isEmpty, !hasNamePrefix else { return textMatches }
            let contextualMatches = textMatches.filter { row in
                let doc = documents[row.index]
                return includes(doc.item)
                    && doc.tokenRank(for: query, asciiQuery: asciiQuery, excluding: excludingTextToken) != nil
            }
            return contextualMatches.isEmpty ? textMatches : contextualMatches
        } ?? textMatches
        let matches = matchRows.map { documents[$0.index].item }
        let suggestions: [Token]
        let filterMatchCounts: [Token: Int]
        if query.isEmpty {
            suggestions = []
            filterMatchCounts = [:]
        } else {
            let suggestionData = filterSuggestionsWithCounts(query, asciiQuery: asciiQuery, documents: documents,
                                                             indices: tokenMatchIndices, excluding: tokens)
            suggestions = suggestionData.suggestions
            filterMatchCounts = suggestionData.counts
        }

        let matchFilterTokens: [[Token]]
        if suggestions.isEmpty || matchRows.isEmpty {
            matchFilterTokens = []
        } else {
            let suggestionSet = Set(suggestions)
            matchFilterTokens = matchRows.map { row in
                var found: [Token] = []
                for entry in documents[row.index].tokenTerms where suggestionSet.contains(entry.token) {
                    found.append(entry.token)
                }
                return found
            }
        }

        let topFilterTextMatchCount: Int?
        if tokens.isEmpty, !query.isEmpty, let top = suggestions.first {
            let effectiveExcluded = narrowedExcludingTextToken ?? excludingTextToken
            var narrowedRows: [RankedIndex] = []
            narrowedRows.reserveCapacity(textMatches.count)
            for row in textMatches {
                let doc = documents[row.index]
                guard doc.hasToken(top) else { continue }
                if effectiveExcluded != excludingTextToken {
                    guard let rank = doc.textRank(for: query, asciiQuery: asciiQuery, excluding: effectiveExcluded) else {
                        continue
                    }
                    narrowedRows.append(RankedIndex(index: row.index, quality: rank.quality, field: rank.field))
                } else {
                    narrowedRows.append(row)
                }
            }
            if let includes = context {
                let hasNamePrefix = narrowedRows.contains {
                    $0.field == 0 && $0.quality != SearchText.Match.substring.rawValue
                }
                if !hasNamePrefix {
                    let contextualCount = narrowedRows.count { row in
                        let doc = documents[row.index]
                        return includes(doc.item)
                            && doc.tokenRank(for: query, asciiQuery: asciiQuery, excluding: effectiveExcluded) != nil
                    }
                    topFilterTextMatchCount = contextualCount > 0 ? contextualCount : narrowedRows.count
                } else {
                    topFilterTextMatchCount = narrowedRows.count
                }
            } else {
                topFilterTextMatchCount = narrowedRows.count
            }
        } else {
            topFilterTextMatchCount = nil
        }

        var recovery: SearchRecovery<Item, Token>?
        if matches.isEmpty, !query.isEmpty || hasTokens {
            let heading = (["No"] + tokens.map(\.label) + [query.isEmpty ? plural : singular]).joined(separator: " ")
            let title = query.isEmpty ? heading : "\(heading) named “\(query)”"
            let nearMiss = bestNearMiss.flatMap { row in
                bestNearMissToken.map { missing in
                    let doc = documents[row.index]
                    return SearchRecovery<Item, Token>.Candidate(item: doc.item, action: repair(missing, using: doc))
                }
            }
            let tokenMatch = tokens.isEmpty ? nil : bestTokenOnlyIndex.map { idx in
                SearchRecovery<Item, Token>.Candidate(item: documents[idx].item, action: .clearText(query))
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
                                      tokenMatchCount: tokenMatchIndices.count, actions: actions)
        }

        return SearchResults(filterSuggestions: suggestions, matches: matches, totalCount: documents.count,
                             recovery: recovery, filterMatchCounts: filterMatchCounts,
                             matchFilterTokens: matchFilterTokens, topFilterTextMatchCount: topFilterTextMatchCount)
    }

    private static func filterSuggestionsWithCounts<Item, Token>(
        _ query: String,
        asciiQuery: [UInt8]?,
        documents: [SearchDocument<Item, Token>],
        indices: [Int],
        excluding active: [Token]
    ) -> (suggestions: [Token], counts: [Token: Int]) {
        var ranks: [Token: Int] = [:]
        for idx in indices {
            for (token, terms) in documents[idx].tokenTerms where !active.contains(token) {
                if let match = SearchText.bestMatch(for: query, asciiQuery: asciiQuery, in: terms) {
                    let raw = match.rawValue
                    if let existing = ranks[token] {
                        if raw < existing { ranks[token] = raw }
                    } else {
                        ranks[token] = raw
                    }
                }
            }
        }
        var counts: [Token: Int] = [:]
        if !ranks.isEmpty {
            counts.reserveCapacity(ranks.count)
            for idx in indices {
                for (token, _) in documents[idx].tokenTerms where ranks[token] != nil {
                    counts[token, default: 0] &+= 1
                }
            }
        }
        let sorted = ranks.sorted { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value < rhs.value }
            if lhs.key.facet.rawValue != rhs.key.facet.rawValue { return lhs.key.facet.rawValue < rhs.key.facet.rawValue }
            return lhs.key.label < rhs.key.label
        }.map(\.key)
        return (sorted, counts)
    }

    private static func repair<Item, Token>(_ token: Token, using document: SearchDocument<Item, Token>)
        -> SearchRecoveryAction<Token>
    {
        var replacement: Token?
        for entry in document.tokenTerms where entry.token.facet == token.facet {
            if let current = replacement {
                if entry.token.label < current.label { replacement = entry.token }
            } else {
                replacement = entry.token
            }
        }
        return replacement.map { .replaceToken(token, with: $0) } ?? .removeToken(token)
    }
}

extension Sequence where Element: Hashable {
    func uniqueSearchValues() -> [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
