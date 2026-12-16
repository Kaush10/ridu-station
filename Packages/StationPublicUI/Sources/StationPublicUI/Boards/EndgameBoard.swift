import Foundation
import StationCore
import StationDesignKit

public enum EndgameMode: String, CaseIterable, Hashable, Sendable {
    case shiyu, assault
}

public struct EndgameCycleRef: Hashable, Sendable {
    public let mode: EndgameMode
    public let id: Int

    public init(_ mode: EndgameMode, _ id: Int) {
        self.mode = mode
        self.id = id
    }
}

extension AssaultCycle {
    // Compare a live total only once all three trial bosses have a result. Adversity is separate.
    var hasFullTrial: Bool { runs.count >= 3 }
}

public struct EndgameBoard: Hashable, Sendable {
    struct Input: Equatable {
        let now: Date
        let uid: GameUID?
        let region: ServerRegion
        let isLinked: Bool
        let endgame: EndgameArchive
        let catalog: PublicCatalog
        let agents: [HoYoLABAgentSummary]?
        let currentAssault: DeadlyAssaultCycleBrief?
        let recentAssault: [DeadlyAssaultCycleBrief]
        let bosses: [String: BossIntel]
        let remoteArt: Bool
        let scans: [EndgameScanRecord]

        init(_ inputs: PublicInputs) {
            now = inputs.now
            uid = inputs.uid
            region = inputs.region
            isLinked = inputs.account.isLinked
            endgame = inputs.archive.endgame
            catalog = inputs.catalog
            agents = inputs.roster?.agents?.value
            currentAssault = inputs.companion.currentAssaultBrief
            recentAssault = inputs.companion.recentAssaultBriefs
            bosses = inputs.companion.bossesByKey
            remoteArt = inputs.remoteArt
            scans = inputs.savedScans
        }
    }

    public enum ShiyuPanel: Hashable, Sendable {
        case live(ShiyuLive)
        case resets(opens: Date, closes: Date)
        case unknown
    }

    public struct ShiyuLive: Hashable, Sendable {
        public let cycle: ShiyuCycle
        public let frontier: Int
        public let best: EndgameArchiveRow?
        public let toBeat: EndgameArchiveRow?
        public let sides: [ShiyuSide]

        public var score: Int? {
            if case .cleared(_, _, let score) = cycle.outcome { score } else { nil }
        }
    }

    public struct ShiyuSide: Hashable, Sendable {
        public let number: Int
        public let score: Int?
        public let clearSeconds: Int?
        public let lineup: EndgameLineup
    }

    public enum AssaultPanel: Hashable, Sendable {
        case live(AssaultLive)
        case tallying(AssaultTally)
        case unlinked(opens: Date, closes: Date, bosses: [EndgameBossCard])
        case unknown
    }

    public struct AssaultLive: Hashable, Sendable {
        public let cycle: AssaultCycle
        public let last: EndgameArchiveRow?
        public let best: EndgameArchiveRow?
        public let bosses: [EndgameBossCard]
        public let afterglow: EndgameAfterglowPlan

        public var change: Int? {
            guard cycle.hasFullTrial, afterglow.sealedBossKeys.isEmpty else { return nil }
            return last?.score.map { cycle.score - $0 }
        }
        public var bossesTried: Int { cycle.runs.count }
    }

    public struct AssaultTally: Hashable, Sendable {
        public let cycle: AssaultCycle
        public let last: EndgameArchiveRow?
        public let next: AssaultNext?

        public var change: Int? { last?.score.map { cycle.score - $0 } }
    }

    public struct AssaultNext: Hashable, Sendable {
        public let opens: Date
        public let closes: Date
        public let bosses: [EndgameBossCard]
    }

    public let now: Date
    public let isLinked: Bool
    public let lip: LipTone
    public let readout: String
    public let shiyu: ShiyuPanel
    public let assault: AssaultPanel
    public let track: EndgameResetTrack
    public let season: EndgameSeason
    /// The cycle the head's share key opens: the open Deadly Assault, else the open Shiyu Defense.
    public let shareable: EndgameCycleRef?
    /// Each unattempted boss's first choice from this cycle's newest Squad Scan.
    public private(set) var savedSquads: [EndgameBossCard.ID: EndgameSavedSquad] = [:]

