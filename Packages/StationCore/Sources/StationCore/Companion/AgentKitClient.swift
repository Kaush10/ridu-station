import Foundation

public enum AgentSkillCategory: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
    case basic, dodge, assist, special, chain

    fileprivate var wikiType: String {
        switch self {
        case .basic: "Basic Attack"
        case .dodge: "Dodge"
        case .assist: "Assist"
        case .special: "Special Attack"
        case .chain: "Chain Attack"
        }
    }
}

public struct AgentSkillSummary: Hashable, Codable, Sendable {
    public let name: String
    public let description: StructuredMechanic
    public let moveType: String?
    public let levelValues: [Int: String]?

    public var condition: WikiCondition? { WikiCondition.split(description, activation: true).0 }
    public var effect: StructuredMechanic { WikiCondition.split(description, activation: true).1 }

    public func coreEffect(atLevel level: Int?) -> StructuredMechanic {
        effect.resolvingPercentages(level: level, values: levelValues ?? [:], core: true)
    }

    fileprivate init(_ skill: WikiSkillTable) {
        name = skill.name
        moveType = skill.subtype ?? skill.type
        levelValues = skill.levelValues
        description = skill.description
    }
}

public struct AgentMindscape: Hashable, Codable, Sendable {
    public let level: Int
    public let name: String
    public let description: StructuredMechanic
    public let lore: WikiLore?

    public var skillLevelBonus: Int? {
        guard level == 3 || level == 5,
              description.text.wholeMatch(of: /Basic Attack, Dodge, Assist, Special Attack,? and Chain Attack Lv\. \+2\.?/) != nil
        else { return nil }
        return 2
    }
}

public struct AgentKitCodexEntry: Hashable, Codable, Sendable {
    public let name: String
    public let wikiTitle: String
    public let faction: String?
    public let attribute: Attribute?
    public let specialty: Specialty?
    public let rarity: Rarity?
    public let portraitURL: URL?
    public let corePassive: AgentSkillSummary?
    public let additionalAbility: AgentSkillSummary?
    public let skills: [AgentSkillCategory: AgentSkillSummary]
    public let mindscapes: [AgentMindscape]
    private let subMoves: [AgentSkillCategory: [AgentSkillSummary]]?

    public func moves(in category: AgentSkillCategory) -> [AgentSkillSummary] {
        (skills[category].map { [$0] } ?? []) + (subMoves?[category] ?? [])
    }

    fileprivate init(name: String, wikiTitle: String, faction: String?, attribute: Attribute?,
                     specialty: Specialty?, rarity: Rarity?, portraitURL: URL?,
                     corePassive: AgentSkillSummary?, additionalAbility: AgentSkillSummary?,
                     moves: [AgentSkillCategory: [AgentSkillSummary]], mindscapes: [AgentMindscape]) {
        self.name = name
        self.wikiTitle = wikiTitle
        self.faction = faction
        self.attribute = attribute
        self.specialty = specialty
        self.rarity = rarity
        self.portraitURL = portraitURL
        self.corePassive = corePassive
        self.additionalAbility = additionalAbility
        self.mindscapes = mindscapes
        skills = moves.compactMapValues(\.first)
        subMoves = moves.mapValues { Array($0.dropFirst()) }
    }
    public internal(set) var savedAt: Date?
}

protocol AgentKitWiki: Sendable {
    func article(_ title: String) async throws -> WikiArticle?
    func expand(_ template: WikiTemplateParser.Template, defaultSubject: String?) async throws -> String
    func imageURL(_ file: String?) async throws -> URL?
}

extension MediaWikiClient: AgentKitWiki {}

public struct AgentKitClient: Sendable {
    private let wiki: MediaWikiClient
    private let catalog: PublicCatalog
    private let kits: CompanionCache<AgentKitCodexEntry>

    public init(session: URLSession = .shared, apiURL: URL? = nil,
                cacheDirectory: URL = .cachesDirectory.appending(path: "StationCore", directoryHint: .isDirectory),
                catalog: PublicCatalog = .bundled, now: @escaping @Sendable () -> Date = { Date() }) {
        wiki = MediaWikiClient(session: session, apiURL: apiURL ?? MediaWikiClient.apiURL)
        self.catalog = catalog
        kits = CompanionCache(directory: cacheDirectory, namespace: "agent-kits-v1", freshFor: 604_800, revision: 2, now: now)
    }

