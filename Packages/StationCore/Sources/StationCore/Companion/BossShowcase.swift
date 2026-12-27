import Foundation

public struct BossShowcase: Equatable, Identifiable, Sendable {
    public struct RecordedRun: Hashable, Identifiable, Sendable {
        public let id: String
        public let cycleID: Int
        public let opens: Date
        public let closes: Date
        public let mode: DeadlyAssaultStageBrief.Mode
        public let run: AssaultCycle.Run

        public var score: Int { run.score }
        public var stars: Int { run.stars }
    }

    public let id: String
    public let name: String
    public let catalogEntry: CatalogEndgame.Boss?
    public private(set) var stages: [DeadlyAssaultStageBrief] = []
    public private(set) var intel: BossIntel?
    public private(set) var runs: [RecordedRun] = []
    public private(set) var portraitURL: URL?

    public var hasCatalogEntry: Bool { catalogEntry != nil }
    public var shortName: String { isMasked ? name : catalogEntry?.shortName ?? name }
    public var overhangScale: Double { id == Self.butcherID ? 0.84 : 1.0 }

    public var weaknesses: [Attribute] {
        stages.first { !$0.weaknesses.isEmpty }?.weaknesses
            ?? intel.flatMap { $0.weaknesses.isEmpty ? nil : $0.weaknesses }
            ?? catalogEntry?.weaknesses ?? []
    }

    public var resistances: [Attribute] {
        stages.first { !$0.resistances.isEmpty }?.resistances ?? intel?.resistances ?? []
    }

    private static let butcherID = CatalogEndgame.Boss.key("Dead End Butcher")
    private var isMasked: Bool { id.contains("???") }

    public static func project(catalog: PublicCatalog, currentCycle: DeadlyAssaultCycleBrief? = nil,
                               intel: [BossIntel] = [], archive: EndgameArchive = .init(), uid: GameUID? = nil) -> [BossShowcase] {
        var catalogEntries: [String: CatalogEndgame.Boss] = [:]
        catalogEntries.reserveCapacity(catalog.endgame.bosses.count)
        var canonicalKeyByName: [String: String] = [:]
        canonicalKeyByName.reserveCapacity(catalog.endgame.bosses.count)
        for boss in catalog.endgame.bosses {
            let key = CatalogEndgame.Boss.key(boss.name)
            canonicalKeyByName[boss.name] = key
            if catalogEntries[key] == nil { catalogEntries[key] = boss }
        }
        var bosses: [BossShowcase] = []
        bosses.reserveCapacity(catalog.endgame.bosses.count + 4)
        var indices: [String: Int] = [:]
        indices.reserveCapacity(catalog.endgame.bosses.count + 4)

        func bossID(_ name: String) -> String {
            if let direct = canonicalKeyByName[name] { return direct }
            let key = CatalogEndgame.Boss.key(name)
            guard !key.contains("???"), let entry = catalog.endgame.boss(forKey: key) else { return key }
            let canonical = canonicalKeyByName[entry.name] ?? CatalogEndgame.Boss.key(entry.name)
            return canonical.contains("???") ? key : canonical
        }

        func register(_ name: String) -> Int {
            let id = bossID(name)
            if let index = indices[id] { return index }
            let entry = catalogEntries[id]
            let index = bosses.count
            indices[id] = index
            bosses.append(BossShowcase(id: id, name: id.contains("???") ? name : entry?.name ?? name, catalogEntry: entry))
            return index
        }

        for stage in currentCycle?.stages ?? [] {
            let index = register(stage.bossName)
            bosses[index].stages.append(stage)
        }
        for entry in catalog.endgame.bosses {
            let id = canonicalKeyByName[entry.name] ?? CatalogEndgame.Boss.key(entry.name)
            if indices[id] == nil {
                indices[id] = bosses.count
                bosses.append(BossShowcase(id: id, name: id.contains("???") ? entry.name : entry.name, catalogEntry: entry))
            }
        }

        let cycles = uid.map { archive.assaultCycles(of: $0).map(\.cycle) } ?? []
        for cycle in cycles {
            let modes: [(DeadlyAssaultStageBrief.Mode, [AssaultCycle.Run])] = [
                (.trial, cycle.runs), (.adversity, cycle.hardChallenges),
            ]
            for (mode, runs) in modes {
                for (position, run) in runs.enumerated() {
                    let index = register(run.boss)
                    let record = RecordedRun(id: "\(cycle.id)-\(mode.rawValue)-\(position)", cycleID: cycle.id,
                                             opens: cycle.opens, closes: cycle.closes, mode: mode, run: run)
                    bosses[index].runs.append(record)
                }
            }
        }

        for detail in intel {
            let nameID = bossID(detail.name)
            guard !nameID.contains("???") else { continue }
            let wikiID = bossID(detail.wikiTitle)
            let wikiIndex = wikiID.contains("???") ? nil : indices[wikiID]
            let index = indices[nameID] ?? wikiIndex ?? register(detail.name)
            if bosses[index].intel == nil { bosses[index].intel = detail }
        }

        let bundledEndgame = PublicCatalog.bundled.endgame
        for index in bosses.indices where !bosses[index].isMasked {
            let boss = bosses[index]
            let recordedArt = boss.runs.lazy.compactMap(\.run.portraitURL).first
            let entry = boss.catalogEntry
            let local = bundledEndgame.boss(forKey: boss.id)
            let resolvedEntry = entry ?? local.flatMap { catalog.endgame.boss(named: $0.name) }
            bosses[index].portraitURL = resolvedEntry?.portraitURL.flatMap(CompanionURL.https)
                ?? local?.portraitURL
                ?? boss.intel?.portraitURL.flatMap(CompanionURL.https)
                ?? recordedArt.flatMap(CompanionURL.https)
        }
        return bosses.filter { !$0.id.isEmpty }
    }
}