    public init(_ inputs: PublicInputs) {
        let now = inputs.now
        let archive = EndgameArchiveRows(inputs)
        let catalog = inputs.catalog.endgame
        let lineups = EndgameLineups(inputs)
        self.now = now
        isLinked = inputs.account.isLinked

        let shiyuNow = archive.shiyu.first { $0.isOpen }
        if let row = shiyuNow, let cycle = archive.shiyuCycle(row.ref.id) {
            let sides = (cycle.critical?.nodes ?? []).enumerated().map { index, node in
                ShiyuSide(number: index + 1, score: node.score, clearSeconds: node.clearSeconds,
                          lineup: lineups.lineup(node.team))
            }
            shiyu = .live(ShiyuLive(cycle: cycle, frontier: cycle.outcome.frontier, best: archive.shiyu.first(where: \.isBest),
                                    toBeat: cycle.outcome == .notAttempted ? archive.previous(sameModeAs: row) : nil, sides: sides))
        } else if !isLinked {
            let window = catalog.shiyuWindow(at: now, on: inputs.region)
            shiyu = .resets(opens: window.opens, closes: window.closes)
        } else {
            shiyu = .unknown
        }

        let assaultNow = archive.assault.first { $0.isOpen }
        let assaultLast = archive.assault.first { $0.closes <= now }
        if let row = assaultNow, let cycle = archive.assaultCycle(row.ref.id) {
            let lastRow = archive.previous(sameModeAs: row)
            let bosses = lineups.bosses(of: cycle, archive: archive)
            let record = inputs.uid.flatMap { inputs.archive.endgame.assaultAfterglow(for: $0, cycleID: cycle.id) }
            let afterglow = EndgameAfterglowPlan.detect(cycle: cycle, bosses: bosses, last: lastRow,
                                                        archivedAssault: archive.assaultCycles, record: record)
            assault = .live(AssaultLive(cycle: cycle, last: lastRow,
                                        best: archive.assault.first(where: \.isBest),
                                        bosses: bosses, afterglow: afterglow))
        } else if isLinked, let row = assaultLast, let cycle = archive.assaultCycle(row.ref.id),
                  let next = catalog.nextAssaultLineup(after: now), cycle.closes <= now, now < next.opens {
            assault = .tallying(AssaultTally(cycle: cycle, last: archive.previous(sameModeAs: row),
                                             next: AssaultNext(opens: next.opens, closes: next.closes,
                                                               bosses: next.bosses.map { lineups.boss($0, archive: archive) })))
        } else if !isLinked, let brief = inputs.activeAssaultBrief {
            assault = .unlinked(opens: brief.startsAt, closes: brief.endsAt,
                                bosses: brief.stages.map {
                                    lineups.boss($0.bossName, archive: nil, isAdversity: $0.mode == .adversity,
                                                 stageOverride: $0)
                                })
        } else if !isLinked, let lineup = inputs.activeAssaultLineup {
            assault = .unlinked(opens: lineup.opens, closes: lineup.closes,
                                bosses: lineup.bosses.map { lineups.boss($0, archive: nil) })
        } else {
            assault = .unknown
        }

        lip = Self.lip(shiyu: shiyu, assault: assault, now: now)
        readout = Self.readout(shiyu: shiyu, assault: assault, now: now)
        track = EndgameResetTrack(now: now, timeZone: inputs.region.timeZone, shiyu: shiyu, assault: assault,
                                  nextAssault: catalog.nextAssaultLineup(after: now)?.opens ?? inputs.nextAssaultBrief?.startsAt)
        season = EndgameSeason(archive, assault: assault)
        shareable = assaultNow?.ref ?? shiyuNow?.ref
        savedSquads = EndgameSquadScanPlanner.savedSquads(inputs: inputs, board: self)
    }

    /// The soonest closing on the head, which names the server's daily reset time.
    public var resetsAt: Date? {
        var closes: [Date] = []
        switch shiyu {
        case .live(let live): closes.append(live.cycle.closes)
        case .resets(_, let date): closes.append(date)
        case .unknown: break
        }
        switch assault {
        case .live(let live): closes.append(live.cycle.closes)
        case .unlinked(_, let date, _): closes.append(date)
        case .tallying, .unknown: break
        }
        return closes.min()
    }

    public var assaultLeads: Bool {
        let shiyuCloses: Date? = switch shiyu {
        case .live(let live): live.cycle.closes
        case .resets(_, let closes): closes
        case .unknown: nil
        }
        let assaultCloses: Date? = switch assault {
        case .live(let live): live.cycle.closes
        case .unlinked(_, let closes, _): closes
        case .tallying, .unknown: nil
        }
        guard let assaultCloses else { return false }
        guard let shiyuCloses else { return true }
        return assaultCloses < shiyuCloses
    }

