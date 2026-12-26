import Foundation
import Synchronization

public enum CodexSearchCategory: CaseIterable, Hashable, Sendable {
    case bosses, wEngines, driveDiscs, bangboos, agents

    fileprivate var nouns: (singular: String, plural: String) {
        switch self {
        case .bosses: ("boss", "bosses")
        case .wEngines: ("W-Engine", "W-Engines")
        case .driveDiscs: ("Drive Disc", "Drive Discs")
        case .bangboos: ("Bangboo", "Bangboos")
        case .agents: ("agent", "agents")
        }
    }
}

public enum CodexSearchToken: SearchToken, Codable {
    case weakness(Attribute)
    case resists(Attribute)
    case rank(Rarity)
    case specialty(Specialty)
    case domain(String)
    case attribute(Attribute)
    case faction(String)

    public var id: Self { self }

    public var label: String {
        switch self {
        case let .weakness(attribute): "\(attribute.rawValue) weakness"
        case let .resists(attribute): "\(attribute.rawValue) resistance"
        case let .rank(rank): rank.rawValue
        case let .specialty(specialty): specialty.rawValue
        case let .domain(domain): domain
        case let .attribute(attribute): attribute.rawValue
        case let .faction(faction): faction
        }
    }

    fileprivate func isAllowed(in category: CodexSearchCategory) -> Bool {
        switch self {
        case .weakness, .resists: category == .bosses
        case .rank, .specialty: category == .wEngines || category == .agents
        case .domain: category == .driveDiscs
        case .attribute: category == .bangboos || category == .agents
        case .faction: category == .bangboos
        }
    }
}

extension CodexSearchToken: FacetedSearchToken {
    var facet: SearchFacet {
        switch self {
        case .weakness: .weakness
        case .resists: .resistance
        case .rank: .rank
        case .specialty: .specialty
        case .domain: .domain
        case .attribute: .attribute
        case .faction: .faction
        }
    }
}

public struct CodexSearchQuery: Hashable, Sendable {
    public private(set) var category: CodexSearchCategory
    public var text: String
    public private(set) var tokens: [CodexSearchToken]

    public init(category: CodexSearchCategory, text: String = "", tokens: [CodexSearchToken] = []) {
        self.category = category
        self.text = text
        self.tokens = tokens.filter { $0.isAllowed(in: category) }.uniqueSearchValues()
    }

    public mutating func selectCategory(_ category: CodexSearchCategory) {
        guard self.category != category else { return }
        self.category = category
        tokens.removeAll()
    }

    public mutating func setTokens(_ tokens: [CodexSearchToken]) {
        self.tokens = tokens.filter { $0.isAllowed(in: category) }.uniqueSearchValues()
    }

    public mutating func apply(_ action: SearchRecoveryAction<CodexSearchToken>) {
        if case let .replaceToken(_, replacement) = action, !replacement.isAllowed(in: category) { return }
        action.apply(text: &text, tokens: &tokens)
    }
}

public struct CodexSearchBoss: Hashable, Sendable {
    public let name: String
    public let portraitURL: URL?
    public let weaknesses: [Attribute]
    public let resistances: [Attribute]
    public let phaseOneResistances: [Attribute: Double]
    public let stageLabel: String?
    public let level: Int?
    let aliases: [String]

    public init(name: String, portraitURL: URL?, weaknesses: [Attribute], resistances: [Attribute],
                phaseOneResistances: [Attribute: Double], aliases: [String] = [], stageLabel: String? = nil, level: Int? = nil) {
        self.name = name
        self.portraitURL = portraitURL
        self.weaknesses = weaknesses
        self.resistances = resistances
        self.phaseOneResistances = phaseOneResistances
        self.aliases = aliases
        self.stageLabel = stageLabel
        self.level = level
    }

    public var stageSubtitle: String? {
        guard let stageLabel, let level else { return nil }
        return "\(stageLabel) · Lv \(level)"
    }
}

public enum CodexSearchItem: Hashable, Sendable {
    case boss(CodexSearchBoss)
    case wEngine(CatalogWEngine)
    case driveDisc(DiscSet)
    case bangboo(CatalogBangboo)
    case agent(CatalogAgent)

