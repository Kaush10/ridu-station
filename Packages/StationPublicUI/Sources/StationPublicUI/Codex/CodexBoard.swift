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
    public struct BossRow: Hashable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let shortName: String
        public let art: URL?
        public let faction: String?
        public let tier: String?
        public let weaknesses: [Attribute]
        public let resistances: [Attribute]
        public let suggestedSpecialty: Specialty?
        public let stunDuration: TimeInterval?
        public let stunMultiplier: Double?
        public let isInCurrentCycle: Bool
        public let isAdversity: Bool
        public let hasZeroResData: Bool
        public let recordedRunsCount: Int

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
        public let baseATK: ClosedRange<Int>?
        public let secondaryStat: WEngineCodexEntry.SecondaryStat?
    }

    public struct DriveDiscRow: Hashable, Identifiable, Sendable {
        public let id: Int
        public let name: String
        public let twoPieceText: String
        public let domainName: String
        public let partnerName: String?
        public let icon: URL?
        public let equippedCount: Int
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

    public let bosses: [BossRow]
    public let wEngines: [WEngineRow]
    public let driveDiscs: [DriveDiscRow]
    public let bangboos: [BangbooRow]
    public let currentCycleBuffCount: Int
    public let isOffline: Bool

    public init(_ inputs: PublicInputs) {
        let catalog = inputs.catalog
        let companion = inputs.companion
        let roster = inputs.roster ?? AgentRoster()
        let art = inputs.remoteArt
        let assaultCycles = inputs.uid.map { inputs.archive.endgame.assaultCycles(of: $0).map(\.cycle) } ?? []

        self.isOffline = inputs.isOffline || companion.isOffline
        self.currentCycleBuffCount = companion.currentAssaultBrief?.selectableBuffs.count ?? 0
        self.bosses = Self.buildBosses(catalog: catalog, companion: companion, assaultCycles: assaultCycles, remoteArt: art)
        self.wEngines = Self.buildWEngines(catalog: catalog, companion: companion, roster: roster, remoteArt: art)
        self.driveDiscs = Self.buildDriveDiscs(catalog: catalog, companion: companion, roster: roster, remoteArt: art)
        self.bangboos = Self.buildBangboos(catalog: catalog, roster: roster, remoteArt: art)
    }

    public func filteredBosses(_ query: CodexQuery) -> [BossRow] {
        bosses.filter { row in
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
        wEngines.filter { row in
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
        driveDiscs.filter { row in
            query.text.isEmpty
                || row.name.localizedStandardContains(query.text)
                || row.domainName.localizedStandardContains(query.text)
                || row.twoPieceText.localizedStandardContains(query.text)
                || (row.partnerName?.localizedStandardContains(query.text) ?? false)
        }
    }

    public func filteredBangboos(_ query: CodexQuery) -> [BangbooRow] {
        bangboos.filter { row in
            let matchesText = query.text.isEmpty
                || row.name.localizedStandardContains(query.text)
                || (row.faction?.localizedStandardContains(query.text) ?? false)
            let matchesElement = query.weakness.map { row.attribute == $0 } ?? true
            let matchesRarity = query.rarity.map { row.rarity == $0 } ?? true
            return matchesText && matchesElement && matchesRarity
        }
    }

    public func readout(category: CodexCategory, query: CodexQuery) -> String {
        switch category {
        case .bosses:
            let shown = filteredBosses(query).count
            return query.isFiltered || !query.text.isEmpty
                ? "\(shown) OF \(bosses.count) BOSSES"
                : "CODEX · \(bosses.count) BOSSES"
        case .wEngines:
            let shown = filteredWEngines(query).count
            return query.isFiltered || !query.text.isEmpty
                ? "\(shown) OF \(wEngines.count) W-ENGINES"
                : "CODEX · \(wEngines.count) W-ENGINES"
        case .driveDiscs:
            let shown = filteredDriveDiscs(query).count
            return !query.text.isEmpty
                ? "\(shown) OF \(driveDiscs.count) DISCS"
                : "CODEX · \(driveDiscs.count) DISC SETS"
        case .bangboos:
            let shown = filteredBangboos(query).count
            return query.isFiltered || !query.text.isEmpty
                ? "\(shown) OF \(bangboos.count) BANGBOOS"
                : "CODEX · \(bangboos.count) BANGBOOS"
        }
    }

    private static func buildBosses(catalog: PublicCatalog, companion: PublicCompanionState,
                                    assaultCycles: [AssaultCycle], remoteArt: Bool) -> [BossRow] {
        var orderedKeys: [String] = []
        var namesByKey: [String: String] = [:]

        func register(_ name: String) {
            let key = CodexKey.normalize(name)
            guard !key.isEmpty else { return }
            if namesByKey[key] == nil {
                orderedKeys.append(key)
                namesByKey[key] = name
            }
        }

        for stage in companion.currentAssaultBrief?.stages ?? [] { register(stage.bossName) }
        for boss in catalog.endgame.bosses { register(boss.name) }
        for cycle in companion.recentAssaultBriefs {
            for stage in cycle.stages { register(stage.bossName) }
        }
        for intel in companion.bossesByKey.values.sorted(by: { $0.name < $1.name }) { register(intel.name) }
        for cycle in assaultCycles {
            for run in cycle.runs + cycle.hardChallenges { register(run.boss) }
        }

        let currentStages = companion.currentAssaultBrief?.stages ?? []
        return orderedKeys.compactMap { key -> BossRow? in
            guard let fallbackName = namesByKey[key] else { return nil }
            let intel = companion.bossIntel(named: fallbackName)
            let stage = currentStages.first { CodexKey.normalize($0.bossName) == key }
            let recentStage = companion.recentAssaultBriefs.lazy
                .flatMap(\.stages)
                .first { CodexKey.normalize($0.bossName) == key }
            let catalogBoss = catalog.endgame.bosses.first { CodexKey.normalize($0.name) == key }
            let matchingRuns = assaultCycles.flatMap { ($0.runs + $0.hardChallenges).filter { CodexKey.normalize($0.boss) == key } }

            let name = intel?.name ?? stage?.bossName ?? catalogBoss?.name ?? fallbackName
            let shortName = catalogBoss?.shortName ?? name
            let weaknesses = firstNonEmpty(stage?.weaknesses, intel?.weaknesses, recentStage?.weaknesses, catalogBoss?.weaknesses)
            let resistances = firstNonEmpty(stage?.resistances, intel?.resistances, recentStage?.resistances, [])
            let phase = intel?.phases.first
            let hasZeroResData = intel != nil || stage != nil || recentStage != nil || catalogBoss != nil
            let artURL: URL? = if remoteArt {
                intel?.portraitURL ?? matchingRuns.lazy.compactMap { $0.bossArt ?? $0.bossIcon }.first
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
                suggestedSpecialty: stage?.suggestedSpecialty ?? recentStage?.suggestedSpecialty,
                stunDuration: phase?.stunDuration,
                stunMultiplier: phase?.stunMultiplier,
                isInCurrentCycle: stage != nil,
                isAdversity: stage?.mode == .adversity,
                hasZeroResData: hasZeroResData,
                recordedRunsCount: matchingRuns.count
            )
        }
    }

    private static func buildWEngines(catalog: PublicCatalog, companion: PublicCompanionState,
                                      roster: AgentRoster, remoteArt: Bool) -> [WEngineRow] {
        let built = roster.builtAgents
        return catalog.wEngines
            .sorted { ($0.rarity, $1.name) > ($1.rarity, $0.name) }
            .map { engine in
                let detail = companion.wEnginesByID[engine.id]
                let equippedCount = built.count { roster.build(of: $0)?.value.engine?.id == engine.id }
                let signatureName = engine.signatureAgent.flatMap { catalog.agent($0)?.name }
                return WEngineRow(
                    id: engine.id,
                    name: detail?.name ?? engine.name,
                    rarity: detail?.rarity ?? engine.rarity,
                    specialty: detail?.specialty ?? engine.specialty,
                    icon: remoteArt ? (detail?.iconURL ?? engine.icon) : nil,
                    signatureAgentName: signatureName,
                    equippedCount: equippedCount,
                    baseATK: detail?.baseATK,
                    secondaryStat: detail?.secondaryStat
                )
            }
    }

    private static func buildDriveDiscs(catalog: PublicCatalog, companion: PublicCompanionState,
                                        roster: AgentRoster, remoteArt: Bool) -> [DriveDiscRow] {
        let built = roster.builtAgents
        return catalog.discSets
            .sorted { $0.name < $1.name }
            .map { set in
                let detail = companion.driveDiscsByID[set.id]
                let domain = detail?.domain ?? set.routineCleanup
                let partner = catalog.discSets(in: domain).first { $0.id != set.id } ?? catalog.partner(of: set.id)
                let equippedCount = built.count { agent in
                    roster.build(of: agent)?.value.discs.contains { $0.setID == set.id } == true
                }
                let twoPiece = detail.flatMap { $0.twoPiece.text.isEmpty ? nil : $0.twoPiece.text } ?? set.twoPiece.text
                return DriveDiscRow(
                    id: set.id,
                    name: detail?.name ?? set.name,
                    twoPieceText: twoPiece,
                    domainName: domain.rawValue,
                    partnerName: partner?.name,
                    icon: remoteArt ? detail?.iconURL : nil,
                    equippedCount: equippedCount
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
        let key = CodexKey.normalize(bossName)
        let companion = inputs.companion
        let intel = companion.bossIntel(named: bossName)
        let matchedStage = companion.stageBrief(for: bossName, cycleId: cycleId)
        let catalogBoss = inputs.catalog.endgame.bosses.first { CodexKey.normalize($0.name) == key }
        let lineups = EndgameLineups(inputs)
        let archiveCycles = inputs.uid.map { inputs.archive.endgame.assaultCycles(of: $0).map(\.cycle) } ?? []

        var runEntries: [RunEntry] = []
        var runArt: URL?
        for cycle in archiveCycles.sorted(by: { ($0.opens, $0.id) > ($1.opens, $1.id) }) {
            for (index, run) in cycle.runs.enumerated() where CodexKey.normalize(run.boss) == key {
                if runArt == nil { runArt = run.bossArt ?? run.bossIcon }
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
            for (index, run) in cycle.hardChallenges.enumerated() where CodexKey.normalize(run.boss) == key {
                if runArt == nil { runArt = run.bossArt ?? run.bossIcon }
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
        self.art = inputs.remoteArt ? (intel?.portraitURL ?? runArt) : nil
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
