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

        struct EngineTally {
            var count: Int
            var soleAgentID: AgentID
            var soleRefinement: Int
        }
        struct DiscTally {
            var count: Int
            var soleAgentID: AgentID
            var solePieceCount: Int
        }
        var engineTallies: [Int: EngineTally] = [:]
        engineTallies.reserveCapacity(32)
        var discTallies: [Int: DiscTally] = [:]
        discTallies.reserveCapacity(32)

        for build in roster.preferredBuilds {
            if let engine = build.engine {
                let refinement = min(WEngineRefinement.r5.rawValue, max(WEngineRefinement.r1.rawValue, engine.refinement))
                if var tally = engineTallies[engine.id] {
                    tally.count &+= 1
                    engineTallies[engine.id] = tally
                } else {
                    engineTallies[engine.id] = EngineTally(count: 1, soleAgentID: build.agentID, soleRefinement: refinement)
                }
            }
            let discs = build.discs
            if !discs.isEmpty {
                var setIDs = (0, 0, 0, 0, 0, 0)
                var setCounts = (0, 0, 0, 0, 0, 0)
                var unique = 0
                for disc in discs {
                    let sid = disc.setID
                    if unique > 0 && setIDs.0 == sid { setCounts.0 &+= 1 }
                    else if unique > 1 && setIDs.1 == sid { setCounts.1 &+= 1 }
                    else if unique > 2 && setIDs.2 == sid { setCounts.2 &+= 1 }
                    else if unique > 3 && setIDs.3 == sid { setCounts.3 &+= 1 }
                    else if unique > 4 && setIDs.4 == sid { setCounts.4 &+= 1 }
                    else if unique > 5 && setIDs.5 == sid { setCounts.5 &+= 1 }
                    else {
                        switch unique {
                        case 0: setIDs.0 = sid; setCounts.0 = 1
                        case 1: setIDs.1 = sid; setCounts.1 = 1
                        case 2: setIDs.2 = sid; setCounts.2 = 1
                        case 3: setIDs.3 = sid; setCounts.3 = 1
                        case 4: setIDs.4 = sid; setCounts.4 = 1
                        default: setIDs.5 = sid; setCounts.5 = 1
                        }
                        unique &+= 1
                    }
                }
                for idx in 0..<unique {
                    let sid: Int
                    let pieceCount: Int
                    switch idx {
                    case 0: sid = setIDs.0; pieceCount = setCounts.0
                    case 1: sid = setIDs.1; pieceCount = setCounts.1
                    case 2: sid = setIDs.2; pieceCount = setCounts.2
                    case 3: sid = setIDs.3; pieceCount = setCounts.3
                    case 4: sid = setIDs.4; pieceCount = setCounts.4
                    default: sid = setIDs.5; pieceCount = setCounts.5
                    }
                    if var tally = discTallies[sid] {
                        tally.count &+= 1
                        discTallies[sid] = tally
                    } else {
                        discTallies[sid] = DiscTally(count: 1, soleAgentID: build.agentID, solePieceCount: pieceCount)
                    }
                }
            }
        }
        var rosterNames: [AgentID: String] = [:]
        if let summaries = roster.agents?.value {
            rosterNames.reserveCapacity(summaries.count)
            for s in summaries where rosterNames[s.id] == nil { rosterNames[s.id] = s.name }
        }
        func wearerName(_ id: AgentID) -> String {
            catalog.agent(id)?.name ?? rosterNames[id] ?? "Agent \(id.rawValue)"
        }

        wEngines = catalog.wEngines.map { engine in
            let tally = engineTallies[engine.id]
            let sole = tally?.count == 1 ? tally : nil
            let intel = engineIntel[engine.id]
            return WEngineRow(id: engine.id, name: intel?.name ?? engine.name, equippedCount: tally?.count ?? 0,
                              primaryWearerName: sole.map { wearerName($0.soleAgentID) },
                              primaryRefinement: sole?.soleRefinement,
                              baseATK: intel?.baseATK ?? tables.engineBaseATK(id: engine.id))
        }

        driveDiscs = catalog.discSets.map { set in
            let tally = discTallies[set.id]
            let sole = tally?.count == 1 ? tally : nil
            return DiscRow(id: set.id, name: set.name, equippedCount: tally?.count ?? 0,
                           primaryWearerName: sole.map { wearerName($0.soleAgentID) },
                           primaryPieceCount: sole?.solePieceCount)
        }
    }
}
