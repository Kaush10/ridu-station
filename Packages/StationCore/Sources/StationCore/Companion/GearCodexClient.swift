import Foundation
import Synchronization

public actor GearCodexClient {
    public static let defaultAPIURL: URL = MediaWikiClient.apiURL

    private let wiki: MediaWikiClient
    private let catalog: PublicCatalog
    private let cacheDirectory: URL
    private let detailCache: CompanionCache<WikiGearDetail>
    private let bangbooCache: CompanionCache<BangbooCodexEntry>
    private let categoryCache: CompanionCache<[String]>
    private var identity: EnkaTableLoader
    private var refresh: IdentityRefresh?

    public init(cacheDirectory: URL, session: URLSession = .shared,
                apiURL: URL = defaultAPIURL,
                catalog: PublicCatalog = .bundled, tables: EnkaTables? = nil,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.cacheDirectory = cacheDirectory
        self.catalog = catalog
        wiki = MediaWikiClient(session: session, apiURL: apiURL)
        identity = tables.map(EnkaTableLoader.init(loaded:)) ?? EnkaTableLoader(cacheDirectory: cacheDirectory)
        detailCache = CompanionCache(directory: cacheDirectory, namespace: "gear-details-v1",
                                     freshFor: 86_400, now: now)
        bangbooCache = CompanionCache(directory: cacheDirectory, namespace: "bangboo-details-v1",
                                      freshFor: 86_400, now: now)
        categoryCache = CompanionCache(directory: cacheDirectory, namespace: "gear-categories-v1",
                                       freshFor: 86_400, now: now)
    }

    /// Refreshes the Enka identity tables. Their store keeps the last usable snapshot offline.
    public func refreshIdentity() async {
        guard !Task.isCancelled else { return }
        let operation: IdentityRefresh
        if let existing = refresh, existing.attach() {
            operation = existing
        } else {
            let id = UUID()
            let session = wiki.session
            let directory = cacheDirectory
            let created = IdentityRefresh(
                id: id,
                operation: { [weak self] in
                    let tables = await EnkaTables.refreshed(session: session, cacheDirectory: directory)
                    await self?.completeRefresh(id: id, tables: tables, cancelled: Task.isCancelled)
                },
                onCancelLastWaiter: { [weak self] in
                    guard let self else { return }
                    Task { await self.clearRefresh(id: id) }
                }
            )
            refresh = created
            operation = created
        }
        await operation.wait()
    }

    var activeRefreshWaiterCount: Int {
        refresh?.waiterCount ?? 0
    }

    private func completeRefresh(id: UUID, tables: EnkaTables, cancelled: Bool) {
        if !cancelled, refresh?.id == id {
            identity = EnkaTableLoader(loaded: tables)
        }
        if refresh?.id == id {
            refresh = nil
        }
    }

    private func clearRefresh(id: UUID) {
        if refresh?.id == id {
            refresh = nil
        }
    }

    /// Returns Wiki page titles, including entries whose IDs Enka has yet to publish.
    public func wikiTitles(for category: GearCodexCategory) async throws -> [String] {
        let wiki = self.wiki
        return try await categoryCache.value(for: "\(wiki.apiURL.absoluteString)|\(category.rawValue)") {
            try await wiki.categoryMembers(category == .bangboos ? "Combat Bangboo" : category.rawValue, limit: 500)
        }
    }

    public func wEngine(id: Int) async throws -> WEngineCodexEntry? {
        let tables = await identity.tables
        guard let name = tables.engineName(id: id) ?? catalog.wEngine(id)?.name else { return nil }
        return try await engine(id: id, name: name)
    }

    public func wEngine(named name: String) async throws -> WEngineCodexEntry? {
        let tables = await identity.tables
        let enkaID = tables.engines.keys.sorted().first { id in
            tables.engineName(id: id).map { Self.namesMatch($0, name) } == true
        }
        let catalogID = catalog.wEngines.first { Self.namesMatch($0.name, name) }?.id
        if let id = enkaID ?? catalogID { return try await wEngine(id: id) }
        return try await engine(id: nil, name: name)
    }

    public func driveDiscSet(id: Int) async throws -> DriveDiscCodexEntry? {
        let tables = await identity.tables
        guard let name = tables.discSetName(id: id) ?? catalog.discSet(id)?.name else { return nil }
        return try await discSet(id: id, name: name)
    }

    public func driveDiscSet(named name: String) async throws -> DriveDiscCodexEntry? {
        let tables = await identity.tables
        let enkaID = tables.discSets.keys.sorted().first { id in
            tables.discSetName(id: id).map { Self.namesMatch($0, name) } == true
        }
        let catalogID = catalog.discSets.first { Self.namesMatch($0.name, name) }?.id
        if let id = enkaID ?? catalogID { return try await driveDiscSet(id: id) }
        return try await discSet(id: nil, name: name)
    }

    public func bangboo(id: Int) async throws -> BangbooCodexEntry? {
        guard let entry = catalog.bangboos.first(where: { $0.id == id }) else { return nil }
        return try await bangboo(named: entry.name)
    }

    public func bangboo(named name: String, allowCatalogFallback: Bool = true) async throws -> BangbooCodexEntry? {
        let known = catalog.bangboos.first { Self.namesMatch($0.name, name) }
        let title = Self.wikiTitle(known?.name ?? name)
        guard !title.isEmpty else { return nil }
        let wiki = self.wiki
        do {
            let cached = try await bangbooCache.entry(for: "\(wiki.apiURL.absoluteString)|\(title.lowercased())",
                                                       staleWhileRevalidate: true) {
                try await Self.loadBangboo(title: title, wiki: wiki, known: known)
            }
            try Task.checkCancellation()
            var entry = cached.value
            entry.savedAt = cached.fetchedAt
            return entry
        } catch {
            try Task.checkCancellation()
            guard allowCatalogFallback else { throw error }
            return known.map {
                BangbooCodexEntry(id: $0.id, name: $0.name, rarity: $0.rarity,
                                 iconURL: $0.portrait.flatMap(CompanionURL.https), activeSkill: nil,
                                 additionalAbility: nil, chainAttack: nil, stats: nil, savedAt: nil)
            }
        }
    }

    private static func loadBangboo(title: String, wiki: MediaWikiClient, known: CatalogBangboo?) async throws -> BangbooCodexEntry {
        let infoboxName = "Bangboo Infobox"
        var page = try await wiki.article(title)
        if page.flatMap({ WikiTemplateParser.templates(in: $0.markup, named: infoboxName).first }) == nil,
           known != nil {
            page = try await wiki.article(title + " (Bangboo)")
        }
        guard let page, let box = WikiTemplateParser.templates(in: page.markup, named: infoboxName).first else {
            throw CatalogError.malformed
        }
        let wikiID = box["id"].flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
        if let expected = known?.id, let wikiID, expected != wikiID { throw CatalogError.malformed }

        var skills: [WikiSkillTable] = []
        if let table = WikiTemplateParser.templates(in: page.markup, named: "Skill Table/Bangboo").first
            ?? WikiTemplateParser.templates(in: page.markup, named: "Skill Table").first {
            skills = try await WikiSkillTable.skills(in: wiki.expand(table, defaultSubject: page.title))
        }
        var statsByLevel: [Int: BangbooBaseStats]?
        if let table = WikiTemplateParser.templates(in: page.markup, named: "Bangboo System Optimization and Stats").first {
            statsByLevel = try await BangbooBaseStats.levels(in: wiki.expand(table, defaultSubject: page.title))
        }
        let active = skills.first { $0.type == "Active Skill" }.map { BangbooSkill($0) }
        let additional = skills.first { $0.type == "Additional Ability" }.map { BangbooSkill($0, hasRequirement: true) }
        let chain = skills.first { $0.type == "Bangboo Chain Attack" }.map { BangbooSkill($0) }
        let rarity = EncounterWikiMarkup.text(box["rarity"] ?? box["rank"]).flatMap { Rarity.known($0.uppercased()) }
        var icon = known?.portrait.flatMap(CompanionURL.https)
        if icon == nil { icon = try? await wiki.imageURL(box["image"]) }
        try Task.checkCancellation()
        return BangbooCodexEntry(id: known?.id ?? wikiID,
                                 name: known?.name ?? EncounterWikiMarkup.text(box["name"]) ?? page.title,
                                 rarity: rarity ?? known?.rarity, iconURL: icon, activeSkill: active,
                                 additionalAbility: additional, chainAttack: chain, stats: statsByLevel?[60],
                                 statsByLevel: statsByLevel, savedAt: nil)
    }

    private func engine(id: Int?, name: String) async throws -> WEngineCodexEntry? {
        let tables = await identity.tables
        let cached = try await detail(named: name, expectedID: id, category: .wEngines,
                                      needsIcon: id.flatMap(catalog.wEngine)?.icon == nil)
        let wiki = cached?.value
        guard let resolvedID = id ?? wiki?.id else { return nil }
        let catalogued = catalog.wEngine(resolvedID)
        var passiveName: String?
        var passives: [WEngineRefinement: WEngineCodexEntry.Passive] = [:]
        var baseATK: ClosedRange<Int>?
        var secondaryStat: WEngineCodexEntry.SecondaryStat?
        if case .engine(let label, let variants, let base, let secondary)? = wiki?.content {
            passiveName = label
            passives = variants
            baseATK = base
            secondaryStat = secondary
        }
        return WEngineCodexEntry(id: resolvedID,
                                 name: tables.engineName(id: resolvedID) ?? catalogued?.name ?? wiki?.name ?? name,
                                 rarity: tables.engines[resolvedID]?.rarity ?? catalogued?.rarity,
                                 specialty: catalogued?.specialty, iconURL: catalogued?.icon ?? wiki?.iconURL,
                                 baseATK: baseATK, secondaryStat: secondaryStat,
                                 passiveName: passiveName, passives: passives, savedAt: cached?.fetchedAt,
                                 refinementLabels: wiki?.refinementLabels, flavor: wiki?.flavor, lore: wiki?.lore)
    }

    private func discSet(id: Int?, name: String) async throws -> DriveDiscCodexEntry? {
        let tables = await identity.tables
        let catalogIcon = id.flatMap(catalog.discSet)?.iconURL.flatMap(CompanionURL.https)
        let cached = try await detail(named: name, expectedID: id, category: .driveDiscs, needsIcon: catalogIcon == nil)
        let wiki = cached?.value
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
                                   iconURL: catalogIcon ?? wiki?.iconURL, domain: domain, savedAt: cached?.fetchedAt,
                                   flavor: wiki?.flavor, partitions: wiki?.partitions)
    }

    private func detail(named name: String, expectedID: Int?, category: WikiGearCategory,
                        needsIcon: Bool) async throws -> CompanionCache<WikiGearDetail>.Entry? {
        let title = Self.wikiTitle(name)
        guard !title.isEmpty else { return nil }
        let wiki = self.wiki
        let key = "\(wiki.apiURL.absoluteString)|\(category.rawValue)|\(title)|\(needsIcon)"
        let result: CompanionCache<WikiGearDetail>.Entry
        do {
            result = try await detailCache.entry(for: key) {
                guard let page = try await wiki.article(title),
                      let box = WikiTemplateParser.templates(in: page.markup, named: category.infobox).first
                else { throw CatalogError.malformed }
                if let expectedID, let actualID = box["id"].flatMap(Int.init), actualID != expectedID {
                    throw CatalogError.malformed
                }
                var detail = WikiGearDetail(box: box, title: page.title, iconURL: nil, category: category)
                guard detail.hasContent else { throw CatalogError.malformed }
                let descriptions = WikiTemplateParser.templates(in: page.markup, named: "Description")
                detail.flavor = descriptions.first.flatMap(WikiLore.init)
                let sections = EncounterWikiMarkup.sections(in: page.markup)
                if category == .wEngines {
                    detail.lore = sections.first { $0.heading.caseInsensitiveCompare("Description") == .orderedSame }
                        .flatMap { WikiLore(markup: $0.body) }
                    if detail.flavor == detail.lore { detail.flavor = nil }
                } else {
                    detail.partitions = sections.compactMap { section in
                        guard section.heading.lowercased().hasPrefix("partition ") else { return nil }
                        let text = WikiTemplateParser.structured(section.body)
                        guard !text.text.isEmpty else { return nil }
                        return DriveDiscCodexEntry.Partition(title: section.heading, text: text)
                    }
                }
                if needsIcon, let file = box["image"], !file.isEmpty {
                    detail.iconURL = try? await wiki.imageURL(file)
                }
                return detail
            }
        } catch {
            try Task.checkCancellation()
            return nil
        }
        try Task.checkCancellation()
        if let expectedID, let actualID = result.value.id, actualID != expectedID { return nil }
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

private enum WikiGearCategory: String {
    case wEngines = "W-Engines"
    case driveDiscs = "Drive_Discs"

    var infobox: String {
        switch self {
        case .wEngines: "W-Engine Infobox"
        case .driveDiscs: "Drive Disc Infobox"
        }
    }
}

private struct WikiGearDetail: Codable, Sendable {
    enum Content: Codable, Sendable {
        case engine(String?, [WEngineRefinement: WEngineCodexEntry.Passive],
                    baseATK: ClosedRange<Int>?, secondaryStat: WEngineCodexEntry.SecondaryStat?)
        case disc(StructuredMechanic, StructuredMechanic, DiscSet.CleanupDomain?)
    }

    let id: Int?
    let name: String
    var iconURL: URL?
    let content: Content
    var refinementLabels: [Int: String]?
    var flavor: WikiLore?
    var lore: WikiLore?
    var partitions: [DriveDiscCodexEntry.Partition]?

    var hasContent: Bool {
        switch content {
        case .engine(let passiveName, let passives, let baseATK, let secondaryStat):
            passiveName != nil || !passives.isEmpty || baseATK != nil || secondaryStat != nil
        case .disc(let twoPiece, let fourPiece, let domain):
            !twoPiece.text.isEmpty || !fourPiece.text.isEmpty || domain != nil
        }
    }

    init(box: WikiTemplateParser.Template, title: String, iconURL: URL?, category: WikiGearCategory) {
        id = box["id"].flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
        name = Self.label(box["name"] ?? box["title"]) ?? title
        self.iconURL = iconURL
        switch category {
        case .wEngines:
            let passives = Self.passives(in: box)
            content = .engine(Self.label(box["effect_name"]), passives,
                              baseATK: Self.baseATK(box["base_stat"]), secondaryStat: Self.secondaryStat(in: box))
            let variables = Set(passives.values.flatMap { $0.values.keys })
            refinementLabels = variables.reduce(into: [:]) { labels, variable in
                labels[variable] = Self.label(box["eff_att\(variable)"])
            }
        case .driveDiscs:
            let two = WikiTemplateParser.structured(box["2pcBonus"] ?? "")
            let four = WikiTemplateParser.structured(box["4pcBonus"] ?? "")
            let domain = Self.label(box["source1"]).map(DiscSet.CleanupDomain.init(rawValue:))
            content = .disc(two, four, domain)
        }
    }

    private static func baseATK(_ markup: String?) -> ClosedRange<Int>? {
        guard let stat = statRange(markup), !stat.isPercent,
              let lower = Int(exactly: stat.values.lowerBound), let upper = Int(exactly: stat.values.upperBound)
        else { return nil }
        return lower...upper
    }

    private static func secondaryStat(in box: WikiTemplateParser.Template) -> WEngineCodexEntry.SecondaryStat? {
        guard let name = label(box["adv_stat_name"]), let stat = statRange(box["adv_stat"]) else { return nil }
        return .init(name: name, values: stat.values, isPercent: stat.isPercent)
    }

    private static func statRange(_ markup: String?) -> (values: ClosedRange<Double>, isPercent: Bool)? {
        let pattern = /([0-9]+(?:\.[0-9]+)?)\s*(%)?(?:\s*[-–—]\s*([0-9]+(?:\.[0-9]+)?)\s*(%)?)?/
        guard let text = label(markup), let match = text.wholeMatch(of: pattern),
              let lower = Double(match.1), let upper = Double(match.3 ?? match.1),
              lower.isFinite, upper.isFinite, lower <= upper,
              match.3 == nil || match.2 == nil || match.4 != nil
        else { return nil }
        return (lower...upper, match.2 != nil || match.4 != nil)
    }

    private static func passives(in box: WikiTemplateParser.Template) -> [WEngineRefinement: WEngineCodexEntry.Passive] {
        guard let effect = box["effect"], !effect.isEmpty else { return [:] }
        let token = /\(var([1-9][0-9]*)\)/
        let variables = Set(effect.matches(of: token).map { String($0.1) })
        return Dictionary(WEngineRefinement.allCases.map { rank in
            let values = variables.reduce(into: [Int: String]()) { values, variable in
                guard let number = Int(variable) else { return }
                values[number] = Self.label(box["eff_var\(variable)_u\(rank.rawValue)"])
            }
            let mechanic = WikiTemplateParser.structured(effect, variables: values)
            return (rank, WEngineCodexEntry.Passive(mechanic: mechanic, values: values))
        }, uniquingKeysWith: { _, latest in latest })
    }

    private static func label(_ markup: String?) -> String? {
        let text = WikiTemplateParser.structured(markup ?? "").text
        return text.isEmpty ? nil : text
    }
}

private final class IdentityRefresh: Sendable {
    private struct Waiter: Sendable {
        let id: UUID
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct State {
        var attachedWaiters = 1
        var cancelled = false
        var finished = false
        var waiters: [Waiter] = []
        var task: Task<Void, Never>?
    }

    private enum AwaitAction: Sendable {
        case resume
        case cancel(becameCancelled: Bool, task: Task<Void, Never>?)
        case queued
    }

    let id: UUID
    private let state: Mutex<State>
    private let onCancelLastWaiter: @Sendable () -> Void

    init(
        id: UUID,
        operation: @escaping @Sendable () async -> Void,
        onCancelLastWaiter: @escaping @Sendable () -> Void
    ) {
        self.id = id
        self.state = Mutex(State())
        self.onCancelLastWaiter = onCancelLastWaiter
        let task = Task { [self] in
            await operation()
            self.finish()
        }
        let shouldCancel = state.withLock { current -> Bool in
            if !current.finished {
                current.task = task
            }
            return current.cancelled
        }
        if shouldCancel {
            task.cancel()
        }
    }

    var waiterCount: Int {
        state.withLock { $0.attachedWaiters }
    }

    func attach() -> Bool {
        state.withLock { current in
            guard !current.cancelled, !current.finished else { return false }
            current.attachedWaiters += 1
            return true
        }
    }

    func wait() async {
        let waiterID = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let action = state.withLock { current -> AwaitAction in
                    if Task.isCancelled {
                        let wasCancelled = current.cancelled
                        let task = Self.detachLocked(&current)
                        return .cancel(becameCancelled: !wasCancelled && current.cancelled, task: task)
                    }
                    if current.finished {
                        current.attachedWaiters = max(0, current.attachedWaiters - 1)
                        return .resume
                    }
                    current.waiters.append(Waiter(id: waiterID, continuation: continuation))
                    return .queued
                }
                switch action {
                case .resume:
                    continuation.resume()
                case .cancel(let becameCancelled, let taskToCancel):
                    taskToCancel?.cancel()
                    if becameCancelled {
                        onCancelLastWaiter()
                    }
                    continuation.resume()
                case .queued:
                    break
                }
            }
        } onCancel: {
            let (continuation, becameCancelled, taskToCancel) = state.withLock { current -> (CheckedContinuation<Void, Never>?, Bool, Task<Void, Never>?) in
                guard let index = current.waiters.firstIndex(where: { $0.id == waiterID }) else {
                    return (nil, false, nil)
                }
                let removed = current.waiters.remove(at: index).continuation
                let wasCancelled = current.cancelled
                let task = Self.detachLocked(&current)
                return (removed, !wasCancelled && current.cancelled, task)
            }
            taskToCancel?.cancel()
            if becameCancelled {
                onCancelLastWaiter()
            }
            continuation?.resume()
        }
    }

    private static func detachLocked(_ current: inout State) -> Task<Void, Never>? {
        current.attachedWaiters = max(0, current.attachedWaiters - 1)
        guard current.attachedWaiters == 0, !current.cancelled, !current.finished else {
            return nil
        }
        current.cancelled = true
        return current.task
    }

    private func finish() {
        let pending = state.withLock { current -> [Waiter] in
            current.finished = true
            current.task = nil
            let copy = current.waiters
            current.waiters.removeAll()
            return copy
        }
        for waiter in pending {
            waiter.continuation.resume()
        }
    }
}