    public var name: String {
        switch self {
        case let .boss(boss): boss.name
        case let .wEngine(engine): engine.name
        case let .driveDisc(disc): disc.name
        case let .bangboo(bangboo): bangboo.name
        case let .agent(agent): agent.name
        }
    }
}

public struct CodexSearchEngine: Sendable {
    private final class DocumentCache: Sendable {
        let storage = Mutex<[CodexSearchCategory: [Document]]>([:])
    }

    private let catalog: PublicCatalog
    private let bosses: [CodexSearchBoss]
    private let documentCache = DocumentCache()

    public init(catalog: PublicCatalog, bossStages: [DeadlyAssaultStageBrief] = [], bossIntel: [BossIntel] = []) {
        self.catalog = catalog
        bosses = Self.bosses(in: catalog.endgame, stages: bossStages, intel: bossIntel)
    }

    public func search(_ query: CodexSearchQuery) -> SearchResults<CodexSearchItem, CodexSearchToken> {
        let nouns = query.category.nouns
        return SearchEngine.search(cachedDocuments(in: query.category), text: query.text, tokens: query.tokens,
                                   singular: nouns.singular, plural: nouns.plural) { item in
            if case let .boss(boss) = item { return boss.stageLabel != nil }
            return false
        }
    }

    private typealias Document = SearchDocument<CodexSearchItem, CodexSearchToken>

    private func cachedDocuments(in category: CodexSearchCategory) -> [Document] {
        if let cached = documentCache.storage.withLock({ $0[category] }) {
            return cached
        }
        let built = documents(in: category)
        documentCache.storage.withLock { $0[category] = built }
        return built
    }

    private func documents(in category: CodexSearchCategory) -> [Document] {
        switch category {
        case .bosses:
            bosses.map { boss in
                Document(.boss(boss), name: boss.name, aliases: boss.aliases,
                         tokens: boss.weaknesses.map(CodexSearchToken.weakness) + boss.resistances.map(CodexSearchToken.resists),
                         tokenAliases: [.weakness(.ice): ["Frost"], .resists(.ice): ["Frost"]])
            }
        case .wEngines:
            catalog.wEngines.map { engine in
                var tokens: [CodexSearchToken] = [.specialty(engine.specialty)]
                if engine.rarity != .unknown { tokens.append(.rank(engine.rarity)) }
                return Document(.wEngine(engine), name: engine.name, tokens: tokens)
            }
        case .driveDiscs:
            catalog.discSets.map { disc in
                Document(.driveDisc(disc), name: disc.name, tokens: [.domain(disc.routineCleanup.rawValue)])
            }
        case .bangboos:
            catalog.bangboos.map { bangboo in
                var tokens: [CodexSearchToken] = []
                if let attribute = bangboo.attribute { tokens.append(.attribute(attribute)) }
                if let faction = bangboo.faction { tokens.append(.faction(faction)) }
                return Document(.bangboo(bangboo), name: bangboo.name, tokens: tokens)
            }
        case .agents:
            catalog.agents.map { agent in
                let attribute = CodexSearchToken.attribute(agent.attribute)
                var tokens: [CodexSearchToken] = [attribute, .specialty(agent.specialty)]
                if agent.rarity == .s || agent.rarity == .a { tokens.append(.rank(agent.rarity)) }
                return Document(.agent(agent), name: agent.name, aliases: [agent.fullName], tokens: tokens,
                                tokenAliases: [attribute: agent.subAttribute.map { [$0.rawValue] } ?? []])
            }
        }
    }

