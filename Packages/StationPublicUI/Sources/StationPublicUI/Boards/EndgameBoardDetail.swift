import Foundation
import StationCore

public enum EndgameCycleDetail: Hashable, Sendable {
    case assault(Assault)
    case shiyu(Shiyu)

    public struct Assault: Hashable, Sendable {
        public let row: EndgameArchiveRow
        public let cycle: AssaultCycle
        public let last: EndgameArchiveRow?
        public let bosses: [EndgameBossCard]
        public let suggestion: Suggestion?
        public let cover: [Cover]

        let canCompare: Bool

        public var scoreChange: Int? { canCompare ? last?.score.map { cycle.score - $0 } : nil }

        public var starsChange: Int? {
            guard canCompare, case .stars(let stars)? = last?.mark else { return nil }
            return cycle.stars - stars
        }
    }

    /// Owned agents of the weakest boss's weakness who sat this cycle out.
    public struct Suggestion: Hashable, Sendable {
        public let boss: EndgameBossCard
        public let weakness: Attribute
        public let agents: [EndgameFace]
    }

    /// Whether the team that fought a boss carried an agent of its weakness.
    public struct Cover: Hashable, Identifiable, Sendable {
        public let boss: EndgameBossCard
        public let weakness: Attribute
        public let agent: String?

        public var id: String { boss.id }
    }

    public struct Shiyu: Hashable, Sendable {
        public let row: EndgameArchiveRow
        public let cycle: ShiyuCycle
        public let last: EndgameArchiveRow?
        public let sides: [EndgameBoard.ShiyuSide]

        public var scoreChange: Int? {
            guard let score = row.score, let last = last?.score else { return nil }
            return score - last
        }
    }

    public static let suggestionSize = 3

    public init?(_ inputs: PublicInputs, ref: EndgameCycleRef) {
        let archive = EndgameArchiveRows(inputs)
        let lineups = EndgameLineups(inputs)
        guard let row = archive.row(ref) else { return nil }
        switch ref.mode {
        case .assault:
            guard let cycle = archive.assaultCycle(ref.id) else { return nil }
            let bosses = lineups.bosses(of: cycle, archive: archive)
            let ran = Set(cycle.runs.flatMap { $0.team?.agentIDs ?? [] })
            let suggestion = bosses
                .filter { ($0.run?.stars ?? 0) < 3 && !$0.weaknesses.isEmpty }
                .min { ($0.run?.stars ?? 0) < ($1.run?.stars ?? 0) }
                .flatMap { boss -> Suggestion? in
                    let weakness = boss.weaknesses[0]
                    let agents = (inputs.roster?.agents?.value ?? [])
                        .filter { $0.attribute == weakness && !ran.contains($0.id) }
                        .sorted { ($0.level, $0.rarity ?? .b, $1.name) > ($1.level, $1.rarity ?? .b, $0.name) }
                        .prefix(Self.suggestionSize)
                        .map(lineups.face)
                    return agents.isEmpty ? nil : Suggestion(boss: boss, weakness: weakness, agents: agents)
                }
            let cover = bosses.compactMap { boss -> Cover? in
                guard boss.id != suggestion?.boss.id, let weakness = boss.weaknesses.first,
                      let lineup = boss.run?.lineup else { return nil }
                return Cover(boss: boss, weakness: weakness, agent: lineup.agents.first { $0.attribute == weakness }?.name)
            }
            self = .assault(Assault(row: row, cycle: cycle, last: archive.previous(sameModeAs: row), bosses: bosses,
                                    suggestion: suggestion, cover: cover,
                                    canCompare: !archive.hasSealedResults(ref) && (!row.isOpen || cycle.hasFullTrial)))
        case .shiyu:
            guard let cycle = archive.shiyuCycle(ref.id) else { return nil }
            let sides = (cycle.critical?.nodes ?? []).enumerated().map { index, node in
                EndgameBoard.ShiyuSide(number: index + 1, score: node.score, clearSeconds: node.clearSeconds,
                                       lineup: lineups.lineup(node.team))
            }
            self = .shiyu(Shiyu(row: row, cycle: cycle, last: archive.previous(sameModeAs: row), sides: sides))
        }
    }
}

public struct EndgameShareCard: Hashable, Sendable {
    public struct Boss: Hashable, Identifiable, Sendable {
        public let name: String
        public let shortLabel: String
        public let art: URL?
        public let stars: Int
        public let score: Int
        public let weakness: Attribute?
        public let isHighlight: Bool

        public var id: String { name }

        public init(name: String, shortLabel: String? = nil, art: URL?, stars: Int, score: Int = 0,
                    weakness: Attribute? = nil, isHighlight: Bool = false) {
            self.name = name
            self.shortLabel = shortLabel ?? EndgameBossCard.compactBossLabel(name: name, shortName: name)
            self.art = art
            self.stars = stars
            self.score = score
            self.weakness = weakness
            self.isHighlight = isHighlight
        }
    }

    public let ref: EndgameCycleRef
    public let nickname: String
    public let level: Int
    public let uid: GameUID
    public let region: ServerRegion
    public let opens: Date
    public let closes: Date
    public let isOpen: Bool
    public let assault: AssaultCycle?
    public let shiyu: ShiyuCycle?
    public let bosses: [Boss]
    public let hero: URL?
    public let heroName: String?
    public let cycleChange: Int?
    public let spotlightBossIndex: Int?
    public let spotlightDelta: Int?
    public let spotlightIsNewBest: Bool
    public let stickerAgentIDs: [AgentID]

