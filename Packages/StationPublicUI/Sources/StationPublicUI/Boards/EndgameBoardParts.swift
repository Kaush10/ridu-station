import Foundation
import StationCore

public struct EndgameArchiveRow: Hashable, Identifiable, Sendable {
    public enum Mark: Hashable, Sendable {
        case rating(ShiyuCycle.Rating)
        case frontier(Int)
        case stars(Int)
    }

    public let ref: EndgameCycleRef
    public let opens: Date
    public let closes: Date
    public let score: Int?
    public let mark: Mark
    public let isOpen: Bool
    public let isBest: Bool
    public let availability: EndgameArchive.Availability
    public let firstReadAt: Date

    public var id: EndgameCycleRef { ref }
}

struct EndgameArchiveRows {
    let shiyu: [EndgameArchiveRow]
    let shiyuCycles: [ShiyuCycle]
    private(set) var assault: [EndgameArchiveRow]
    private(set) var assaultCycles: [AssaultCycle]
    private(set) var teams: [EndgameTeam] = []
    private(set) var live: EndgameBoard.AssaultLive?

    func hasSealedResults(_ ref: EndgameCycleRef) -> Bool {
        guard let live, ref == EndgameCycleRef(.assault, live.cycle.id) else { return false }
        return !live.afterglow.sealedBossKeys.isEmpty
    }

    init(_ inputs: PublicInputs) {
        let shiyuListed = inputs.uid.map { inputs.archive.endgame.shiyuCycles(of: $0) } ?? []
        let assaultListed = inputs.uid.map { inputs.archive.endgame.assaultCycles(of: $0) } ?? []
        let now = inputs.now
        shiyuCycles = shiyuListed.map(\.cycle)
        assaultCycles = assaultListed.map(\.cycle)

        let shiyuScores = shiyuListed.map { listed -> Int? in
            if case .cleared(_, _, let score) = listed.cycle.outcome { score } else { nil }
        }
        let shiyuBest = Self.best(shiyuScores)
        shiyu = shiyuListed.enumerated().map { index, listed in
            let cycle = listed.cycle
            let mark: EndgameArchiveRow.Mark = if case .cleared(let rating, _, _) = cycle.outcome {
                .rating(rating)
            } else {
                .frontier(cycle.outcome.frontier)
            }
            return EndgameArchiveRow(ref: EndgameCycleRef(.shiyu, cycle.id), opens: cycle.opens, closes: cycle.closes,
                                     score: shiyuScores[index], mark: mark,
                                     isOpen: cycle.opens <= now && now < cycle.closes, isBest: index == shiyuBest,
                                     availability: listed.availability, firstReadAt: listed.firstReadAt)
        }
        let assaultScores = assaultListed.map { $0.cycle.runs.isEmpty && $0.cycle.score == 0 ? nil : $0.cycle.score }
        let assaultBest = Self.best(assaultScores)
        assault = assaultListed.enumerated().map { index, listed in
            let cycle = listed.cycle
            return EndgameArchiveRow(ref: EndgameCycleRef(.assault, cycle.id), opens: cycle.opens, closes: cycle.closes,
                                     score: assaultScores[index], mark: .stars(cycle.stars),
                                     isOpen: cycle.opens <= now && now < cycle.closes, isBest: index == assaultBest,
                                     availability: listed.availability, firstReadAt: listed.firstReadAt)
        }

        teams = Self.flattenTeams(assaultCycles: assaultCycles, shiyuCycles: shiyuCycles)
        guard let current = assault.firstIndex(where: \.isOpen) else { return }
        let cycle = assaultCycles[current]
        let last = previous(sameModeAs: assault[current])
        let bosses = EndgameLineups(inputs).bosses(of: cycle, archive: self)
        let record = inputs.uid.flatMap { inputs.archive.endgame.assaultAfterglow(for: $0, cycleID: cycle.id) }
        let plan = EndgameAfterglowPlan.detect(cycle: cycle, bosses: bosses, last: last,
                                               archivedAssault: assaultCycles, record: record)
        // Only the reveal needs the new runs. Every archive reader gets the same visible scores.
        if !plan.sealedBossKeys.isEmpty {
            assaultCycles[current] = cycle.revealed(by: plan)
            teams = Self.flattenTeams(assaultCycles: assaultCycles, shiyuCycles: shiyuCycles)
            var scores = assault.map(\.score)
            scores[current] = plan.revealedCycleScore
            let best = Self.best(scores)
            assault = assault.enumerated().map { index, row in
                EndgameArchiveRow(ref: row.ref, opens: row.opens, closes: row.closes, score: scores[index],
                                  mark: index == current ? .stars(plan.revealedCycleStars) : row.mark,
                                  isOpen: row.isOpen, isBest: index == best, availability: row.availability,
                                  firstReadAt: row.firstReadAt)
            }
        }
        live = EndgameBoard.AssaultLive(cycle: cycle, last: last, best: assault.first(where: \.isBest),
                                        bosses: bosses, afterglow: plan)
    }

