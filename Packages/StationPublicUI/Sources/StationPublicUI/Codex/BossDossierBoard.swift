import Foundation
import StationCore
import StationDesignKit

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
        public let challengedAt: Date?
        public let opens: Date
        public let closes: Date
        public let stars: Int
        public let score: Int
        public let isAdversity: Bool
        public let buffs: [AssaultCycle.Buff]
        public let lineup: EndgameLineup?
    }

    public let bossName: String
    let shortName: String
    let hasCatalogEntry: Bool
    public let art: URL?
    public let weaknesses: [Attribute]
    public let resistances: [Attribute]
    public let intel: BossIntel?
    public let cycleBrief: DeadlyAssaultCycleBrief?
    public let stageBrief: DeadlyAssaultStageBrief?

    enum CycleState: Equatable {
        case listed(DeadlyAssaultStageBrief)
        case outsideRotation
        case loading
        case unavailable
    }

    var cycleState: CycleState {
        if let stageBrief { return .listed(stageBrief) }
        if let cycleBrief, !cycleBrief.stages.isEmpty, !bossName.contains("???") { return .outsideRotation }
        return loadingCycle ? .loading : .unavailable
    }

    private let loadingCycle: Bool
    public let runs: [RunEntry]
    let runCycle: AssaultCycle?
    let stageNumber: Int?
    let cycleBossNames: [String]
    let crop: OverhangCrop
    let dockedScale: CGFloat

    var currentRuns: [RunEntry] { runs.filter { $0.cycleID == runCycle?.id } }
    var earlierRuns: [RunEntry] { runs.filter { $0.cycleID != runCycle?.id } }
    var bestRun: RunEntry? { currentRuns.max { ($0.stars, $0.score) < ($1.stars, $1.score) } }
    var cycleIndex: Int? {
        let key = CodexKey.normalize(bossName)
        return cycleBossNames.firstIndex { CodexKey.normalize($0) == key }
    }

    func neighbour(_ step: Int) -> String? {
        guard let index = cycleIndex, cycleBossNames.indices.contains(index + step) else { return nil }
        return cycleBossNames[index + step]
    }

    public let offlineSavedAt: Date?
    public let isLoadingIntel: Bool

    public init(_ inputs: PublicInputs, bossName: String, cycleId: String? = nil) {
        func bossKey(_ name: String) -> String {
            CodexKey.normalize(inputs.catalog.endgame.boss(named: name)?.name ?? name)
        }
        let key = bossKey(bossName)
        let companion = inputs.companion
        let masked = bossName.contains("???")
        let intel = masked ? nil : companion.bossIntel(named: bossName)
        let selectedCycle = cycleId ?? companion.currentAssaultBrief?.cycleId
        let brief = selectedCycle.flatMap { id in
            companion.assaultBrief(cycleId: id).flatMap { $0.cycleId == id ? $0 : nil }
        }
        let stage = masked ? nil : brief?.stages.first { bossKey($0.bossName) == key }
        self.loadingCycle = companion.isLoadingCycle
        let catalogBoss = CodexDrawerFixture.matches("06.6b") ? nil : inputs.catalog.endgame.boss(named: bossName)
        self.hasCatalogEntry = catalogBoss != nil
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
                    challengedAt: run.challengedAt,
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
                    challengedAt: run.challengedAt,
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

        self.bossName = masked ? bossName : intel?.name ?? stage?.bossName ?? catalogBoss?.name ?? bossName
        self.shortName = masked ? bossName : catalogBoss?.shortName ?? self.bossName
        let noArt = key == CodexKey.normalize("Clockwork Sentinel")
        self.art = inputs.remoteArt && !noArt ? inputs.catalog.bossPortrait(named: bossName, intel: intel, recordedArt: runArt) : nil
        self.crop = OverhangCrop()
        self.dockedScale = key == CodexKey.normalize("Dead End Butcher") ? 0.84 : 1
        let window = brief.map { DateInterval(start: $0.startsAt, end: $0.endsAt) }
        let selectedDay = cycleId.flatMap(GameDay.init)
        self.runCycle = archiveCycles.first { cycle in
            if let window { return window.contains(cycle.opens) && cycle.opens < window.end }
            if let selectedDay { return inputs.clock.day(containing: cycle.opens) == selectedDay }
            if let cycleId, let id = Int(cycleId) { return cycle.id == id }
            return cycle.opens <= inputs.now && inputs.now < cycle.closes
        }
        if let stage, stage.mode == .trial {
            self.stageNumber = brief?.stages.filter { $0.mode == .trial }.firstIndex(of: stage).map { $0 + 1 }
        } else {
            self.stageNumber = nil
        }
        self.cycleBossNames = brief?.stages.map { stage in
            let recorded = archiveCycles.first { $0.opens == brief?.startsAt }
            let trials = brief?.stages.filter { $0.mode == .trial } ?? []
            if stage.mode == .trial, let index = trials.firstIndex(of: stage),
               let recorded, recorded.runs.indices.contains(index), recorded.runs[index].boss.contains("???") {
                return recorded.runs[index].boss
            }
            return stage.bossName
        } ?? []
        self.intel = intel
        self.cycleBrief = brief
        self.stageBrief = stage
        let mergedWeaknesses = [stage?.weaknesses, intel?.weaknesses, catalogBoss?.weaknesses]
            .compactMap { $0 }.first { !$0.isEmpty } ?? []
        let mergedResistances = [stage?.resistances, intel?.resistances]
            .compactMap { $0 }.first { !$0.isEmpty } ?? []
        self.weaknesses = mergedWeaknesses
        self.resistances = mergedResistances
        self.runs = CodexDrawerFixture.matches("06.5b") ? [] : runEntries
        self.isLoadingIntel = companion.loadingBossKeys.contains(key)
        let isOffline = inputs.isOffline || companion.isOffline
        let savedAt = [intel?.savedAt, brief?.savedAt, companion.currentAssaultBrief?.savedAt]
            .compactMap { $0 }.min()
        self.offlineSavedAt = isOffline ? savedAt : nil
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
}