    public var spotlightBoss: Boss? {
        guard let index = spotlightBossIndex, bosses.indices.contains(index) else { return bosses.first }
        return bosses[index]
    }

    public init?(_ inputs: PublicInputs, ref: EndgameCycleRef) {
        let archive = EndgameArchiveRows(inputs)
        let lineups = EndgameLineups(inputs)
        guard let role = inputs.account.role, let row = archive.row(ref) else { return nil }
        self.ref = ref
        nickname = role.nickname
        level = role.level
        uid = role.uid
        region = role.region
        opens = row.opens
        closes = row.closes
        isOpen = row.isOpen
        let moment = min(inputs.now, row.closes.addingTimeInterval(-1))
        let previousRow = archive.previous(sameModeAs: row)
        let assaultCycle: AssaultCycle?
        let shiyuCycle: ShiyuCycle?
        switch ref.mode {
        case .assault:
            assaultCycle = archive.assaultCycle(ref.id)
            shiyuCycle = archive.shiyuCycles.first { $0.opens <= moment && moment < $0.closes }
            if let cycle = assaultCycle, !archive.hasSealedResults(ref), !row.isOpen || cycle.hasFullTrial {
                cycleChange = previousRow?.score.map { cycle.score - $0 }
            } else {
                cycleChange = nil
            }
        case .shiyu:
            shiyuCycle = archive.shiyuCycle(ref.id)
            assaultCycle = archive.assaultCycles.first { $0.opens <= moment && moment < $0.closes }
            cycleChange = previousRow?.score.flatMap { prev in row.score.map { $0 - prev } }
        }
        assault = assaultCycle
        shiyu = shiyuCycle
        let featured = ref.mode == .assault ? assaultCycle : nil
        let runs = featured?.runs ?? []
        let bossCards = featured.map { lineups.bosses(of: $0, archive: archive) } ?? []
        let afterglowPlan = featured.map { cycle in
            EndgameAfterglowPlan.detect(
                cycle: cycle,
                bosses: bossCards,
                last: ref.mode == .assault ? previousRow : nil,
                archivedAssault: archive.assaultCycles,
                record: inputs.uid.flatMap { inputs.archive.endgame.assaultAfterglow(for: $0, cycleID: cycle.id) }
            )
        }
        let spotlightName = afterglowPlan?.spotlightBoss?.name
        let spotlightKey = spotlightName.map(EndgameAfterglowRecord.bossKey)
        var resolvedBosses: [Boss] = []
        var highlightIndex: Int?
        for (index, run) in runs.enumerated() {
            let key = EndgameAfterglowRecord.bossKey(run.boss)
            let card = bossCards.first { EndgameAfterglowRecord.bossKey($0.name) == key }
            let isHighlight = spotlightKey != nil ? key == spotlightKey : false
            if isHighlight { highlightIndex = index }
            resolvedBosses.append(Boss(
                name: run.boss,
                shortLabel: card?.rackLabel ?? EndgameBossCard.compactBossLabel(name: run.boss, shortName: run.boss),
                art: card?.art ?? run.portraitURL,
                stars: run.stars,
                score: run.score,
                weakness: card?.weaknesses.first,
                isHighlight: isHighlight
            ))
        }
        if highlightIndex == nil, !resolvedBosses.isEmpty {
            highlightIndex = resolvedBosses.indices.max { resolvedBosses[$0].score < resolvedBosses[$1].score }
            if let idx = highlightIndex {
                let target = resolvedBosses[idx]
                resolvedBosses[idx] = Boss(name: target.name, shortLabel: target.shortLabel, art: target.art,
                                           stars: target.stars, score: target.score, weakness: target.weakness,
                                           isHighlight: true)
            }
        }
        bosses = resolvedBosses
        spotlightBossIndex = highlightIndex
        if let key = spotlightKey, let plan = afterglowPlan {
            spotlightIsNewBest = plan.newBestKeys.contains(key)
            if let beatDelta = plan.newBestDeltasByKey[key], beatDelta > 0 {
                spotlightDelta = beatDelta
            } else if let bossDelta = bossCards.first(where: { EndgameAfterglowRecord.bossKey($0.name) == key })?.run?.delta?.amount,
                      bossDelta > 0 {
                spotlightDelta = bossDelta
            } else {
                spotlightDelta = nil
            }
            stickerAgentIDs = plan.spotlightAgentIDs
        } else {
            spotlightIsNewBest = false
            spotlightDelta = nil
            stickerAgentIDs = []
        }
        let teams: [EndgameTeam] = ref.mode == .assault
            ? runs.sorted { $0.score > $1.score }.compactMap(\.team)
            : (shiyu?.critical?.nodes ?? []).sorted { ($0.score ?? 0) > ($1.score ?? 0) }.map(\.team)
        let lead = teams.flatMap(\.agents).map(\.id).first
        hero = inputs.remoteArt ? lead.flatMap { inputs.catalog.agent($0)?.portrait } : nil
        heroName = lead.map { lineups.name(of: $0) }
    }
}