    func rows(_ mode: EndgameMode) -> [EndgameArchiveRow] {
        switch mode {
        case .shiyu: shiyu
        case .assault: assault
        }
    }

    func row(_ ref: EndgameCycleRef) -> EndgameArchiveRow? {
        rows(ref.mode).first { $0.ref == ref }
    }

    func shiyuCycle(_ id: Int) -> ShiyuCycle? { shiyuCycles.first { $0.id == id } }

    func assaultCycle(_ id: Int) -> AssaultCycle? { assaultCycles.first { $0.id == id } }

    func previous(sameModeAs row: EndgameArchiveRow) -> EndgameArchiveRow? {
        rows(row.ref.mode).first { $0.opens < row.opens }
    }

    private static func flattenTeams(assaultCycles: [AssaultCycle], shiyuCycles: [ShiyuCycle]) -> [EndgameTeam] {
        var result: [EndgameTeam] = []
        result.reserveCapacity(assaultCycles.count * 3 + shiyuCycles.count * 8)
        for cycle in assaultCycles {
            for run in cycle.runs {
                if let team = run.team { result.append(team) }
            }
        }
        for cycle in shiyuCycles {
            for frontier in cycle.frontiers {
                for node in frontier.nodes {
                    result.append(node.team)
                }
            }
        }
        return result
    }

    private static func best(_ scores: [Int?]) -> Int? {
        scores.indices.filter { scores[$0] != nil }.max { scores[$0]! < scores[$1]! || (scores[$0]! == scores[$1]! && $0 < $1) }
    }
}

nonisolated public struct EndgameFace: Hashable, Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let rarity: Rarity?
    public let attribute: Attribute?
    public let art: URL?
}

public struct EndgameLineup: Hashable, Sendable {
    public let agents: [EndgameFace]
    public let bangboo: EndgameFace?
    public let agentIDs: Set<AgentID>

    public var names: String { agents.map(\.name).joined(separator: " · ") }
}

public struct EndgameDelta: Hashable, Sendable {
    public let amount: Int
    /// When the cycle it compares against opened.
    public let since: Date
}

public struct EndgameRun: Hashable, Sendable {
    public let stars: Int
    public let score: Int
    public let lineup: EndgameLineup?
    public let delta: EndgameDelta?
}

public struct EndgameBossCard: Hashable, Identifiable, Sendable {
    public let name: String
    public let shortName: String
    public let weaknesses: [Attribute]
    public let resistances: [Attribute]
    public let buffs: [AssaultCycle.Buff]
    public let art: URL?
    public let run: EndgameRun?
    /// Teams kept on this phone that carry an agent of a weakness the catalog names; nil when no weakness is known.
    public let fits: Int?
    public let isAdversity: Bool
    public let stunDuration: TimeInterval?
    public let stunMultiplier: Double?
    public let suggestedSpecialty: Specialty?
    var stage: DeadlyAssaultStageBrief? = nil
    public let hasCompanionIntel: Bool

    public var id: String { isAdversity ? "adversity:\(name)" : name }

    public var showsAllResZero: Bool {
        weaknesses.isEmpty && resistances.isEmpty && hasCompanionIntel
    }

    public var rackLabel: String {
        Self.compactBossLabel(name: name, shortName: shortName)
    }

