import Foundation

public struct CodexCycleOverview: Equatable, Sendable {
    public struct TrialBoss: Hashable, Identifiable, Sendable {
        public let id: Int
        public let name: String
        /// The catalog entry's name is the Codex destination. Masked rooms never have a destination.
        public let catalogBoss: CatalogEndgame.Boss?
    }

    public let closes: Date
    public let countdown: String
    public let earnedStars: Int?
    public var maxStars: Int { AssaultCycle.maxStars }
    public let trialBosses: [TrialBoss]
    public let selectableBuffs: [CycleBuff]

    public init?(live: AssaultCycle? = nil, brief: DeadlyAssaultCycleBrief? = nil,
                 catalog: CatalogEndgame, now: Date, region: ServerRegion) {
        let live = live.flatMap { $0.opens <= now && now < $0.closes ? $0 : nil }
        let brief = brief.flatMap { $0.startsAt <= now && now < $0.endsAt ? $0 : nil }
        let lineup = catalog.assaultLineup(at: now)
        guard let closes = live?.closes ?? brief?.endsAt ?? lineup?.closes else { return nil }

        self.closes = closes
        countdown = DeadlyAssaultCycleBrief.countdown(endingAt: closes, at: now, region: region)
        earnedStars = live?.stars
        selectableBuffs = brief?.selectableBuffs ?? []

        func canonicalNames(_ names: [String]) -> [String] {
            names.filter { !CatalogEndgame.Boss.key($0).isEmpty }.map { name in
                Self.isMasked(name) ? name : catalog.boss(named: name)?.name ?? name
            }
        }
        let fromCatalog = canonicalNames(lineup?.bosses ?? [])
        let fromBrief = canonicalNames(brief?.stages.filter { $0.mode == .trial }.map(\.bossName) ?? [])
        let scheduled = Self.merge(fromBrief, with: fromCatalog)
        let recorded = canonicalNames(live?.runs.map(\.boss) ?? [])
        trialBosses = Self.merge(recorded, with: scheduled).prefix(3).enumerated().map { index, name in
            TrialBoss(id: index + 1, name: name, catalogBoss: Self.isMasked(name) ? nil : catalog.boss(named: name))
        }
    }

    private static func isMasked(_ name: String) -> Bool { name.contains("???") }

    private static func merge(_ primary: [String], with fallback: [String]) -> [String] {
        let primaryMasks = primary.count(where: isMasked)
        let fallbackMasks = fallback.count(where: isMasked)
        let primaryKeys = Set(primary.map(CatalogEndgame.Boss.key))
        let fallbackKeys = Set(fallback.map(CatalogEndgame.Boss.key))
        var seen: Set<String> = []

        // A partial run list has no room indices. An unmatched name may belong to a masked room.
        let recorded = primary.filter { name in
            if isMasked(name) { return true }
            let key = CatalogEndgame.Boss.key(name)
            return (fallbackMasks == 0 || fallbackKeys.contains(key)) && seen.insert(key).inserted
        }
        var matchedMasks = primaryMasks
        let supplemental = fallback.filter { name in
            if isMasked(name) {
                guard matchedMasks > 0 else { return true }
                matchedMasks -= 1
                return false
            }
            let key = CatalogEndgame.Boss.key(name)
            return (primaryMasks == 0 || primaryKeys.contains(key)) && seen.insert(key).inserted
        }
        return recorded + supplemental
    }
}
