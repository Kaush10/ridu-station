import Foundation
import StationCore
import StationDesignKit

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
        /// Server-day start of the catalog's expected release; nil while the catalog doesn't know it.
        public let opens: Date?
    }

    /// The live Deadly Assault cycle and the account's runs in it.
    public struct Cycle: Hashable, Sendable {
        public let brief: DeadlyAssaultCycleBrief
        public let buffIcons: [URL?]
        public let stars: Int?
        public let score: Int?
        /// The account's place in the cycle's ranking, as a top percent.
        public let rankPercent: Double?

        public var startsAt: Date { brief.startsAt }
        public var endsAt: Date { brief.endsAt }

        public static func == (lhs: Cycle, rhs: Cycle) -> Bool {
            (lhs.brief, lhs.buffIcons, lhs.stars, lhs.score, lhs.rankPercent)
                == (rhs.brief, rhs.buffIcons, rhs.stars, rhs.score, rhs.rankPercent)
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(brief.cycleId)
            hasher.combine(buffIcons)
            hasher.combine(stars)
            hasher.combine(score)
            hasher.combine(rankPercent)
        }
    }

    private final class IdentityToken: Sendable {}
    private let identity = IdentityToken()

    public let bosses: [BossRow]
    public let wEngines: [WEngineRow]
    public let driveDiscs: [DriveDiscRow]
    public let bangboos: [BangbooRow]
    public let agents: [AgentRow]
    public let coming: [ComingRow]
    public let cycle: Cycle?
    public let region: ServerRegion
    public let currentCycleBuffCount: Int

    public static func == (lhs: CodexBoard, rhs: CodexBoard) -> Bool {
        if lhs.identity === rhs.identity { return true }
        return lhs.region == rhs.region
            && lhs.currentCycleBuffCount == rhs.currentCycleBuffCount
            && lhs.cycle == rhs.cycle
            && lhs.bosses == rhs.bosses
            && lhs.wEngines == rhs.wEngines
            && lhs.driveDiscs == rhs.driveDiscs
            && lhs.bangboos == rhs.bangboos
            && lhs.agents == rhs.agents
            && lhs.coming == rhs.coming
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(region)
        hasher.combine(currentCycleBuffCount)
        hasher.combine(cycle)
        hasher.combine(bosses)
        hasher.combine(wEngines)
        hasher.combine(driveDiscs)
        hasher.combine(bangboos)
        hasher.combine(agents)
        hasher.combine(coming)
    }

    /// The board and its shared search results belong to the same snapshot.
    struct Projection {
        let board: CodexBoard
        let surface: CodexSearchSurface
    }

    struct Input: Equatable {
        let catalog: PublicCatalog
        let roster: AgentRoster
        let endgame: EndgameArchive
        let uid: GameUID?
        let assaultRevision: UInt64
        let bossesRevision: UInt64
        let wEnginesRevision: UInt64
        let driveDiscsRevision: UInt64
        let remoteArt: Bool
        let region: ServerRegion

        let currentBrief: DeadlyAssaultCycleBrief?
        let recentBriefs: [DeadlyAssaultCycleBrief]
        let bossIntel: [String: BossIntel]
        let engineIntel: [Int: WEngineCodexEntry]
        let discIntel: [Int: DriveDiscCodexEntry]
        var assaultCycles: [AssaultCycle] {
            uid.map { endgame.assaultCycles(of: $0).map(\.cycle) } ?? []
        }

        init(_ inputs: PublicInputs) {
            catalog = inputs.catalog
            roster = inputs.roster ?? AgentRoster()
            endgame = inputs.archive.endgame
            uid = inputs.uid
            assaultRevision = inputs.companion.assaultRevision
            bossesRevision = inputs.companion.bossesRevision
            wEnginesRevision = inputs.companion.wEnginesRevision
            driveDiscsRevision = inputs.companion.driveDiscsRevision
            remoteArt = inputs.remoteArt
            region = inputs.region
            currentBrief = inputs.companion.currentAssaultBrief
            recentBriefs = inputs.companion.recentAssaultBriefs
            bossIntel = inputs.companion.bossesByKey
            engineIntel = inputs.companion.wEnginesByID
            discIntel = inputs.companion.driveDiscsByID
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.catalog == rhs.catalog
                && lhs.roster == rhs.roster
                && lhs.endgame == rhs.endgame
                && lhs.uid == rhs.uid
                && lhs.assaultRevision == rhs.assaultRevision
                && lhs.bossesRevision == rhs.bossesRevision
                && lhs.wEnginesRevision == rhs.wEnginesRevision
                && lhs.driveDiscsRevision == rhs.driveDiscsRevision
                && lhs.remoteArt == rhs.remoteArt
                && lhs.region == rhs.region
        }
    }

    public init(_ inputs: PublicInputs) {
        self.init(Input(inputs), inputs: inputs)
    }

    /// `input` comes from `inputs`. The facts read the archive only through the UID's assault cycles, which `input`
    /// already holds, so a memo builds them here, on a miss, instead of for every key it compares.
    init(_ input: Input, inputs: PublicInputs) {
        let facts = CodexBoardFacts(catalog: input.catalog, roster: input.roster, currentCycle: input.currentBrief,
                                    bossIntel: input.bossIntel.values.sorted { $0.name < $1.name },
                                    engineIntel: input.engineIntel, archive: inputs.archive.endgame, uid: inputs.uid)
        currentCycleBuffCount = input.currentBrief?.selectableBuffs.count ?? 0
        bosses = Self.buildBosses(input, facts: facts)
        wEngines = Self.buildWEngines(input, facts: facts)
        driveDiscs = Self.buildDriveDiscs(input, facts: facts)
        bangboos = Self.buildBangboos(catalog: input.catalog, roster: input.roster, remoteArt: input.remoteArt)
        agents = Self.buildAgents(input)
        coming = Self.buildComing(input)
        cycle = Self.buildCycle(input)
        region = input.region
    }

    private static func buildBosses(_ input: Input, facts: CodexBoardFacts) -> [BossRow] {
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
            let nameKey = bossKey(intel.name)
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
            let key = bossKey(run.boss)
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

        let factsByKey = Dictionary(facts.bosses.map { (bossKey($0.name), $0) }, uniquingKeysWith: { first, _ in first })

        return orderedKeys.compactMap { key -> BossRow? in
            guard let fallbackName = namesByKey[key] else { return nil }
            let facts = factsByKey[key]
            let intel = intelByKey[key]
            let stage = currentStageByKey[key]
            let recentStage = recentStageByKey[key]
            let catalogBoss = catalogBossByKey[key]

            let name = intel?.name ?? stage?.bossName ?? catalogBoss?.name ?? fallbackName
            let shortName = catalogBoss?.shortName ?? name
            let weaknesses = stage?.weaknesses
                ?? firstNonEmpty(intel?.weaknesses, recentStage?.weaknesses, catalogBoss?.weaknesses)
            let resistances = stage?.resistances ?? firstNonEmpty(intel?.resistances, recentStage?.resistances, [])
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

    /// The scored trial bosses of the live cycle, in stage order: three stars each, up to the cycle's nine.
    public var trials: [BossRow] {
        Array(bosses.filter { $0.isInCurrentCycle && !$0.isAdversity }
            .sorted { ($0.stageNumber ?? .max) < ($1.stageNumber ?? .max) }
            .prefix(AssaultCycle.maxStars / 3))
    }

    /// What is the account's in a category: bosses live this cycle, W-Engines and disc sets worn, Bangboos and
    /// agents owned.
    public func yours(_ category: CodexCategory) -> Int {
        switch category {
        case .bosses: bosses.filter(\.isInCurrentCycle).count
        case .wEngines: wEngines.filter { $0.equippedCount > 0 }.count
        case .driveDiscs: driveDiscs.filter { $0.equippedCount > 0 }.count
        case .bangboos: bangboos.filter { $0.ownedLevel != nil }.count
        case .agents: agents.filter { $0.owned != nil }.count
        }
    }

    private static func buildComing(_ input: Input) -> [ComingRow] {
        let catalog = input.catalog
        let rows = catalog.coming.map { entry in
            let agent = entry.agentID.flatMap(catalog.agent) ?? catalog.agent(named: entry.name)
            return ComingRow(name: entry.name, agentID: agent?.id, rarity: entry.rarity ?? agent?.rarity,
                             attribute: entry.attribute ?? agent?.attribute, faction: entry.faction ?? agent?.faction,
                             portrait: input.remoteArt ? agent?.portrait : nil,
                             face: input.remoteArt ? agent.flatMap { catalog.artFace(for: $0.id) } : nil,
                             opens: entry.expectedRelease.map { input.region.clock.start(of: $0) })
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
                     score: runs.isEmpty ? nil : runs.reduce(0) { $0 + $1.score },
                     rankPercent: played?.rankPercent)
    }

    private static func buildWEngines(_ input: Input, facts: CodexBoardFacts) -> [WEngineRow] {
        let factsByID = Dictionary(facts.wEngines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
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

    private static func buildDriveDiscs(_ input: Input, facts: CodexBoardFacts) -> [DriveDiscRow] {
        let factsByID = Dictionary(facts.driveDiscs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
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
                    art: remoteArt ? CodexArtwork.bangbooPortrait(bangboo) ?? bangboo.portrait : nil,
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