    nonisolated public static func compactBossLabel(name: String, shortName: String) -> String {
        if shortName != name, shortName.count <= 12 {
            return shortName
        }
        let cleaned = shortName
            .replacingOccurrences(of: "Corrupted Overlord ", with: "")
            .replacingOccurrences(of: "Notorious - ", with: "")
            .replacingOccurrences(of: "Dead End ", with: "")
            .replacingOccurrences(of: " Destroyer", with: "")
            .replacingOccurrences(of: "Black Veil ", with: "")
            .replacingOccurrences(of: "Unknown Corruption ", with: "")
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed.count <= 14 {
            return trimmed
        }
        return shortName.split(separator: " ").last.map(String.init) ?? shortName
    }
}

struct EndgameLineups {
    let catalog: PublicCatalog
    let roster: [HoYoLABAgentSummary]
    let companion: PublicCompanionState
    let remoteArt: Bool

    init(_ inputs: PublicInputs) {
        catalog = inputs.catalog
        roster = inputs.roster?.agents?.value ?? []
        companion = inputs.companion
        remoteArt = inputs.remoteArt
    }

    func face(_ agent: EndgameAgent) -> EndgameFace {
        let known = catalog.agent(agent.id)
        let resolvedName = known?.name ?? roster.first { $0.id == agent.id }?.name ?? "Agent \(agent.id.rawValue)"
        return EndgameFace(id: agent.id.rawValue, name: resolvedName, rarity: agent.rarity ?? known?.rarity,
                           attribute: agent.attribute ?? known?.attribute,
                           art: agent.icon ?? (remoteArt ? known?.circleIcon : nil))
    }

    func face(_ agent: HoYoLABAgentSummary) -> EndgameFace {
        EndgameFace(id: agent.id.rawValue, name: name(of: agent.id), rarity: agent.rarity, attribute: agent.attribute,
                    art: nil)
    }

    func name(of id: AgentID) -> String {
        catalog.agent(id)?.name ?? roster.first { $0.id == id }?.name ?? "Agent \(id.rawValue)"
    }

    func lineup(_ team: EndgameTeam) -> EndgameLineup {
        let bangboo = team.bangboo.map { bangboo in
            let known = catalog.bangboo(bangboo.id)
            return EndgameFace(id: bangboo.id, name: known?.name ?? "Bangboo",
                               rarity: bangboo.rarity, attribute: nil,
                               art: bangboo.icon ?? (remoteArt ? known?.portrait : nil))
        }
        return EndgameLineup(agents: team.agents.map(face), bangboo: bangboo, agentIDs: team.agentIDs)
    }

    func bosses(of cycle: AssaultCycle, archive: EndgameArchiveRows) -> [EndgameBossCard] {
        let brief = matchingBrief(for: cycle)
        func runs(_ entries: [AssaultCycle.Run], mode: DeadlyAssaultStageBrief.Mode) -> [EndgameBossCard] {
            let cards = entries.map { (name: $0.boss, weaknesses: companion.bossIntel(named: $0.boss)?.weaknesses ?? []) }
            let stages = brief?.matchingStages(cards, mode: mode, catalog: catalog.endgame)
            return entries.enumerated().map { index, entry in
                run(run: entry, in: cycle, archive: archive, isAdversity: mode == .adversity, stage: stages?[index])
            }
        }
        let trial = runs(cycle.runs, mode: .trial)
        let hard = runs(cycle.hardChallenges, mode: .adversity)
        let trialStages = brief?.stages.filter { $0.mode == .trial } ?? []
        let names = trialStages.isEmpty ? catalog.endgame.assaultLineup(opening: cycle.opens)?.bosses ?? [] : trialStages.map(\.bossName)
        let fought = Set(trial.map { CodexKey.normalize($0.stage?.bossName ?? $0.name) })
        let waiting = names.filter { !fought.contains(CodexKey.normalize($0)) }.prefix(max(0, 3 - trial.count)).map { name in
            boss(name, archive: archive, stageOverride: trialStages.first { $0.bossName == name })
        }
        let foughtHard = Set(hard.map { CodexKey.normalize($0.stage?.bossName ?? $0.name) })
        let waitingHard = cycle.hasHard ? (brief?.stages ?? [])
            .filter { $0.mode == .adversity && !foughtHard.contains(CodexKey.normalize($0.bossName)) }
            .map { boss($0.bossName, archive: archive, isAdversity: true, stageOverride: $0) } : []
        return trial + waiting + hard + waitingHard
    }