    public var headStatus: PublicHeadEndgameStatus? {
        if assaultLeads {
            switch assault {
            case .live(let live):
                let left = live.cycle.closes.timeIntervalSince(now)
                let stars = live.afterglow.sealedBossKeys.isEmpty
                    ? live.bosses.prefix(3).map { $0.run?.stars ?? 0 }
                    : live.afterglow.baselineBossStars
                let padded = Array(stars.prefix(3)) + Array(repeating: 0, count: max(0, 3 - stars.count))
                return PublicHeadEndgameStatus(
                    mode: .assault(bossStars: padded),
                    timer: Self.closesIn(left),
                    isUrgent: left <= urgentWindow && live.afterglow.revealedCycleStars < AssaultCycle.maxStars,
                    accessibilitySummary: readout.lowercased()
                )
            case .unlinked(_, let closes, _):
                let left = closes.timeIntervalSince(now)
                return PublicHeadEndgameStatus(
                    mode: .assault(bossStars: [0, 0, 0]),
                    timer: Self.closesIn(left),
                    isUrgent: left <= urgentWindow,
                    accessibilitySummary: readout.lowercased()
                )
            case .tallying, .unknown:
                break
            }
        }
        switch shiyu {
        case .live(let live):
            let left = live.cycle.closes.timeIntervalSince(now)
            return PublicHeadEndgameStatus(
                mode: .shiyu(cleared: live.frontier, total: ShiyuCycle.frontierCount,
                             rating: live.cycle.outcome.rating?.rawValue),
                timer: Self.closesIn(left),
                isUrgent: left <= urgentWindow && live.cycle.outcome.rating != .sPlus,
                accessibilitySummary: readout.lowercased()
            )
        case .resets(_, let closes):
            let left = closes.timeIntervalSince(now)
            return PublicHeadEndgameStatus(
                mode: .shiyu(cleared: 0, total: ShiyuCycle.frontierCount, rating: nil),
                timer: Self.closesIn(left),
                isUrgent: left <= urgentWindow,
                accessibilitySummary: readout.lowercased()
            )
        case .unknown:
            return nil
        }
    }

    static func lip(shiyu: ShiyuPanel, assault: AssaultPanel, now: Date) -> LipTone {
        var closing: [(closes: Date, isComplete: Bool)] = []
        switch shiyu {
        case .live(let live):
            let cleared = live.cycle.outcome.rating == .sPlus || live.cycle.outcome.rating == .s
            closing.append((live.cycle.closes, cleared))
        case .resets(_, let closes): closing.append((closes, false))
        case .unknown: break
        }
        switch assault {
        case .live(let live): closing.append((live.cycle.closes, live.afterglow.revealedCycleStars >= AssaultCycle.maxStars))
        case .unlinked(_, let closes, _): closing.append((closes, false))
        case .tallying, .unknown: break
        }
        if closing.contains(where: { !$0.isComplete && $0.closes.timeIntervalSince(now) <= urgentWindow }) { return .amber }
        if closing.count == 2, closing.allSatisfy(\.isComplete) { return .green }
        return .unlit
    }

    static func readout(shiyu: ShiyuPanel, assault: AssaultPanel, now: Date) -> String {
        var parts: [String] = []
        var closes: [Date] = []
        switch shiyu {
        case .live(let live):
            if case .cleared(let rating, _, _) = live.cycle.outcome {
                parts.append("SHIYU \(rating.rawValue)")
            } else {
                parts.append("SHIYU \(live.frontier)/\(ShiyuCycle.frontierCount)")
            }
            closes.append(live.cycle.closes)
        case .resets(_, let resets):
            parts.append("SHIYU \(countdown(resets.timeIntervalSince(now)))")
        case .unknown: break
        }
        switch assault {
        case .live(let live):
            parts.append("ASSAULT \(live.afterglow.revealedCycleStars)/\(AssaultCycle.maxStars)")
            closes.append(live.cycle.closes)
        case .tallying(let tally):
            parts.append("ASSAULT FINAL \(tally.cycle.stars)/\(AssaultCycle.maxStars)")
        case .unlinked(_, let closes, _):
            parts.append("ASSAULT \(countdown(closes.timeIntervalSince(now)))")
        case .unknown: break
        }
        if let soonest = closes.min() {
            parts.append(closesIn(soonest.timeIntervalSince(now)))
        }
        return parts.isEmpty ? "ENDGAME" : parts.joined(separator: " · ")
    }

    static func countdown(_ interval: TimeInterval) -> String {
        guard interval >= 86_400 else { return closesIn(interval) }
        let hours = Int(interval) / 3600
        return "\(hours / 24)D \(hours % 24)H"
    }

    static func closesIn(_ interval: TimeInterval) -> String {
        if interval >= 86_400 { return "\(Int(interval) / 86_400)D" }
        return "\(max(1, Int((interval / 3600).rounded(.up))))H"
    }
}

extension ShiyuCycle.Outcome {
    var frontier: Int {
        switch self {
        case .notAttempted: 0
        case .reached(let frontier): frontier
        case .cleared(_, let frontier, _): frontier
        }
    }
}
