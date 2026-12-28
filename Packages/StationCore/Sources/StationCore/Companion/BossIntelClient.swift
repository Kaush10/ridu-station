import Foundation

public struct BossPhaseStats: Equatable, Codable, Sendable {
    public let phase: Int
    public let name: String?
    public let hp: Int?
    public let attack: Int?
    public let defense: Int?
    public let daze: Int?
    public let stunDuration: TimeInterval?
    public let stunMultiplier: Double?
    public let elementalResistances: [Attribute: Double]
}

public struct BossIntel: Equatable, Codable, Sendable {
    public let name: String
    public let wikiTitle: String
    public let faction: String?
    public let type: String?
    public let tier: String?
    public let portraitURL: URL?
    public let weaknesses: [Attribute]
    public let resistances: [Attribute]
    public let phases: [BossPhaseStats]
    public let overview: StructuredMechanic
    public let combatOverview: StructuredMechanic?
    public fileprivate(set) var savedAt: Date?
    public fileprivate(set) var quoteAttribution: String?

    public var fieldNotes: WikiLore? {
        guard overview.text != combatOverview?.text else { return nil }
        return WikiLore(overview, attribution: quoteAttribution)
    }

    /// The first phase's percentages. Wind is included when the article supplies it.
    public var elementalResistances: [Attribute: Double] { phases.first?.elementalResistances ?? [:] }

    public func matchupHistory(in cycles: some Sequence<DeadlyAssaultCycleBrief>) -> [BossMatchupSummary] {
        let names = Set([name, wikiTitle].map(CatalogEndgame.Boss.key))
        return cycles.sorted { ($0.startsAt, $0.cycleId) > ($1.startsAt, $1.cycleId) }.flatMap { cycle in
            cycle.stages.compactMap { stage in
                guard names.contains(CatalogEndgame.Boss.key(stage.bossName)) else { return nil }
                return BossMatchupSummary(cycleId: cycle.cycleId, startsAt: cycle.startsAt,
                                          endsAt: cycle.endsAt, stage: stage)
            }
        }
    }
}

public struct BossMatchupSummary: Equatable, Codable, Sendable {
    public let cycleId: String
    public let startsAt: Date
    public let endsAt: Date
    public let stage: DeadlyAssaultStageBrief
}

public struct BossIntelClient: Sendable {
    private let wiki: MediaWikiClient
    private let cache: CompanionCache<BossIntel>

    public init(session: URLSession = .shared, apiURL: URL? = nil,
                cacheDirectory: URL = .cachesDirectory.appending(path: "StationCore", directoryHint: .isDirectory),
                now: @escaping @Sendable () -> Date = { Date() }) {
        wiki = MediaWikiClient(session: session, apiURL: apiURL ?? MediaWikiClient.apiURL)
        cache = CompanionCache(directory: cacheDirectory, namespace: "boss-intel", freshFor: 7 * 86_400, now: now)
    }

    public func boss(named name: String) async throws -> BossIntel {
        let requested = name.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requested.isEmpty, !CatalogEndgame.containsTripleQuestionMark(CatalogEndgame.Boss.key(requested)) else {
            throw EncounterWikiError.missingArticle(name)
        }
        let title = PublicCatalog.bundled.endgame.boss(named: requested)?.name ?? requested
        let cached = try await cache.entry(for: "\(wiki.apiURL.absoluteString)|\(CatalogEndgame.Boss.key(title))",
                                           staleWhileRevalidate: true) {
            do {
                return try await loadBoss(title: title)
            } catch EncounterWikiError.missingArticle where requested != title {
                return try await loadBoss(title: requested)
            }
        }
        try Task.checkCancellation()
        var boss = cached.value
        boss.savedAt = cached.fetchedAt
        return boss
    }