    func boss(_ name: String, archive: EndgameArchiveRows?, isAdversity: Bool = false,
              stageOverride: DeadlyAssaultStageBrief? = nil) -> EndgameBossCard {
        let bundled = PublicCatalog.bundled.endgame.boss(named: name)
        let known = catalog.endgame.boss(named: name)
        let intel = companion.bossIntel(named: name)
        let stage = stageOverride ?? companion.stageBrief(for: name)?.stage
        let weaknesses = stage?.weaknesses ?? mergedAttributes(known?.weaknesses, intel?.weaknesses, bundled?.weaknesses)
        let resistances = stage?.resistances ?? intel?.resistances ?? []
        let phase = intel?.phases.first
        let portrait = remoteArt ? catalog.bossPortrait(named: name, intel: intel) : nil
        return EndgameBossCard(
            name: name,
            shortName: name.contains("???") ? name : known?.shortName ?? bundled?.shortName ?? name,
            weaknesses: weaknesses,
            resistances: resistances,
            buffs: [],
            art: portrait ?? archive.flatMap { art(of: name, in: $0.assaultCycles) },
            run: nil,
            fits: archive.flatMap { fits(weaknesses: weaknesses, teams: $0.teams) },
            isAdversity: isAdversity || stage?.mode == .adversity,
            stunDuration: phase?.stunDuration,
            stunMultiplier: phase?.stunMultiplier,
            suggestedSpecialty: stage?.suggestedSpecialty,
            stage: stage, hasCompanionIntel: intel != nil || stage != nil
        )
    }

    private func run(run: AssaultCycle.Run, in cycle: AssaultCycle, archive: EndgameArchiveRows,
                     isAdversity: Bool, stage: DeadlyAssaultStageBrief?) -> EndgameBossCard {
        let known = catalog.endgame.boss(named: run.boss)
        let intel = companion.bossIntel(named: run.boss)
        let weaknesses = stage?.weaknesses ?? mergedAttributes(known?.weaknesses, intel?.weaknesses)
        let resistances = stage?.resistances ?? intel?.resistances ?? []
        let phase = intel?.phases.first
        let earlier = archive.assaultCycles.lazy
            .filter { $0.opens < cycle.opens }
            .compactMap { older in
                let pool = isAdversity ? older.hardChallenges : older.runs
                return pool.first { $0.boss == run.boss }.map { (older.opens, $0.score) }
            }
            .first
        let portrait = remoteArt ? catalog.bossPortrait(named: run.boss, intel: intel) : nil
        return EndgameBossCard(
            name: run.boss,
            shortName: run.boss.contains("???") ? run.boss : known?.shortName ?? PublicCatalog.bundled.endgame.boss(named: run.boss)?.shortName ?? run.boss,
            weaknesses: weaknesses,
            resistances: resistances,
            buffs: run.buffs,
            art: portrait ?? run.portraitURL ?? art(of: run.boss, in: archive.assaultCycles),
            run: EndgameRun(stars: run.stars, score: run.score, lineup: run.team.map(lineup),
                            delta: earlier.map { EndgameDelta(amount: run.score - $0.1, since: $0.0) }),
            fits: nil,
            isAdversity: isAdversity,
            stunDuration: phase?.stunDuration,
            stunMultiplier: phase?.stunMultiplier,
            suggestedSpecialty: stage?.suggestedSpecialty,
            stage: stage, hasCompanionIntel: intel != nil || stage != nil
        )
    }

    private func matchingBrief(for cycle: AssaultCycle) -> DeadlyAssaultCycleBrief? {
        let candidates = [companion.currentAssaultBrief].compactMap { $0 } + companion.recentAssaultBriefs
        return candidates.first { abs($0.startsAt.timeIntervalSince(cycle.opens)) < 48 * 3600 }
    }

    private func mergedAttributes(_ sources: [Attribute]?...) -> [Attribute] {
        for source in sources {
            if let source, !source.isEmpty { return source }
        }
        return []
    }

    private func art(of boss: String, in cycles: [AssaultCycle]) -> URL? {
        cycles.lazy.compactMap { cycle in
            (cycle.runs + cycle.hardChallenges).first { $0.boss == boss }.flatMap { $0.portraitURL }
        }.first
    }

