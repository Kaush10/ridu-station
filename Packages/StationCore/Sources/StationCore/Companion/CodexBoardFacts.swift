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

        var wearersByEngine: [Int: [CodexInventory.WEngineWearer]] = [:]
        var wearersByDiscSet: [Int: [CodexInventory.DiscSetWearer]] = [:]
        for build in roster.preferredBuilds {
            if let engine = build.engine {
                let refinement = min(WEngineRefinement.r5.rawValue, max(WEngineRefinement.r1.rawValue, engine.refinement))
                wearersByEngine[engine.id, default: []].append(
                    CodexInventory.WEngineWearer(agentID: build.agentID, refinement: refinement, level: engine.level)
                )
            }
            if !build.discs.isEmpty {
                var counts: [Int: Int] = [:]
                for disc in build.discs {
                    counts[disc.setID, default: 0] += 1
                }
                for (setID, pieceCount) in counts {
                    wearersByDiscSet[setID, default: []].append(
                        CodexInventory.DiscSetWearer(agentID: build.agentID, pieceCount: pieceCount)
                    )
                }
            }
        }
        let rosterNames = Dictionary(roster.agents?.value.map { ($0.id, $0.name) } ?? [], uniquingKeysWith: { first, _ in first })
        func wearerName(_ id: AgentID) -> String {
            catalog.agent(id)?.name ?? rosterNames[id] ?? "Agent \(id.rawValue)"
        }

        wEngines = catalog.wEngines.map { engine in
            let wearers = wearersByEngine[engine.id] ?? []
            let soleWearer = wearers.count == 1 ? wearers.first : nil
            let intel = engineIntel[engine.id]
            return WEngineRow(id: engine.id, name: intel?.name ?? engine.name, equippedCount: wearers.count,
                              primaryWearerName: soleWearer.map { wearerName($0.agentID) },
                              primaryRefinement: soleWearer?.refinement,
                              baseATK: intel?.baseATK ?? tables.engineBaseATK(id: engine.id))
        }

        driveDiscs = catalog.discSets.map { set in
            let wearers = wearersByDiscSet[set.id] ?? []
            let soleWearer = wearers.count == 1 ? wearers.first : nil
            return DiscRow(id: set.id, name: set.name, equippedCount: wearers.count,
                           primaryWearerName: soleWearer.map { wearerName($0.agentID) },
                           primaryPieceCount: soleWearer?.pieceCount)
        }
    }
}