    private func loadBoss(title: String) async throws -> BossIntel {
        guard let article = try await wiki.article(title) else { throw EncounterWikiError.missingArticle(title) }
        guard let infobox = WikiTemplateParser.templates(in: article.markup, named: "Enemy Infobox").first else {
            throw EncounterWikiError.malformedArticle(article.title)
        }
        let sections = EncounterWikiMarkup.sections(in: article.markup)
        let intel = WikiTemplateParser.templates(in: article.markup, named: "Enemy Intel").first
        let combat = sections.first { $0.heading.caseInsensitiveCompare("Combat Info") == .orderedSame }
            .flatMap { WikiTemplateParser.templates(in: $0.body, named: "Description").first?[1] }
            .map(WikiTemplateParser.structured)
        let portraitURL: URL?
        if let portrait = PublicCatalog.bundled.bossPortrait(named: article.title) {
            portraitURL = portrait
        } else {
            portraitURL = try? await wiki.imageURL(infobox["image"])
        }
        try Task.checkCancellation()
        return BossIntel(name: EncounterWikiMarkup.text(infobox["name"]) ?? article.title, wikiTitle: article.title,
                         faction: EncounterWikiMarkup.text(infobox["faction"]),
                         type: EncounterWikiMarkup.text(infobox["type"]),
                         tier: EncounterWikiMarkup.text(infobox["tier"]), portraitURL: portraitURL,
                         weaknesses: EncounterWikiMarkup.attributes(infobox["weakness"]),
                         resistances: EncounterWikiMarkup.attributes(infobox["resistance"]),
                         phases: Self.phases(in: sections),
                         overview: intel?["text"].map(WikiTemplateParser.structured) ?? combat ?? StructuredMechanic(paragraphs: []),
                         combatOverview: combat, quoteAttribution: EncounterWikiMarkup.text(intel?["quote"]))
    }

    private static func phases(in sections: [EncounterWikiMarkup.Section]) -> [BossPhaseStats] {
        let stats = sections.firstIndex { $0.heading.caseInsensitiveCompare("Enemy Stats") == .orderedSame }
        let candidates: ArraySlice<EncounterWikiMarkup.Section>
        if let stats {
            let level = sections[stats].level
            let end = sections.indices.dropFirst(stats + 1).first { sections[$0].level <= level } ?? sections.endIndex
            candidates = sections[stats..<end]
        } else {
            candidates = sections[...]
        }
        let entries = candidates.flatMap { section in
            let name = section.level >= 3 ? EncounterWikiMarkup.text(section.heading) : nil
            return WikiTemplateParser.templates(in: section.body, named: "Enemy Stats").map { (name, $0) }
        }
        return entries.enumerated().map { index, entry in
            let (name, template) = entry
            return BossPhaseStats(
                phase: index + 1, name: name, hp: integer(template["hp"]), attack: integer(template["atk"]),
                defense: integer(template["def"]), daze: integer(template["daze"]),
                stunDuration: number(template["stun_duration"], suffix: "s"),
                stunMultiplier: number(template["stun_multiplier"], suffix: "%"),
                elementalResistances: percentages(in: template)
            )
        }
    }

    private static func percentages(in template: WikiTemplateParser.Template) -> [Attribute: Double] {
        var values: [Attribute: Double] = [:]
        for attribute in EncounterWikiMarkup.baseAttributes + [.wind] {
            let key = attribute.rawValue.lowercased() + "_res"
            if let raw = template[key], !raw.isEmpty {
                values[attribute] = number(raw, suffix: "%")
            } else if attribute != .wind {
                values[attribute] = 0
            }
        }
        return values
    }

    private static func integer(_ raw: String?) -> Int? {
        EncounterWikiMarkup.text(raw).flatMap { Int($0.replacingOccurrences(of: ",", with: "")) }
    }

    private static func number(_ raw: String?, suffix: String) -> Double? {
        guard var text = EncounterWikiMarkup.text(raw) else { return nil }
        if text.hasSuffix(suffix) { text = String(text.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces) }
        guard let value = Double(text.replacingOccurrences(of: "−", with: "-")), value.isFinite else { return nil }
        return value
    }
}
