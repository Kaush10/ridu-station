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
}

public struct AgentMindscape: Hashable, Codable, Sendable {
    public let level: Int
    public let name: String
    public let description: StructuredMechanic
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
    public internal(set) var savedAt: Date?
}

// style: allow-unwired(GAR-6, expires: 2027-01-05)
public struct AgentKitClient: Sendable {
    private let wiki: MediaWikiClient
    private let catalog: PublicCatalog
    private let kits: CompanionCache<AgentKitCodexEntry>

    public init(session: URLSession = .shared, apiURL: URL? = nil,
                cacheDirectory: URL = .cachesDirectory.appending(path: "StationCore", directoryHint: .isDirectory),
                catalog: PublicCatalog = .bundled, now: @escaping @Sendable () -> Date = { Date() }) {
        wiki = MediaWikiClient(session: session, apiURL: apiURL ?? MediaWikiClient.apiURL)
        self.catalog = catalog
        kits = CompanionCache(directory: cacheDirectory, namespace: "agent-kits-v1", freshFor: 604_800, now: now)
    }

    public func agent(named name: String) async throws -> AgentKitCodexEntry {
        let requested = name.replacingOccurrences(of: "_", with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !requested.isEmpty else { throw EncounterWikiError.missingArticle(name) }
        let known = catalog.agent(named: requested)
        let title = known?.fullName ?? requested
        let cached = try await kits.entry(for: "\(wiki.apiURL.absoluteString)|\(title.lowercased())",
                                          staleWhileRevalidate: true) {
            try await loadKit(title: title, known: known)
        }
        try Task.checkCancellation()
        var kit = cached.value
        kit.savedAt = cached.fetchedAt
        return kit
    }

    private func loadKit(title: String, known: CatalogAgent?) async throws -> AgentKitCodexEntry {
        let infoboxName = "Agent Infobox"
        var article = try await wiki.article(title)
        if article.flatMap({ WikiTemplateParser.templates(in: $0.markup, named: infoboxName).first }) == nil,
           let alternate = known?.name, alternate != title {
            article = try await wiki.article(alternate) ?? article
        }
        guard let article else { throw EncounterWikiError.missingArticle(title) }
        guard let box = WikiTemplateParser.templates(in: article.markup, named: infoboxName).first else {
            throw EncounterWikiError.malformedArticle(article.title)
        }

        var tableSkills: [WikiSkillTable] = []
        if let table = WikiTemplateParser.templates(in: article.markup, named: "Skill Table").first {
            tableSkills = try await WikiSkillTable.skills(in: wiki.expand(table))
        }
        var skills: [AgentSkillCategory: AgentSkillSummary] = [:]
        for category in AgentSkillCategory.allCases {
            if let skill = tableSkills.first(where: { $0.type == category.wikiType }) {
                skills[category] = .init(name: skill.name, description: skill.description)
            }
        }
        let core = tableSkills.first { $0.subtype == "Core Passive" }
        let ability = tableSkills.first { $0.subtype == "Additional Ability" }
        let mindscape = WikiTemplateParser.templates(in: article.markup, named: "Mindscape").first
        let mindscapes: [AgentMindscape] = (1...6).compactMap { level in
            guard let name = EncounterWikiMarkup.text(mindscape?["mindscapeTitle\(level)"]),
                  let effect = mindscape?["mindscapeEffect\(level)"] else { return nil }
            let description = WikiTemplateParser.structured(effect)
            guard !description.text.isEmpty else { return nil }
            return AgentMindscape(level: level, name: name, description: description)
        }

        let portrait = try? await wiki.imageURL(box["image"])
        try Task.checkCancellation()
        return AgentKitCodexEntry(
            name: EncounterWikiMarkup.text(box["name"]) ?? article.title, wikiTitle: article.title,
            faction: EncounterWikiMarkup.text(box["faction"]) ?? known?.faction,
            attribute: EncounterWikiMarkup.text(box["attribute"] ?? box["element"]).map(Attribute.init(rawValue:)) ?? known?.attribute,
            specialty: EncounterWikiMarkup.text(box["specialty"]).map(Specialty.init(rawValue:)) ?? known?.specialty,
            rarity: EncounterWikiMarkup.text(box["rarity"] ?? box["rank"]).flatMap { Rarity(rawValue: $0.uppercased()) } ?? known?.rarity,
            portraitURL: portrait ?? known.flatMap { CompanionURL.https($0.portrait) },
            corePassive: core.map { .init(name: $0.name, description: $0.description) },
            additionalAbility: ability.map { .init(name: $0.name, description: $0.description) },
            skills: skills, mindscapes: mindscapes, savedAt: nil
        )
    }
}
