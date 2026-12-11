import Foundation
import StationCore
import StationDesignKit

nonisolated public struct CodexQuery: Hashable, Sendable {
    public var text = ""
    public var weakness: Attribute?
    public var specialty: Specialty?
    public var rarity: Rarity?

    public init(text: String = "", weakness: Attribute? = nil, specialty: Specialty? = nil, rarity: Rarity? = nil) {
        self.text = text
        self.weakness = weakness
        self.specialty = specialty
        self.rarity = rarity
    }

    public var isFiltered: Bool {
        weakness != nil || specialty != nil || rarity != nil
    }
}

public struct CodexBoard: Hashable, Sendable {
    /// One weakness (negative) or resistance (positive) percentage from the boss's first phase.
    public struct ResChip: Hashable, Sendable {
        public let attribute: Attribute
        public let percent: Int
    }

    public struct BossRow: Hashable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let shortName: String
        public let art: URL?
        public let faction: String?
        public let tier: String?
        public let weaknesses: [Attribute]
        public let resistances: [Attribute]
        public let resChips: [ResChip]
        public let suggestedSpecialty: Specialty?
        public let stunDuration: TimeInterval?
        public let stunMultiplier: Double?
        public let isInCurrentCycle: Bool
        public let isAdversity: Bool
        public let hasZeroResData: Bool
        public let recordedRunsCount: Int
        /// The trial's place in the current cycle; nil for Adversity and for bosses outside the cycle.
        public let stageNumber: Int?
        public let level: Int?
        /// Stars from this cycle's run, once the account has one on record.
        public let stars: Int?
        /// Phase one HP from the boss intel.
        public let hp: Int?