    private static func bosses(in catalog: CatalogEndgame, stages: [DeadlyAssaultStageBrief], intel: [BossIntel])
        -> [CodexSearchBoss]
    {
        func catalogBoss(named name: String) -> CatalogEndgame.Boss? {
            isMasked(name) ? nil : catalog.boss(named: name)
        }

        let stageNames = stages.filter { !isMasked($0.bossName) }.map { stage in
            (name: catalogBoss(named: stage.bossName)?.name ?? stage.bossName, stage: stage)
        }
        let intelNames = intel.map { detail in
            let boss = isMasked(detail.name) ? nil : catalogBoss(named: detail.name) ?? catalogBoss(named: detail.wikiTitle)
            return (name: boss?.name ?? detail.name, detail: detail)
        }
        let catalogByKey = Dictionary(catalog.bosses.map { (CatalogEndgame.Boss.key($0.name), $0) },
                                      uniquingKeysWith: { first, _ in first })
        let stageByKey = Dictionary(stageNames.map { (CatalogEndgame.Boss.key($0.name), $0.stage) },
                                    uniquingKeysWith: { first, _ in first })
        let intelByKey = Dictionary(intelNames.map { (CatalogEndgame.Boss.key($0.name), $0.detail) },
                                    uniquingKeysWith: { first, _ in first })
        let trialNumbers = DeadlyAssaultStageBrief.trialNumbers(in: stages)

        let names = catalog.bosses.map(\.name) + stageNames.map(\.name) + intelNames.map(\.name)
        var seen: Set<String> = []
        let named = names.compactMap { name -> CodexSearchBoss? in
            let key = CatalogEndgame.Boss.key(name)
            guard seen.insert(key).inserted else { return nil }
            let stage = stageByKey[key]
            return boss(named: name, catalog: catalogByKey[key], stage: stage, intel: intelByKey[key],
                        trialNumber: stage.flatMap { trialNumbers[$0] })
        }
        return named + stages.filter { isMasked($0.bossName) }.map { stage in
            boss(named: stage.bossName, stage: stage, trialNumber: trialNumbers[stage])
        }
    }

    private static func boss(named name: String, catalog: CatalogEndgame.Boss? = nil,
                             stage: DeadlyAssaultStageBrief? = nil, intel: BossIntel? = nil,
                             trialNumber: Int?) -> CodexSearchBoss {
        let weaknesses = [stage?.weaknesses, intel?.weaknesses, catalog?.weaknesses].compactMap { $0 }.first { !$0.isEmpty }
        let resistances = [stage?.resistances, intel?.resistances].compactMap { $0 }.first { !$0.isEmpty }
        let aliases = (catalog?.aliases ?? []) + [catalog?.shortName, intel?.name, intel?.wikiTitle].compactMap { $0 }
        let phaseOne = intel?.phases.first { $0.phase == 1 }
        let stageLabel = stage?.mode == .adversity ? "Adversity" : trialNumber.map { "Trial \($0)" }
        return CodexSearchBoss(name: name, portraitURL: catalog?.portraitURL ?? intel?.portraitURL,
                               weaknesses: weaknesses ?? [], resistances: resistances ?? [],
                               phaseOneResistances: phaseOne?.elementalResistances ?? [:],
                               aliases: isMasked(name) ? [] : aliases.filter { !isMasked($0) },
                               stageLabel: stageLabel, level: stage?.enemyLevel)
    }

    private static func isMasked(_ name: String) -> Bool { name.contains("???") }
}

extension SearchResults where Item == CodexSearchItem, Token == CodexSearchToken {
    /// Give both fixes only when the name and the remaining filters each have a concrete match.
    public func clash(for query: CodexSearchQuery) -> (title: String, detail: String)? {
        guard query.category == .wEngines, query.tokens.count == 2, let recovery,
              case let .wEngine(near)? = recovery.nearMiss?.item,
              case let .wEngine(other)? = recovery.tokenMatch?.item,
              case let .replaceToken(.rank(wanted), .rank(actual))? = recovery.nearMiss?.action,
              query.tokens.contains(.specialty(other.specialty)), query.tokens.contains(.rank(wanted)),
              case let .clearText(text)? = recovery.tokenMatch?.action,
              near.name.localizedCaseInsensitiveContains(text) else { return nil }
        let kind = "\(wanted.rawValue)-rank \(other.specialty.rawValue)"
        let title = "No \(kind) W-Engine named “\(text)”"
        let match = recovery.tokenMatchCount == 1 ? "the only" : "a"
        let detail = "\(near.name) matches the name, but it’s \(actual.rawValue)-rank. \(other.name) is \(match) \(kind) engine."
        return (title, detail)
    }
}
