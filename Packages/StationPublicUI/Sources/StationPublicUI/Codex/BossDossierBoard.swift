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
