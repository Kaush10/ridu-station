import Synchronization

public enum AgentSearchToken: SearchToken, Codable {
    case attribute(Attribute)
    case specialty(Specialty)
    case rank(Rarity)
    case built

    public var id: Self { self }

    public var label: String {
        switch self {
        case let .attribute(attribute): attribute.rawValue
        case let .specialty(specialty): specialty.rawValue
        case let .rank(rank): rank.rawValue
        case .built: "Built"
        }
    }
}

extension AgentSearchToken: FacetedSearchToken {
    var facet: SearchFacet {
        switch self {
        case .attribute: .attribute
        case .specialty: .specialty
        case .rank: .rank
        case .built: .built
        }
    }
}

public struct AgentSearchQuery: Hashable, Sendable {
    public var text: String
    public private(set) var tokens: [AgentSearchToken]

    public init(text: String = "", tokens: [AgentSearchToken] = []) {
        self.text = text
        self.tokens = tokens.uniqueSearchValues()
    }

    public mutating func setTokens(_ tokens: [AgentSearchToken]) {
        self.tokens = tokens.uniqueSearchValues()
    }

    public mutating func apply(_ action: SearchRecoveryAction<AgentSearchToken>) {
        action.apply(text: &text, tokens: &tokens)
    }
}

public enum AgentSearchEngine {
    private struct AgentCacheKey: Hashable, Sendable {
        let agents: [CatalogAgent]
        let builtAgentIDs: Set<AgentID>

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.builtAgentIDs == rhs.builtAgentIDs && sameElements(lhs.agents, rhs.agents)
        }
    }

    @inline(__always)
    private static func sameElements<T: Equatable>(_ lhs: [T], _ rhs: [T]) -> Bool {
        if lhs.count != rhs.count { return false }
        if lhs.isEmpty { return true }
        let sameBuffer = lhs.withUnsafeBufferPointer { l in
            rhs.withUnsafeBufferPointer { r in l.baseAddress == r.baseAddress }
        }
        return sameBuffer || lhs == rhs
    }

    private typealias AgentDocument = SearchDocument<CatalogAgent, AgentSearchToken>
    private typealias BangbooDocument = SearchDocument<CatalogBangboo, AgentSearchToken>

    private static let cacheLimit = 4
    private static let agentDocCache = Mutex<[(key: AgentCacheKey, docs: [AgentDocument])]>([])
    private static let bangbooDocCache = Mutex<[(key: [CatalogBangboo], docs: [BangbooDocument])]>([])

    private static func cachedAgentDocuments(for agents: [CatalogAgent], builtAgentIDs: Set<AgentID>) -> [AgentDocument] {
        let key = AgentCacheKey(agents: agents, builtAgentIDs: builtAgentIDs)
        if let hit = agentDocCache.withLock({ entries -> [AgentDocument]? in
            guard let index = entries.firstIndex(where: { $0.key == key }) else { return nil }
            let entry = entries[index]
            if index != entries.count - 1 {
                entries.remove(at: index)
                entries.append(entry)
            }
            return entry.docs
        }) {
            return hit
        }
        let documents = agents.map { agent in
            let attribute = AgentSearchToken.attribute(agent.attribute)
            var tokens: [AgentSearchToken] = [attribute, .specialty(agent.specialty)]
            if agent.rarity == .s || agent.rarity == .a { tokens.append(.rank(agent.rarity)) }
            if builtAgentIDs.contains(agent.id) { tokens.append(.built) }
            return SearchDocument(agent, name: agent.name, aliases: [agent.fullName], tokens: tokens,
                                  tokenAliases: [attribute: agent.subAttribute.map { [$0.rawValue] } ?? []])
        }
        agentDocCache.withLock { entries in
            if let existing = entries.firstIndex(where: { $0.key == key }) {
                entries.remove(at: existing)
            } else if entries.count >= cacheLimit {
                entries.removeFirst()
            }
            entries.append((key, documents))
        }
        return documents
    }

    private static func cachedBangbooDocuments(for bangboos: [CatalogBangboo]) -> [BangbooDocument] {
        if let hit = bangbooDocCache.withLock({ entries -> [BangbooDocument]? in
            guard let index = entries.firstIndex(where: { sameElements($0.key, bangboos) }) else { return nil }
            let entry = entries[index]
            if index != entries.count - 1 {
                entries.remove(at: index)
                entries.append(entry)
            }
            return entry.docs
        }) {
            return hit
        }
        let documents = bangboos.map { bangboo in
            var tokens: [AgentSearchToken] = []
            if let attribute = bangboo.attribute { tokens.append(.attribute(attribute)) }
            if bangboo.rarity == .s || bangboo.rarity == .a { tokens.append(.rank(bangboo.rarity)) }
            return SearchDocument(bangboo, name: bangboo.name, tokens: tokens)
        }
        bangbooDocCache.withLock { entries in
            if let existing = entries.firstIndex(where: { sameElements($0.key, bangboos) }) {
                entries.remove(at: existing)
            } else if entries.count >= cacheLimit {
                entries.removeFirst()
            }
            entries.append((bangboos, documents))
        }
        return documents
    }

    public static func search(_ query: AgentSearchQuery, in agents: [CatalogAgent], builtAgentIDs: Set<AgentID> = [])
        -> SearchResults<CatalogAgent, AgentSearchToken>
    {
        let documents = cachedAgentDocuments(for: agents, builtAgentIDs: builtAgentIDs)
        return SearchEngine.search(documents, text: query.text, tokens: query.tokens, singular: "agent", plural: "agents",
                                   excludingTextToken: query.tokens.isEmpty ? nil : .built,
                                   narrowedExcludingTextToken: .built)
    }

    public static func searchBangboos(_ query: AgentSearchQuery, in bangboos: [CatalogBangboo])
        -> SearchResults<CatalogBangboo, AgentSearchToken>
    {
        let documents = cachedBangbooDocuments(for: bangboos)
        return SearchEngine.search(documents, text: query.text, tokens: query.tokens, singular: "Bangboo", plural: "Bangboos")
    }
}