        public var showsAllResZero: Bool {
            weaknesses.isEmpty && resistances.isEmpty && hasZeroResData
        }
    }

    public struct WEngineRow: Hashable, Identifiable, Sendable {
        public let id: Int
        public let name: String
        public let rarity: Rarity
        public let specialty: Specialty
        public let icon: URL?
        public let signatureAgentName: String?
        public let equippedCount: Int
        /// The one agent wearing it and their refinement; nil when none or several do.
        public let wearerName: String?
        public let refinement: Int?
        public let baseATK: ClosedRange<Int>?
        public let secondaryStat: WEngineCodexEntry.SecondaryStat?
        /// The Lv 60 second stat from the Enka tables, for an engine the wiki hasn't described yet.
        public var tableSecondary: StatAmount?
    }

    public struct DriveDiscRow: Hashable, Identifiable, Sendable {
        public let id: Int
        public let name: String
        public let twoPieceText: String
        public let domainName: String
        public let partnerName: String?
        public let icon: URL?
        public let equippedCount: Int
        /// The one agent wearing the set; nil when none or several do.
        public let wearerName: String?
        public var twoPieceStat: StatAmount?
        /// The flat official face, fetched at runtime.
        public var face: URL?
    }

    public struct BangbooRow: Hashable, Identifiable, Sendable {
        public let id: String
        public let catalogID: Int?
        public let name: String
        public let rarity: Rarity
        public let attribute: Attribute?
        public let faction: String?
        public let art: URL?
        public let ownedLevel: Int?
        public let ownedRank: Int?
    }

    public struct AgentRow: Hashable, Identifiable, Sendable {
        public let id: AgentID
        public let name: String
        public let referenceName: String
        public let attribute: Attribute
        public let specialty: Specialty
        public let faction: String?
        public let art: URL?
        public var rarity: Rarity?
        public var subAttribute: CatalogAgent.SubAttribute?
        public var portrait: URL?
        public var face: AgentArtFace?
        public var owned: OwnedAgent?
    }

    public struct OwnedAgent: Hashable, Sendable {
        public let level: Int
        public let mindscape: Int
    }

    /// An agent the catalog lists as coming; one already released and in the catalog keeps its art.
    public struct ComingRow: Hashable, Identifiable, Sendable {
        public var id: String { name }
        public let name: String
        public let agentID: AgentID?
        public let rarity: Rarity?
        public let attribute: Attribute?
        public let faction: String?
        public let portrait: URL?
        public let face: AgentArtFace?
    }

    /// The live Deadly Assault cycle and the account's runs in it.
    public struct Cycle: Hashable, Sendable {
        public let brief: DeadlyAssaultCycleBrief
        public let buffIcons: [URL?]
        public let stars: Int?
        public let score: Int?

        public var startsAt: Date { brief.startsAt }
        public var endsAt: Date { brief.endsAt }

        public static func == (lhs: Cycle, rhs: Cycle) -> Bool {
            (lhs.brief, lhs.buffIcons, lhs.stars, lhs.score) == (rhs.brief, rhs.buffIcons, rhs.stars, rhs.score)
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(brief.cycleId)
            hasher.combine(buffIcons)
            hasher.combine(stars)
            hasher.combine(score)
        }
    }

    enum Rows {
        case bosses([BossRow])
        case wEngines([WEngineRow])
        case driveDiscs([DriveDiscRow])
        case bangboos([BangbooRow])
        case agents([AgentRow])
    }

    public let bosses: [BossRow]
    public let wEngines: [WEngineRow]
    public let driveDiscs: [DriveDiscRow]
    public let bangboos: [BangbooRow]
    public let agents: [AgentRow]
    public let coming: [ComingRow]
    public let cycle: Cycle?
    public let region: ServerRegion
    public let currentCycleBuffCount: Int
    public let isOffline: Bool

    struct Input: Equatable {
        let catalog: PublicCatalog
        let roster: AgentRoster
        let currentBrief: DeadlyAssaultCycleBrief?
        let recentBriefs: [DeadlyAssaultCycleBrief]
        let bossIntel: [String: BossIntel]
        let engineIntel: [Int: WEngineCodexEntry]
        let discIntel: [Int: DriveDiscCodexEntry]
        let assaultCycles: [AssaultCycle]
        let facts: CodexBoardFacts
        let remoteArt: Bool
        let isOffline: Bool
        let region: ServerRegion

        init(_ inputs: PublicInputs) {
            catalog = inputs.catalog
            roster = inputs.roster ?? AgentRoster()
            currentBrief = inputs.companion.currentAssaultBrief
            recentBriefs = inputs.companion.recentAssaultBriefs
            bossIntel = inputs.companion.bossesByKey
            engineIntel = inputs.companion.wEnginesByID
            discIntel = inputs.companion.driveDiscsByID
            assaultCycles = inputs.uid.map { inputs.archive.endgame.assaultCycles(of: $0).map(\.cycle) } ?? []
            facts = CodexBoardFacts(catalog: catalog, roster: roster, currentCycle: currentBrief,
                                    bossIntel: bossIntel.values.sorted { $0.name < $1.name }, engineIntel: engineIntel,
                                    archive: inputs.archive.endgame, uid: inputs.uid)
            remoteArt = inputs.remoteArt
            isOffline = inputs.isOffline || inputs.companion.isOffline
            region = inputs.region
        }
    }

    public init(_ inputs: PublicInputs) {
        self.init(Input(inputs))
    }

    init(_ input: Input) {
        isOffline = input.isOffline
        currentCycleBuffCount = input.currentBrief?.selectableBuffs.count ?? 0
        bosses = Self.buildBosses(input)
        wEngines = Self.buildWEngines(input)
        driveDiscs = Self.buildDriveDiscs(input)
        bangboos = Self.buildBangboos(catalog: input.catalog, roster: input.roster, remoteArt: input.remoteArt)
        agents = Self.buildAgents(input)
        coming = Self.buildComing(input)
        cycle = Self.buildCycle(input)
        region = input.region
    }

    public func filteredBosses(_ query: CodexQuery) -> [BossRow] {
        if query.text.isEmpty, query.weakness == nil, query.specialty == nil { return bosses }
        return bosses.filter { row in
            let matchesText = query.text.isEmpty
                || row.name.localizedStandardContains(query.text)
                || (row.faction?.localizedStandardContains(query.text) ?? false)
                || (row.tier?.localizedStandardContains(query.text) ?? false)
            let matchesWeakness = query.weakness.map { row.weaknesses.contains($0) } ?? true
            let matchesSpecialty = query.specialty.map { row.suggestedSpecialty == $0 } ?? true
            return matchesText && matchesWeakness && matchesSpecialty
        }
    }

    public func filteredWEngines(_ query: CodexQuery) -> [WEngineRow] {
        if query.text.isEmpty, query.specialty == nil, query.rarity == nil { return wEngines }
        return wEngines.filter { row in
            let matchesText = query.text.isEmpty
                || row.name.localizedStandardContains(query.text)
                || row.specialty.rawValue.localizedStandardContains(query.text)
                || (row.signatureAgentName?.localizedStandardContains(query.text) ?? false)
            let matchesSpecialty = query.specialty.map { row.specialty == $0 } ?? true
            let matchesRarity = query.rarity.map { row.rarity == $0 } ?? true
            return matchesText && matchesSpecialty && matchesRarity
        }
    }

    public func filteredDriveDiscs(_ query: CodexQuery) -> [DriveDiscRow] {
        if query.text.isEmpty { return driveDiscs }
        return driveDiscs.filter { row in
            row.name.localizedStandardContains(query.text)
                || row.domainName.localizedStandardContains(query.text)
                || row.twoPieceText.localizedStandardContains(query.text)
                || (row.partnerName?.localizedStandardContains(query.text) ?? false)
        }
    }

    public func filteredBangboos(_ query: CodexQuery) -> [BangbooRow] {
        if query.text.isEmpty, query.weakness == nil, query.rarity == nil { return bangboos }
        return bangboos.filter { row in
            let matchesText = query.text.isEmpty
                || row.name.localizedStandardContains(query.text)
                || (row.faction?.localizedStandardContains(query.text) ?? false)
            let matchesElement = query.weakness.map { row.attribute == $0 } ?? true
            let matchesRarity = query.rarity.map { row.rarity == $0 } ?? true
            return matchesText && matchesElement && matchesRarity
        }
    }

    public func filteredAgents(_ query: CodexQuery) -> [AgentRow] {
        if query.text.isEmpty { return agents }
        return agents.filter { row in
            row.name.localizedStandardContains(query.text)
                || row.referenceName.localizedStandardContains(query.text)
                || (row.faction?.localizedStandardContains(query.text) ?? false)
        }
    }

    public func readout(category: CodexCategory, query: CodexQuery) -> String {
        selection(category: category, query: query).readout
    }

    func selection(category: CodexCategory, query: CodexQuery) -> (rows: Rows, readout: String) {
        let hasText = !query.text.isEmpty
        let isFiltered = hasText || query.isFiltered
        switch category {
        case .bosses:
            let rows = filteredBosses(query)
            if isFiltered { return (.bosses(rows), "\(rows.count) OF \(bosses.count) BOSSES") }
            let inCycle = bosses.count(where: \.isInCurrentCycle)
            let readout = inCycle > 0 ? "\(bosses.count) BOSSES · \(inCycle) THIS CYCLE" : "\(bosses.count) BOSSES"
            return (.bosses(rows), readout)
        case .wEngines:
            let rows = filteredWEngines(query)
            let readout = isFiltered ? "\(rows.count) OF \(wEngines.count) W-ENGINES" : "\(wEngines.count) W-ENGINES"
            return (.wEngines(rows), readout)
        case .driveDiscs:
            let rows = filteredDriveDiscs(query)
            let readout = hasText ? "\(rows.count) OF \(driveDiscs.count) DISC SETS" : "\(driveDiscs.count) DISC SETS"
            return (.driveDiscs(rows), readout)
        case .bangboos:
            let rows = filteredBangboos(query)
            let readout = isFiltered ? "\(rows.count) OF \(bangboos.count) BANGBOOS" : "\(bangboos.count) BANGBOOS"
            return (.bangboos(rows), readout)
        case .agents:
            let rows = filteredAgents(query)
            let readout = hasText ? "\(rows.count) OF \(agents.count) AGENTS" : "\(agents.count) AGENTS"
            return (.agents(rows), readout)
        }
    }

    private static func buildBosses(_ input: Input) -> [BossRow] {
        var orderedKeys: [String] = []
        var namesByKey: [String: String] = [:]

        func bossKey(_ name: String) -> String {
            CodexKey.normalize(input.catalog.endgame.boss(named: name)?.name ?? name)
        }

        @discardableResult
        func register(_ name: String) -> String {
            let key = bossKey(name)
            guard !key.isEmpty else { return "" }
            if namesByKey[key] == nil {
                orderedKeys.append(key)
                namesByKey[key] = name
            }
            return key
        }

        let currentStages = input.currentBrief?.stages ?? []
        var currentStageByKey: [String: DeadlyAssaultStageBrief] = [:]
        for stage in currentStages {
            let key = register(stage.bossName)
            if !key.isEmpty, currentStageByKey[key] == nil {
                currentStageByKey[key] = stage
            }
        }

        var catalogBossByKey: [String: CatalogEndgame.Boss] = [:]
        for boss in input.catalog.endgame.bosses {
            let key = register(boss.name)
            if !key.isEmpty, catalogBossByKey[key] == nil {
                catalogBossByKey[key] = boss
            }
        }

        var recentStageByKey: [String: DeadlyAssaultStageBrief] = [:]
        for cycle in input.recentBriefs {
            for stage in cycle.stages {
                let key = register(stage.bossName)
                if !key.isEmpty, recentStageByKey[key] == nil {
                    recentStageByKey[key] = stage
                }
            }
        }

        var intelByKey = input.bossIntel
        for intel in input.bossIntel.values.sorted(by: { $0.name < $1.name }) {
            let nameKey = register(intel.name)
            if !nameKey.isEmpty, intelByKey[nameKey] == nil {
                intelByKey[nameKey] = intel
            }
            let wikiKey = CodexKey.normalize(intel.wikiTitle)
            if !wikiKey.isEmpty, intelByKey[wikiKey] == nil {
                intelByKey[wikiKey] = intel
            }
        }

        var runCountsByKey: [String: Int] = [:]
        var runArtByKey: [String: URL] = [:]
        func recordRun(_ run: AssaultCycle.Run) {
            let key = register(run.boss)
            guard !key.isEmpty else { return }
            runCountsByKey[key, default: 0] += 1
            if runArtByKey[key] == nil, let art = run.portraitURL {
                runArtByKey[key] = art
            }
        }
        for cycle in input.assaultCycles {
            for run in cycle.runs { recordRun(run) }
            for run in cycle.hardChallenges { recordRun(run) }
        }

        let factsByKey = Dictionary(input.facts.bosses.map { (bossKey($0.name), $0) }, uniquingKeysWith: { first, _ in first })

        return orderedKeys.compactMap { key -> BossRow? in
            guard let fallbackName = namesByKey[key] else { return nil }
            let facts = factsByKey[key]
            let intel = intelByKey[key]
            let stage = currentStageByKey[key]
            let recentStage = recentStageByKey[key]
            let catalogBoss = catalogBossByKey[key]

            let name = intel?.name ?? stage?.bossName ?? catalogBoss?.name ?? fallbackName
            let shortName = catalogBoss?.shortName ?? name
            let weaknesses = firstNonEmpty(stage?.weaknesses, intel?.weaknesses, recentStage?.weaknesses, catalogBoss?.weaknesses)
            let resistances = firstNonEmpty(stage?.resistances, intel?.resistances, recentStage?.resistances, [])
            let phase = intel?.phases.first
            let percents = phase?.elementalResistances ?? [:]
            let resChips = weaknesses.map { ResChip(attribute: $0, percent: Int((percents[$0] ?? -20).rounded())) }
                + resistances.map { ResChip(attribute: $0, percent: Int((percents[$0] ?? 20).rounded())) }
            let hasZeroResData = intel != nil || stage != nil || recentStage != nil || catalogBoss != nil
            let artURL: URL? = if input.remoteArt {
                input.catalog.bossPortrait(named: name, intel: intel, recordedArt: runArtByKey[key])
            } else {
                nil
            }
            return BossRow(
                id: key,
                name: name,
                shortName: shortName,
                art: artURL,
                faction: intel?.faction,
                tier: intel?.tier,
                weaknesses: weaknesses,
                resistances: resistances,
                resChips: resChips,
                suggestedSpecialty: stage?.suggestedSpecialty ?? recentStage?.suggestedSpecialty,
                stunDuration: phase?.stunDuration,
                stunMultiplier: phase?.stunMultiplier,
                isInCurrentCycle: stage != nil,
                isAdversity: stage?.mode == .adversity,
                hasZeroResData: hasZeroResData,
                recordedRunsCount: runCountsByKey[key, default: 0],
                stageNumber: facts?.stageNumber,
                level: facts?.level,
                stars: facts?.stars,
                hp: facts?.hp
            )
        }
    }

    private static func buildAgents(_ input: Input) -> [AgentRow] {
        let catalog = input.catalog
        let owned = Dictionary((input.roster.agents?.value ?? []).map { ($0.id, OwnedAgent(level: $0.level, mindscape: $0.mindscape)) },
                               uniquingKeysWith: { first, _ in first })
        return catalog.agents.map { agent in
            AgentRow(id: agent.id, name: agent.name, referenceName: agent.fullName, attribute: agent.attribute,
                     specialty: agent.specialty, faction: agent.faction, art: input.remoteArt ? agent.circleIcon : nil,
                     rarity: agent.rarity, subAttribute: agent.subAttribute,
                     portrait: input.remoteArt ? agent.portrait : nil,
                     face: input.remoteArt ? catalog.artFace(for: agent.id) : nil, owned: owned[agent.id])
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Catalog order, except that an agent already in the catalog, with art to show, leads.
    private static func buildComing(_ input: Input) -> [ComingRow] {
        let catalog = input.catalog
        let rows = catalog.coming.map { entry in
            let agent = entry.agentID.flatMap(catalog.agent) ?? catalog.agent(named: entry.name)
            return ComingRow(name: entry.name, agentID: agent?.id, rarity: entry.rarity ?? agent?.rarity,
                             attribute: entry.attribute ?? agent?.attribute, faction: entry.faction ?? agent?.faction,
                             portrait: input.remoteArt ? agent?.portrait : nil,
                             face: input.remoteArt ? agent.flatMap { catalog.artFace(for: $0.id) } : nil)
        }
        return rows.filter { $0.agentID != nil } + rows.filter { $0.agentID == nil }
    }

    private static func buildCycle(_ input: Input) -> Cycle? {
        guard let brief = input.currentBrief else { return nil }
        let played = input.assaultCycles.first { brief.startsAt <= $0.opens && $0.opens < brief.endsAt }
        let runs = (played?.runs ?? []) + (played?.hardChallenges ?? [])
        return Cycle(brief: brief,
                     buffIcons: brief.selectableBuffs.map { input.remoteArt ? $0.iconURL : nil },
                     stars: runs.isEmpty ? nil : runs.reduce(0) { $0 + $1.stars },
                     score: runs.isEmpty ? nil : runs.reduce(0) { $0 + $1.score })
    }

    private static func buildWEngines(_ input: Input) -> [WEngineRow] {
        let factsByID = Dictionary(input.facts.wEngines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let agentNameByID = Dictionary(input.catalog.agents.map { ($0.id, $0.name) },
                                       uniquingKeysWith: { first, _ in first })
        return input.catalog.wEngines
            .sorted { ($0.rarity, $1.name) > ($1.rarity, $0.name) }
            .map { engine in
                let detail = input.engineIntel[engine.id]
                let signatureName = engine.signatureAgent.flatMap { agentNameByID[$0] }
                let facts = factsByID[engine.id]
                return WEngineRow(
                    id: engine.id,
                    name: detail?.name ?? engine.name,
                    rarity: detail?.rarity ?? engine.rarity,
                    specialty: detail?.specialty ?? engine.specialty,
                    icon: input.remoteArt ? (detail?.iconURL ?? engine.icon) : nil,
                    signatureAgentName: signatureName,
                    equippedCount: facts?.equippedCount ?? 0,
                    wearerName: facts?.primaryWearerName,
                    refinement: facts?.primaryRefinement,
                    baseATK: facts?.baseATK,
                    secondaryStat: detail?.secondaryStat,
                    tableSecondary: EnkaTables.bundled.engineMaxLevelStats(id: engine.id)?.secondary
                )
            }
    }

    private static func buildDriveDiscs(_ input: Input) -> [DriveDiscRow] {
        let factsByID = Dictionary(input.facts.driveDiscs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let setsByDomain = Dictionary(grouping: input.catalog.discSets, by: \.routineCleanup)
        return input.catalog.discSets
            .sorted { $0.name < $1.name }
            .map { set in
                let detail = input.discIntel[set.id]
                let domain = detail?.domain ?? set.routineCleanup
                let partner = (setsByDomain[domain] ?? []).first { $0.id != set.id }
                    ?? (setsByDomain[set.routineCleanup] ?? []).first { $0.id != set.id }
                let twoPiece = detail.flatMap { $0.twoPiece.text.isEmpty ? nil : $0.twoPiece.text } ?? set.twoPiece.text
                return DriveDiscRow(
                    id: set.id,
                    name: detail?.name ?? set.name,
                    twoPieceText: twoPiece,
                    domainName: domain.rawValue,
                    partnerName: partner?.name,
                    icon: input.remoteArt ? detail?.iconURL : nil,
                    equippedCount: factsByID[set.id]?.equippedCount ?? 0,
                    wearerName: factsByID[set.id]?.primaryWearerName,
                    twoPieceStat: detail?.twoPieceStat ?? set.twoPiece.stat,
                    face: input.remoteArt ? DiscFace.url(for: set, detail: detail, size: DeckStyle.object) : nil
                )
            }
    }

    private static func buildBangboos(catalog: PublicCatalog, roster: AgentRoster, remoteArt: Bool) -> [BangbooRow] {
        let ownedBangboos = roster.bangboos?.value ?? []
        let keepHigher: (HoYoLABBangboo, HoYoLABBangboo) -> HoYoLABBangboo = { lhs, rhs in
            (lhs.level, lhs.rank) >= (rhs.level, rhs.rank) ? lhs : rhs
        }
        let ownedByID = Dictionary(ownedBangboos.map { ($0.id, $0) }, uniquingKeysWith: keepHigher)
        let ownedByName = Dictionary(ownedBangboos.map { (CodexKey.normalize($0.name), $0) }, uniquingKeysWith: keepHigher)
        return catalog.bangboos
            .sorted { ($0.rarity, $1.name) > ($1.rarity, $0.name) }
            .map { bangboo in
                let owned = bangboo.id.flatMap { ownedByID[$0] } ?? ownedByName[CodexKey.normalize(bangboo.name)]
                return BangbooRow(
                    id: bangboo.id.map(String.init) ?? CodexKey.normalize(bangboo.name),
                    catalogID: bangboo.id,
                    name: bangboo.name,
                    rarity: bangboo.rarity,
                    attribute: bangboo.attribute,
                    faction: bangboo.faction,
                    art: remoteArt ? bangboo.portrait : nil,
                    ownedLevel: owned?.level,
                    ownedRank: owned?.rank
                )
            }
    }

    private static func firstNonEmpty(_ candidates: [Attribute]?...) -> [Attribute] {
        for candidate in candidates {
            if let candidate, !candidate.isEmpty { return candidate }
        }
        return []
    }
}

public struct BossDossierBoard: Equatable, Sendable {
    public struct ResistanceRow: Hashable, Identifiable, Sendable {
        public let attribute: Attribute
        public let percent: Double

        public var id: String { attribute.rawValue }
        public var clampedFraction: Double {
            min(max(percent / 40.0, -1), 1)
        }
    }

    public struct RunEntry: Hashable, Identifiable, Sendable {
        public let id: String
        public let cycleID: Int
        public let opens: Date
        public let closes: Date
        public let stars: Int
        public let score: Int
        public let isAdversity: Bool
        public let buffs: [AssaultCycle.Buff]
        public let lineup: EndgameLineup?
    }

    public let bossName: String
    public let art: URL?
    public let weaknesses: [Attribute]
    public let resistances: [Attribute]
    public let intel: BossIntel?
    public let cycleBrief: DeadlyAssaultCycleBrief?
    public let stageBrief: DeadlyAssaultStageBrief?
    public let runs: [RunEntry]
    public let offlineSavedAt: Date?
    public let isLoadingIntel: Bool

    public init(_ inputs: PublicInputs, bossName: String, cycleId: String? = nil) {
        func bossKey(_ name: String) -> String {
            CodexKey.normalize(inputs.catalog.endgame.boss(named: name)?.name ?? name)
        }
        let key = bossKey(bossName)
        let companion = inputs.companion
        let intel = companion.bossIntel(named: bossName)
        let matchedStage = companion.stageBrief(for: bossName, cycleId: cycleId)
        let catalogBoss = inputs.catalog.endgame.boss(named: bossName)
        let lineups = EndgameLineups(inputs)
        let archiveCycles = inputs.uid.map { inputs.archive.endgame.assaultCycles(of: $0).map(\.cycle) } ?? []

        var runEntries: [RunEntry] = []
        var runArt: URL?
        for cycle in archiveCycles.sorted(by: { ($0.opens, $0.id) > ($1.opens, $1.id) }) {
            for (index, run) in cycle.runs.enumerated() where bossKey(run.boss) == key {
                if runArt == nil { runArt = run.portraitURL }
                runEntries.append(RunEntry(
                    id: "\(cycle.id)-trial-\(index)",
                    cycleID: cycle.id,
                    opens: cycle.opens,
                    closes: cycle.closes,
                    stars: run.stars,
                    score: run.score,
                    isAdversity: false,
                    buffs: run.buffs,
                    lineup: run.team.map(lineups.lineup)
                ))
            }
            for (index, run) in cycle.hardChallenges.enumerated() where bossKey(run.boss) == key {
                if runArt == nil { runArt = run.portraitURL }
                runEntries.append(RunEntry(
                    id: "\(cycle.id)-adversity-\(index)",
                    cycleID: cycle.id,
                    opens: cycle.opens,
                    closes: cycle.closes,
                    stars: run.stars,
                    score: run.score,
                    isAdversity: true,
                    buffs: run.buffs,
                    lineup: run.team.map(lineups.lineup)
                ))
            }
        }

        self.bossName = intel?.name ?? matchedStage?.stage.bossName ?? catalogBoss?.name ?? bossName
        self.art = inputs.remoteArt ? inputs.catalog.bossPortrait(named: bossName, intel: intel, recordedArt: runArt) : nil
        self.intel = intel
        self.cycleBrief = matchedStage?.cycle ?? companion.assaultBrief(cycleId: cycleId)
        self.stageBrief = matchedStage?.stage
        let mergedWeaknesses = [matchedStage?.stage.weaknesses, intel?.weaknesses, catalogBoss?.weaknesses]
            .compactMap { $0 }.first { !$0.isEmpty } ?? []
        let mergedResistances = [matchedStage?.stage.resistances, intel?.resistances]
            .compactMap { $0 }.first { !$0.isEmpty } ?? []
        self.weaknesses = mergedWeaknesses
        self.resistances = mergedResistances
        self.runs = runEntries
        self.isLoadingIntel = companion.loadingBossKeys.contains(key)
        let isOffline = inputs.isOffline || companion.isOffline
        let savedAt = [intel?.savedAt, matchedStage?.cycle.savedAt, companion.currentAssaultBrief?.savedAt]
            .compactMap { $0 }.min()
        self.offlineSavedAt = isOffline ? savedAt : nil
    }

    public func showsHeroSignalStrip(on tab: BossDossierTab) -> Bool {
        tab != .bossIntel
    }

    public var allResZero: Bool {
        weaknesses.isEmpty && resistances.isEmpty && (intel != nil || stageBrief != nil)
    }

    public var phases: [BossPhaseStats] { intel?.phases ?? [] }

    public func resistanceRows(phaseIndex: Int) -> [ResistanceRow] {
        let phase = phases.indices.contains(phaseIndex) ? phases[phaseIndex] : phases.first
        let map = phase?.elementalResistances ?? [:]
        var attributes: [Attribute] = [.physical, .fire, .ice, .electric, .ether]
        if map[.wind] != nil || weaknesses.contains(.wind) || resistances.contains(.wind) {
            attributes.append(.wind)
        }
        return attributes.map { attribute in
            let fallback: Double = weaknesses.contains(attribute) ? -20 : resistances.contains(attribute) ? 20 : 0
            return ResistanceRow(attribute: attribute, percent: map[attribute] ?? fallback)
        }
    }

    public var primaryStun: (duration: TimeInterval?, multiplier: Double?) {
        let phase = phases.first
        return (phase?.stunDuration, phase?.stunMultiplier)
    }
}

public struct WEngineInspectBoard: Hashable, Sendable {
    public struct Wearer: Hashable, Identifiable, Sendable {
        public let id: AgentID
        public let name: String
        public let attribute: Attribute?
        public let art: URL?
        public let level: Int
        public let refinement: Int
    }

    public let id: Int?
    public let name: String
    public let rarity: Rarity?
    public let specialty: Specialty?
    public let icon: URL?
    public let signatureAgentName: String?
    public let baseATK: ClosedRange<Int>?
    public let secondaryStat: WEngineCodexEntry.SecondaryStat?
    public let passiveName: String?
    public let passives: [WEngineRefinement: WEngineCodexEntry.Passive]
    public let wearers: [Wearer]
    public let offlineSavedAt: Date?
    public let isLoading: Bool

    public init(_ inputs: PublicInputs, id: Int?, name: String) {
        let catalog = inputs.catalog
        let companion = inputs.companion
        let entry = companion.wEngine(id: id, name: name)
        let catalogEngine = id.flatMap(catalog.wEngine)
            ?? catalog.wEngines.first { CodexKey.normalize($0.name) == CodexKey.normalize(name) }
        let resolvedID = entry?.id ?? catalogEngine?.id ?? id

        self.id = resolvedID
        self.name = entry?.name ?? catalogEngine?.name ?? name
        self.rarity = entry?.rarity ?? catalogEngine?.rarity
        self.specialty = entry?.specialty ?? catalogEngine?.specialty
        self.icon = inputs.remoteArt ? (entry?.iconURL ?? catalogEngine?.icon) : nil
        self.signatureAgentName = catalogEngine?.signatureAgent.flatMap { catalog.agent($0)?.name }
        self.baseATK = entry?.baseATK
        self.secondaryStat = entry?.secondaryStat
        self.passiveName = entry?.passiveName
        self.passives = entry?.passives ?? [:]

        let roster = inputs.roster ?? AgentRoster()
        let wearerIDs: [AgentID] = if let entry {
            entry.equippedBy(in: roster)
        } else if let resolvedID {
            roster.builtAgents.filter { roster.build(of: $0)?.value.engine?.id == resolvedID }
        } else {
            []
        }
        self.wearers = wearerIDs.map { agentID in
            let known = catalog.agent(agentID)
            let build = roster.build(of: agentID)?.value
            return Wearer(
                id: agentID,
                name: known?.name ?? roster.agents?.value.first(where: { $0.id == agentID })?.name ?? "Agent \(agentID.rawValue)",
                attribute: known?.attribute,
                art: inputs.remoteArt ? known?.portrait : nil,
                level: build?.engine?.level ?? 60,
                refinement: build?.engine?.refinement ?? 1
            )
        }
        let loadKey = id.map { "id:\($0)" } ?? "name:\(CodexKey.normalize(name))"
        self.isLoading = companion.loadingWEngineKeys.contains(loadKey)
        let isOffline = inputs.isOffline || companion.isOffline
        self.offlineSavedAt = isOffline ? entry?.savedAt : nil
    }

    public func passive(for refinement: WEngineRefinement) -> WEngineCodexEntry.Passive? {
        passives[refinement] ?? passives[.r1]
    }
}

public struct DriveDiscInspectBoard: Hashable, Sendable {
    public struct Wearer: Hashable, Identifiable, Sendable {
        public let id: AgentID
        public let name: String
        public let attribute: Attribute?
        public let art: URL?
        public let pieces: Int
    }

    public let id: Int?
    public let name: String
    public let icon: URL?
    public let domain: DiscSet.CleanupDomain?
    public let domainSets: [DiscSet]
    public let partner: DiscSet?
    public let twoPiece: StructuredMechanic
    public let fourPiece: StructuredMechanic
    public let wearers: [Wearer]
    public let offlineSavedAt: Date?
    public let isLoading: Bool

    public init(_ inputs: PublicInputs, id: Int?, name: String) {
        let catalog = inputs.catalog
        let companion = inputs.companion
        let entry = companion.driveDisc(id: id, name: name)
        let catalogSet = id.flatMap(catalog.discSet)
            ?? catalog.discSets.first { CodexKey.normalize($0.name) == CodexKey.normalize(name) }
        let resolvedID = entry?.id ?? catalogSet?.id ?? id
        let resolvedDomain = entry?.domain ?? catalogSet?.routineCleanup

        self.id = resolvedID
        self.name = entry?.name ?? catalogSet?.name ?? name
        self.icon = inputs.remoteArt ? entry?.iconURL : nil
        self.domain = resolvedDomain
        let setsInDomain = resolvedDomain.map { catalog.discSets(in: $0) } ?? []
        self.domainSets = setsInDomain
        self.partner = resolvedID.flatMap { setID in
            setsInDomain.first { $0.id != setID } ?? catalog.partner(of: setID)
        }
        let fallbackTwo = WikiTemplateParser.structured(catalogSet?.twoPiece.text ?? "")
        let fallbackFour = WikiTemplateParser.structured(catalogSet?.fourPiece ?? "")
        self.twoPiece = entry.flatMap { $0.twoPiece.text.isEmpty ? nil : $0.twoPiece } ?? fallbackTwo
        self.fourPiece = entry.flatMap { $0.fourPiece.text.isEmpty ? nil : $0.fourPiece } ?? fallbackFour

        let roster = inputs.roster ?? AgentRoster()
        let wearerIDs: [AgentID] = if let entry {
            entry.equippedBy(in: roster)
        } else if let resolvedID {
            roster.builtAgents.filter { agent in
                roster.build(of: agent)?.value.discs.contains { $0.setID == resolvedID } == true
            }
        } else {
            []
        }
        self.wearers = wearerIDs.map { agentID in
            let known = catalog.agent(agentID)
            let count = resolvedID.map { setID in
                roster.build(of: agentID)?.value.discs.count { $0.setID == setID } ?? 0
            } ?? 0
            return Wearer(
                id: agentID,
                name: known?.name ?? roster.agents?.value.first(where: { $0.id == agentID })?.name ?? "Agent \(agentID.rawValue)",
                attribute: known?.attribute,
                art: inputs.remoteArt ? known?.portrait : nil,
                pieces: count
            )
        }
        let loadKey = id.map { "id:\($0)" } ?? "name:\(CodexKey.normalize(name))"
        self.isLoading = companion.loadingDriveDiscKeys.contains(loadKey)
        let isOffline = inputs.isOffline || companion.isOffline
        self.offlineSavedAt = isOffline ? entry?.savedAt : nil
    }

    public var domainChipLabel: String? {
        domain.map { "\($0.rawValue) · Area Patrol · 60" }
    }
}

public struct StageBuffsBoard: Hashable, Sendable {
    public struct Item: Hashable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let mechanic: StructuredMechanic
        public let iconURL: URL?
    }

    public let cycleID: String?
    public let buffs: [Item]
    public let offlineSavedAt: Date?

    public init(_ inputs: PublicInputs, cycleId: String? = nil) {
        let companion = inputs.companion
        let brief = companion.assaultBrief(cycleId: cycleId)
        self.cycleID = brief?.cycleId ?? cycleId
        if let brief, !brief.selectableBuffs.isEmpty {
            self.buffs = brief.selectableBuffs.enumerated().map { index, buff in
                Item(id: "wiki-\(index)-\(buff.name)", name: buff.name, mechanic: buff.description,
                     iconURL: inputs.remoteArt ? buff.iconURL : nil)
            }
        } else {
            let latest = inputs.uid.flatMap { inputs.archive.endgame.assaultCycles(of: $0).first?.cycle }
            var seen: Set<String> = []
            let fallback = ((latest?.runs ?? []) + (latest?.hardChallenges ?? []))
                .flatMap(\.buffs)
                .filter { seen.insert($0.name).inserted }
            self.buffs = fallback.enumerated().map { index, buff in
                Item(id: "run-\(index)-\(buff.name)", name: buff.name,
                     mechanic: WikiTemplateParser.structured(buff.text),
                     iconURL: inputs.remoteArt ? buff.icon : nil)
            }
        }
        let isOffline = inputs.isOffline || companion.isOffline
        self.offlineSavedAt = isOffline ? brief?.savedAt : nil
    }
}
