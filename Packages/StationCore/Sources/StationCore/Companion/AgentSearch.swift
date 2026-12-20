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
    public static func search(_ query: AgentSearchQuery, in agents: [CatalogAgent], builtAgentIDs: Set<AgentID> = [])
        -> SearchResults<CatalogAgent, AgentSearchToken>
    {
        let documents = agents.map { agent in
            let attribute = AgentSearchToken.attribute(agent.attribute)
            var tokens: [AgentSearchToken] = [attribute, .specialty(agent.specialty)]
            if agent.rarity == .s || agent.rarity == .a { tokens.append(.rank(agent.rarity)) }
            if builtAgentIDs.contains(agent.id) { tokens.append(.built) }
            return SearchDocument(agent, name: agent.name, aliases: [agent.fullName], tokens: tokens,
                                  tokenAliases: [attribute: agent.subAttribute.map { [$0.rawValue] } ?? []])
        }
        return SearchEngine.search(documents, text: query.text, tokens: query.tokens, singular: "agent", plural: "agents",
                                   excludingTextToken: query.tokens.isEmpty ? nil : .built)
    }

    public static func searchBangboos(_ query: AgentSearchQuery, in bangboos: [CatalogBangboo])
        -> SearchResults<CatalogBangboo, AgentSearchToken>
    {
        let documents = bangboos.map { bangboo in
            var tokens: [AgentSearchToken] = []
            if let attribute = bangboo.attribute { tokens.append(.attribute(attribute)) }
            if bangboo.rarity == .s || bangboo.rarity == .a { tokens.append(.rank(bangboo.rarity)) }
            return SearchDocument(bangboo, name: bangboo.name, tokens: tokens)
        }
        return SearchEngine.search(documents, text: query.text, tokens: query.tokens, singular: "Bangboo", plural: "Bangboos")
    }
}
