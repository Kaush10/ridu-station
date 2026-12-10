public struct CodexBoardFacts: Hashable, Sendable {
    public struct BossRow: Hashable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let stageLabel: String?
        public let stageNumber: Int?
        public let level: Int?
        public let stars: Int?
        public let hp: Int?

        public init(id: String, name: String, stageLabel: String? = nil, stageNumber: Int? = nil,
                    stars: Int? = nil, hp: Int? = nil, level: Int? = nil) {
            self.id = id
            self.name = name
            self.stageLabel = stageLabel
            self.stageNumber = stageNumber
            self.level = level
            self.stars = stars
            self.hp = hp
        }
    }

    public struct WEngineRow: Hashable, Identifiable, Sendable {
        public let id: Int
        public let name: String
        public let equippedCount: Int
        public let primaryWearerName: String?
        public let primaryRefinement: Int?
        public let baseATK: ClosedRange<Int>?

        public init(id: Int, name: String, equippedCount: Int = 0, primaryWearerName: String? = nil,
                    primaryRefinement: Int? = nil, baseATK: ClosedRange<Int>? = nil) {
            self.id = id
            self.name = name
            self.equippedCount = equippedCount
            self.primaryWearerName = primaryWearerName
            self.primaryRefinement = primaryRefinement
            self.baseATK = baseATK
        }
    }

    public struct DiscRow: Hashable, Identifiable, Sendable {
        public let id: Int
        public let name: String
        public let equippedCount: Int
        public let primaryWearerName: String?
        public let primaryPieceCount: Int?

        public init(id: Int, name: String, equippedCount: Int = 0, primaryWearerName: String? = nil,
                    primaryPieceCount: Int? = nil) {
            self.id = id
            self.name = name
            self.equippedCount = equippedCount
            self.primaryWearerName = primaryWearerName
            self.primaryPieceCount = primaryPieceCount
        }
    }

    public let bosses: [BossRow]
    public let wEngines: [WEngineRow]
    public let driveDiscs: [DiscRow]

    public var bossesByHP: [BossRow] {
        bosses.sorted { ($0.hp ?? Int.min) > ($1.hp ?? Int.min) }
    }

    public var wEnginesByBaseATK: [WEngineRow] {
        wEngines.sorted { ($0.baseATK?.upperBound ?? Int.min) > ($1.baseATK?.upperBound ?? Int.min) }
    }

    public init(catalog: PublicCatalog, roster: AgentRoster = .init(), currentCycle: DeadlyAssaultCycleBrief? = nil,
                bossIntel: [BossIntel] = [], engineIntel: [Int: WEngineCodexEntry] = [:], archive: EndgameArchive = .init(),
                uid: GameUID? = nil, tables: EnkaTables = .bundled) {
        let showcases = BossShowcase.project(catalog: catalog, currentCycle: currentCycle, intel: bossIntel, archive: archive, uid: uid)
        let trialNumbers = DeadlyAssaultStageBrief.trialNumbers(in: currentCycle?.stages ?? [])
        bosses = showcases.map { boss in
            let stage = boss.stages.first
            let stageNumber = stage.flatMap { trialNumbers[$0] }
            let stageLabel = stage?.mode == .adversity ? "Adversity" : stageNumber.map { "Stage \($0)" }
            let run = if let stage, let currentCycle {
                boss.runs.first {
                    $0.mode == stage.mode && currentCycle.startsAt <= $0.opens && $0.opens < currentCycle.endsAt
                }
            } else {
                boss.runs.first
            }
            let phase = boss.intel?.phases.first { $0.phase == 1 } ?? boss.intel?.phases.first
            return BossRow(id: boss.id, name: boss.name, stageLabel: stageLabel, stageNumber: stageNumber,
                           stars: run?.stars, hp: phase?.hp, level: stage?.enemyLevel)
        }

        let builds = Array(roster.preferredBuilds)
        let rosterNames = Dictionary(roster.agents?.value.map { ($0.id, $0.name) } ?? [], uniquingKeysWith: { first, _ in first })
        func wearerName(_ id: AgentID) -> String {
            catalog.agent(id)?.name ?? rosterNames[id] ?? "Agent \(id.rawValue)"
        }

        wEngines = catalog.wEngines.map { engine in
            let wearers = CodexInventory.wEngineWearers(for: engine.id, builds: builds)
            let soleWearer = wearers.count == 1 ? wearers.first : nil
            let intel = engineIntel[engine.id]
            return WEngineRow(id: engine.id, name: intel?.name ?? engine.name, equippedCount: wearers.count,
                              primaryWearerName: soleWearer.map { wearerName($0.agentID) },
                              primaryRefinement: soleWearer?.refinement,
                              baseATK: intel?.baseATK ?? tables.engineBaseATK(id: engine.id))
        }

        driveDiscs = catalog.discSets.map { set in
            let wearers = CodexInventory.discSetWearers(for: set.id, builds: builds, minimumPieces: 1)
            let soleWearer = wearers.count == 1 ? wearers.first : nil
            return DiscRow(id: set.id, name: set.name, equippedCount: wearers.count,
                           primaryWearerName: soleWearer.map { wearerName($0.agentID) },
                           primaryPieceCount: soleWearer?.pieceCount)
        }
    }
}