    public func agent(named name: String) async throws -> AgentKitCodexEntry {
        let requested = name.replacingOccurrences(of: "_", with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !requested.isEmpty else { throw EncounterWikiError.missingArticle(name) }
        let known = catalog.agent(named: requested)
        let title = known?.fullName ?? requested
        let cached = try await kits.entry(for: "\(wiki.apiURL.absoluteString)|\(title.lowercased())",
                                          staleWhileRevalidate: true) {
            try await Self.loadKit(title: title, known: known, wiki: wiki)
        }
        try Task.checkCancellation()
        var kit = cached.value
        kit.savedAt = cached.fetchedAt
        return kit
    }

    static func loadKit(title: String, known: CatalogAgent?, wiki: some AgentKitWiki) async throws -> AgentKitCodexEntry {
        let infoboxName = "Agent Infobox"
        var article = try await wiki.article(title)
        if article.flatMap({ WikiTemplateParser.templates(in: $0.markup, named: infoboxName).first }) == nil,
           let alternate = known?.name, alternate != title {
            try Task.checkCancellation()
            article = try await wiki.article(alternate) ?? article
        }
        guard let article else { throw EncounterWikiError.missingArticle(title) }
        guard let box = WikiTemplateParser.templates(in: article.markup, named: infoboxName).first else {
            throw EncounterWikiError.malformedArticle(article.title)
        }

        var tableSkills: [WikiSkillTable] = []
        if let table = WikiTemplateParser.templates(in: article.markup, named: "Skill Table").first {
            try Task.checkCancellation()
            tableSkills = try await WikiSkillTable.skills(in: wiki.expand(table, defaultSubject: article.title))
        }
        var moves: [AgentSkillCategory: [AgentSkillSummary]] = [:]
        for category in AgentSkillCategory.allCases {
            moves[category] = tableSkills.filter { $0.type == category.wikiType }.map(AgentSkillSummary.init)
        }
        let core = tableSkills.first { $0.subtype == "Core Passive" }
        let ability = tableSkills.first { $0.subtype == "Additional Ability" }
        let mindscape = WikiTemplateParser.templates(in: article.markup, named: "Mindscape").first
        let mindscapes: [AgentMindscape] = (1...6).compactMap { level in
            guard let name = EncounterWikiMarkup.text(mindscape?["mindscapeTitle\(level)"]),
                  let effect = mindscape?["mindscapeEffect\(level)"] else { return nil }
            let description = WikiTemplateParser.structured(effect)
            guard !description.text.isEmpty else { return nil }
            return AgentMindscape(level: level, name: name, description: description,
                                  lore: mindscape?["mindscapeDesc\(level)"].flatMap { WikiLore(markup: $0) })
        }

        try Task.checkCancellation()
        let portrait = try? await wiki.imageURL(box["image"])
        try Task.checkCancellation()
        return AgentKitCodexEntry(
            name: EncounterWikiMarkup.text(box["name"]) ?? article.title, wikiTitle: article.title,
            faction: EncounterWikiMarkup.text(box["faction"]) ?? known?.faction,
            attribute: EncounterWikiMarkup.text(box["attribute"] ?? box["element"]).map(Attribute.init(rawValue:)) ?? known?.attribute,
            specialty: EncounterWikiMarkup.text(box["specialty"]).map(Specialty.init(rawValue:)) ?? known?.specialty,
            rarity: EncounterWikiMarkup.text(box["rarity"] ?? box["rank"]).flatMap { Rarity.known($0.uppercased()) } ?? known?.rarity,
            portraitURL: portrait ?? known.flatMap { CompanionURL.https($0.portrait) },
            corePassive: core.map(AgentSkillSummary.init), additionalAbility: ability.map(AgentSkillSummary.init),
            moves: moves, mindscapes: mindscapes
        )
    }
}