    private func fits(weaknesses: [Attribute], teams: [EndgameTeam]) -> Int? {
        guard !weaknesses.isEmpty else { return nil }
        let fitting = teams.filter { team in team.agents.contains { $0.attribute.map(weaknesses.contains) ?? false } }
        return Set(fitting.map(\.agentIDs)).count
    }
}

public struct EndgameResetTrack: Hashable, Sendable {
    public enum Kind: CaseIterable, Hashable, Sendable {
        case assaultCloses, assaultOpens, shiyuResets
    }

    public struct Pin: Hashable, Sendable {
        public let kind: Kind
        public let fraction: Double
        public let day: Int
    }

    public static let dayCount = 8

    /// Each day's midnight, today first.
    public let days: [Date]
    public let elapsed: Double
    public let pins: [Pin]

    init(now: Date, timeZone: TimeZone, shiyu: EndgameBoard.ShiyuPanel, assault: EndgameBoard.AssaultPanel,
         nextAssault: Date?) {
        let calendar = EndgameFormat.calendar(for: timeZone)
        let start = calendar.startOfDay(for: now)
        days = (0..<Self.dayCount).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let span = TimeInterval(Self.dayCount * 86_400)
        elapsed = now.timeIntervalSince(start) / span
        var marks: [(Kind, Date)] = []
        switch assault {
        case .live(let live): marks.append((.assaultCloses, live.cycle.closes))
        case .unlinked(_, let closes, _): marks.append((.assaultCloses, closes))
        case .tallying, .unknown: break
        }
        if let nextAssault { marks.append((.assaultOpens, nextAssault)) }
        switch shiyu {
        case .live(let live): marks.append((.shiyuResets, live.cycle.closes))
        case .resets(_, let closes): marks.append((.shiyuResets, closes))
        case .unknown: break
        }
        pins = marks.compactMap { kind, date in
            let fraction = date.timeIntervalSince(start) / span
            guard fraction >= 0, fraction < 1 else { return nil }
            return Pin(kind: kind, fraction: fraction, day: Int(fraction * Double(Self.dayCount)))
        }
    }
}

public struct EndgameSeason: Hashable, Sendable {
    public static let chartMinimum = 3

    /// Both modes, newest first.
    public let rows: [EndgameArchiveRow]
    /// Scored cycles, oldest first.
    public let shiyuPoints: [EndgameArchiveRow]
    public let assaultPoints: [EndgameArchiveRow]
    public let shiyuBars: [EndgameArchiveRow]
    public let assaultBars: [EndgameArchiveRow]
    /// When this phone first read any cycle.
    public let since: Date?
    /// The first cycle HoYoLAB still serves; everything older lives only on this phone.
    public let hoyolabFrom: Date?

    init(_ archive: EndgameArchiveRows) {
        let assault = archive.assault
        rows = (archive.shiyu + assault).sorted { ($0.opens, $0.ref.mode.rawValue) > ($1.opens, $1.ref.mode.rawValue) }
        shiyuPoints = archive.shiyu.filter { $0.score != nil }.reversed()
        assaultPoints = assault.filter { $0.score != nil }.reversed()
        shiyuBars = Array(archive.shiyu.prefix(5).reversed())
        assaultBars = Array(assault.prefix(4).reversed())
        since = rows.map(\.firstReadAt).min()
        hoyolabFrom = rows.filter { $0.availability == .onThisPhoneAndHoYoLAB }.map(\.opens).min()
    }

    public var showsChart: Bool { max(shiyuPoints.count, assaultPoints.count) >= Self.chartMinimum }

    public var isAllFromHoYoLAB: Bool { rows.allSatisfy { $0.availability == .onThisPhoneAndHoYoLAB } }
}

struct EndgameBarScale: Hashable {
    static let lowestScoreFill = 0.08
    static let bestScoreHeadroom = 1.03

    let range: ClosedRange<Int>

    init(scores: [Int]) {
        let low = scores.min() ?? 0
        range = low...max(low, Int(Double(scores.max() ?? 0) * Self.bestScoreHeadroom))
    }

    func fraction(_ score: Int?) -> Double {
        guard let score else { return 0 }
        let share = Double(score - range.lowerBound) / Double(max(1, range.upperBound - range.lowerBound))
        return Self.lowestScoreFill + (1 - Self.lowestScoreFill) * share
    }
}
