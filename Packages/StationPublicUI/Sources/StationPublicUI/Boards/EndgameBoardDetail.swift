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

        public var scoreChange: Int? { last?.score.map { cycle.score - $0 } }

        public var starsChange: Int? {
            guard case .stars(let stars)? = last?.mark else { return nil }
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
                                    suggestion: suggestion, cover: cover))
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
        public let art: URL?
        public let stars: Int

        public var id: String { name }
    }

    public let ref: EndgameCycleRef
    public let nickname: String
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

    public init?(_ inputs: PublicInputs, ref: EndgameCycleRef) {
        let archive = EndgameArchiveRows(inputs)
        guard let role = inputs.account.role, let row = archive.row(ref) else { return nil }
        self.ref = ref
        nickname = role.nickname
        uid = role.uid
        region = role.region
        opens = row.opens
        closes = row.closes
        isOpen = row.isOpen
        let moment = min(inputs.now, row.closes.addingTimeInterval(-1))
        switch ref.mode {
        case .assault:
            assault = archive.assaultCycle(ref.id)
            shiyu = archive.shiyuCycles.first { $0.opens <= moment && moment < $0.closes }
        case .shiyu:
            shiyu = archive.shiyuCycle(ref.id)
            assault = archive.assaultCycles.first { $0.opens <= moment && moment < $0.closes }
        }
        let runs = assault?.runs ?? []
        bosses = runs.map { Boss(name: $0.boss, art: $0.bossArt ?? $0.bossIcon, stars: $0.stars) }
        let teams: [EndgameTeam] = ref.mode == .assault
            ? runs.sorted { $0.score > $1.score }.compactMap(\.team)
            : (shiyu?.critical?.nodes ?? []).sorted { ($0.score ?? 0) > ($1.score ?? 0) }.map(\.team)
        let lead = teams.flatMap(\.agents).map(\.id).first
        hero = inputs.remoteArt ? lead.flatMap { inputs.catalog.agent($0)?.portrait } : nil
        heroName = lead.map { EndgameLineups(inputs).name(of: $0) }
    }
}
