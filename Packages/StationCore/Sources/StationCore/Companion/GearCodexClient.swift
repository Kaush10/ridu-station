import Foundation

public actor GearCodexClient {
    private let wiki: MediaWikiClient
    private let catalog: PublicCatalog
    private let cacheDirectory: URL
    private let detailCache: CompanionCache<WikiGearDetail>
    private let categoryCache: CompanionCache<[String]>
    private var tables: EnkaTables
    private var refresh: Task<Void, Never>?

    public init(cacheDirectory: URL, session: URLSession = .shared,
                apiURL: URL = URL(string: "https://zenless-zone-zero.fandom.com/api.php")!,
                catalog: PublicCatalog = .bundled, now: @escaping @Sendable () -> Date = { Date() }) {
        self.cacheDirectory = cacheDirectory
        self.catalog = catalog
        wiki = MediaWikiClient(session: session, apiURL: apiURL)
        tables = EnkaTables.cached(in: cacheDirectory)
        detailCache = CompanionCache(directory: cacheDirectory, namespace: "gear-details-v1",
                                     freshFor: 86_400, now: now)
        categoryCache = CompanionCache(directory: cacheDirectory, namespace: "gear-categories-v1",
                                       freshFor: 86_400, now: now)
    }

    /// Refreshes the Enka identity tables. Their store keeps the last usable snapshot offline.
    public func refreshIdentity() async {
        if let refresh {
            await refresh.value
            return
        }
        let session = wiki.session
        let directory = cacheDirectory
        let task = Task {
            tables = await EnkaTables.refreshed(session: session, cacheDirectory: directory)
            refresh = nil
        }
        refresh = task
        await task.value
    }

    /// Returns Wiki page titles, including entries whose IDs Enka has yet to publish.
    public func wikiTitles(for category: GearCodexCategory) async throws -> [String] {
        let wiki = self.wiki
        return try await categoryCache.value(for: "\(wiki.apiURL.absoluteString)|\(category.rawValue)") {
            try await wiki.categoryMembers(category.rawValue, limit: 500)
        }
    }

    public func wEngine(id: Int) async throws -> WEngineCodexEntry? {
        guard let name = tables.engineName(id: id) ?? catalog.wEngine(id)?.name else { return nil }
        return try await engine(id: id, name: name)
    }

    public func wEngine(named name: String) async throws -> WEngineCodexEntry? {
        let enkaID = tables.engines.keys.sorted().first { id in
            tables.engineName(id: id).map { Self.namesMatch($0, name) } == true
        }
        let catalogID = catalog.wEngines.first { Self.namesMatch($0.name, name) }?.id
        if let id = enkaID ?? catalogID { return try await wEngine(id: id) }
        return try await engine(id: nil, name: name)
    }

    public func driveDiscSet(id: Int) async throws -> DriveDiscCodexEntry? {
        guard let name = tables.discSetName(id: id) ?? catalog.discSet(id)?.name else { return nil }
        return try await discSet(id: id, name: name)
    }

    public func driveDiscSet(named name: String) async throws -> DriveDiscCodexEntry? {
        let enkaID = tables.discSets.keys.sorted().first { id in
            tables.discSetName(id: id).map { Self.namesMatch($0, name) } == true
        }
        let catalogID = catalog.discSets.first { Self.namesMatch($0.name, name) }?.id
        if let id = enkaID ?? catalogID { return try await driveDiscSet(id: id) }
        return try await discSet(id: nil, name: name)
    }

    private func engine(id: Int?, name: String) async throws -> WEngineCodexEntry? {
        let tables = self.tables
        let wiki = try await detail(named: name, expectedID: id, category: .wEngines,
                                    needsIcon: id.flatMap(catalog.wEngine)?.icon == nil)
        guard let resolvedID = id ?? wiki?.id else { return nil }
        let catalogued = catalog.wEngine(resolvedID)
        var passiveName: String?
        var passives: [WEngineRefinement: WEngineCodexEntry.Passive] = [:]
        if case .engine(let label, let variants)? = wiki?.content {
            passiveName = label
            passives = variants
        }
        return WEngineCodexEntry(id: resolvedID,
                                 name: tables.engineName(id: resolvedID) ?? catalogued?.name ?? wiki?.name ?? name,
                                 rarity: tables.engines[resolvedID]?.rarity ?? catalogued?.rarity,
                                 specialty: catalogued?.specialty, iconURL: catalogued?.icon ?? wiki?.iconURL,
                                 passiveName: passiveName, passives: passives)
    }

    private func discSet(id: Int?, name: String) async throws -> DriveDiscCodexEntry? {
        let tables = self.tables
        let wiki = try await detail(named: name, expectedID: id, category: .driveDiscs, needsIcon: true)
        guard let resolvedID = id ?? wiki?.id else { return nil }
        let catalogued = catalog.discSet(resolvedID)
        let bonus = tables.discSets[resolvedID]?.bonus
        let property = bonus?.count == 1 ? bonus?.first : nil
        let stat = property.flatMap { property in
            StatKind(propertyID: property.id).map { StatAmount($0, $0.value(fromRaw: Double(property.value))) }
        } ?? catalogued?.twoPiece.stat
        let fallbackTwoPiece = catalogued?.twoPiece.text ?? Self.bonusLabel(stat, property: property, tables: tables)
        var twoPiece = WikiTemplateParser.structured(fallbackTwoPiece)
        var fourPiece = WikiTemplateParser.structured(catalogued?.fourPiece ?? "")
        var domain = catalogued?.routineCleanup
        if case .disc(let two, let four, let cleanup)? = wiki?.content {
            if !two.text.isEmpty { twoPiece = two }
            if !four.text.isEmpty { fourPiece = four }
            domain = cleanup ?? domain
        }
        return DriveDiscCodexEntry(id: resolvedID,
                                   name: tables.discSetName(id: resolvedID) ?? catalogued?.name ?? wiki?.name ?? name,
                                   twoPiece: twoPiece, twoPieceStat: stat, fourPiece: fourPiece,
                                   iconURL: wiki?.iconURL, domain: domain)
    }

    private func detail(named name: String, expectedID: Int?, category: GearCodexCategory,
                        needsIcon: Bool) async throws -> WikiGearDetail? {
        let title = Self.wikiTitle(name)
        guard !title.isEmpty else { return nil }
        let wiki = self.wiki
        let key = "\(wiki.apiURL.absoluteString)|\(category.rawValue)|\(title)|\(needsIcon)"
        let result: WikiGearDetail
        do {
            result = try await detailCache.value(for: key) {
                guard let page = try await wiki.article(title),
                      let box = WikiTemplateParser.templates(in: page.markup, named: category.infobox).first
                else { throw CatalogError.malformed }
                if let expectedID, let actualID = box["id"].flatMap(Int.init), actualID != expectedID {
                    throw CatalogError.malformed
                }
                let icon: URL?
                if needsIcon, let file = box["image"], !file.isEmpty {
                    icon = try? await wiki.imageURL(file)
                } else {
                    icon = nil
                }
                return WikiGearDetail(box: box, title: page.title, iconURL: icon, category: category)
            }
        } catch {
            try Task.checkCancellation()
            return nil
        }
        try Task.checkCancellation()
        if let expectedID, let actualID = result.id, actualID != expectedID { return nil }
        return result
    }

    private static func bonusLabel(_ stat: StatAmount?, property: EnkaProperty?, tables: EnkaTables) -> String {
        guard let stat, let property, let name = tables.statName(propertyID: property.id) else { return "" }
        let label = name.hasPrefix("Percent ") ? String(name.dropFirst("Percent ".count)) : name
        let value = stat.value.formatted(.number.locale(Locale(identifier: "en_US_POSIX")))
        return "\(label) +\(value)\(stat.stat.isPercent ? "%" : "")"
    }

    private static func wikiTitle(_ name: String) -> String {
        name.replacingOccurrences(of: "[", with: "(")
            .replacingOccurrences(of: "]", with: ")")
            .replacingOccurrences(of: "_", with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func namesMatch(_ first: String, _ second: String) -> Bool {
        wikiTitle(first).caseInsensitiveCompare(wikiTitle(second)) == .orderedSame
    }
}

private struct WikiGearDetail: Codable, Sendable {
    enum Content: Codable, Sendable {
        case engine(String?, [WEngineRefinement: WEngineCodexEntry.Passive])
        case disc(StructuredMechanic, StructuredMechanic, DiscSet.CleanupDomain?)
    }

    let id: Int?
    let name: String
    let iconURL: URL?
    let content: Content

    init(box: WikiTemplateParser.Template, title: String, iconURL: URL?, category: GearCodexCategory) {
        id = box["id"].flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
        name = Self.label(box["name"] ?? box["title"]) ?? title
        self.iconURL = iconURL
        switch category {
        case .wEngines:
            content = .engine(Self.label(box["effect_name"]), Self.passives(in: box))
        case .driveDiscs:
            let two = WikiTemplateParser.structured(box["2pcBonus"] ?? "")
            let four = WikiTemplateParser.structured(box["4pcBonus"] ?? "")
            let domain = Self.label(box["source1"]).map(DiscSet.CleanupDomain.init(rawValue:))
            content = .disc(two, four, domain)
        }
    }

    private static func passives(in box: WikiTemplateParser.Template) -> [WEngineRefinement: WEngineCodexEntry.Passive] {
        guard let effect = box["effect"], !effect.isEmpty else { return [:] }
        let token = /\(var([1-9][0-9]*)\)/
        let variables = Set(effect.matches(of: token).map { String($0.1) })
        return Dictionary(uniqueKeysWithValues: WEngineRefinement.allCases.map { rank in
            let values = variables.reduce(into: [Int: String]()) { values, variable in
                guard let number = Int(variable) else { return }
                values[number] = Self.label(box["eff_var\(variable)_u\(rank.rawValue)"])
            }
            let markup = effect.replacing(token) { match in
                Int(match.1).flatMap { values[$0] } ?? "?"
            }
            let mechanic = WikiTemplateParser.structured(markup)
            return (rank, WEngineCodexEntry.Passive(mechanic: mechanic, values: values))
        })
    }

    private static func label(_ markup: String?) -> String? {
        let text = WikiTemplateParser.structured(markup ?? "").text
        return text.isEmpty ? nil : text
    }
}
