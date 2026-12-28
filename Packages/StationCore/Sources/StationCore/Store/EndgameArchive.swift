import Foundation

protocol StoreEndgameCycle: Hashable, Codable, Sendable {
    var id: Int { get }
    var opens: Date { get }
}

extension ShiyuCycle: StoreEndgameCycle {}
extension AssaultCycle: StoreEndgameCycle {}

public struct EndgameAfterglowRecord: Hashable, Codable, Sendable {
    public struct RunBaseline: Hashable, Codable, Sendable {
        public var stars: Int
        public var score: Int

        public init(stars: Int, score: Int) {
            self.stars = stars
            self.score = score
        }
    }

    public var cycleID: Int
    public var baselineRuns: [String: RunBaseline]
    public var newBestBosses: Set<String>
    public var newBestDeltas: [String: Int]
    public var cycleCompleteRevealed: Bool

    public init(cycleID: Int, baselineRuns: [String: RunBaseline] = [:], newBestBosses: Set<String> = [],
                newBestDeltas: [String: Int] = [:], cycleCompleteRevealed: Bool = false) {
        self.cycleID = cycleID
        self.baselineRuns = baselineRuns
        self.newBestBosses = newBestBosses
        self.newBestDeltas = newBestDeltas
        self.cycleCompleteRevealed = cycleCompleteRevealed
    }

    private enum CodingKeys: String, CodingKey {
        case cycleID, baselineRuns, newBestBosses, newBestDeltas, cycleCompleteRevealed
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        cycleID = try container.decode(Int.self, forKey: .cycleID)
        baselineRuns = try container.decodeIfPresent([String: RunBaseline].self, forKey: .baselineRuns) ?? [:]
        newBestBosses = try container.decodeIfPresent(Set<String>.self, forKey: .newBestBosses) ?? []
        newBestDeltas = try container.decodeIfPresent([String: Int].self, forKey: .newBestDeltas) ?? [:]
        cycleCompleteRevealed = try container.decodeIfPresent(Bool.self, forKey: .cycleCompleteRevealed) ?? false
    }

    public static func bossKey(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: #"[‐‑‒–—−]"#, with: "-", options: .regularExpression)
            .replacingOccurrences(of: "_", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    public static func seeded(from cycle: AssaultCycle) -> EndgameAfterglowRecord {
        var runs: [String: RunBaseline] = [:]
        for run in cycle.runs {
            let key = bossKey(run.boss)
            guard !key.isEmpty else { continue }
            let existing = runs[key]
            runs[key] = RunBaseline(stars: max(0, existing?.stars ?? 0, run.stars),
                                    score: max(0, existing?.score ?? 0, run.score))
        }
        return EndgameAfterglowRecord(cycleID: cycle.id, baselineRuns: runs, newBestBosses: [], newBestDeltas: [:],
                                      cycleCompleteRevealed: cycle.stars >= AssaultCycle.maxStars)
    }

    func merging(_ other: EndgameAfterglowRecord) -> EndgameAfterglowRecord {
        var merged = baselineRuns
        for (key, value) in other.baselineRuns {
            if let existing = merged[key] {
                merged[key] = RunBaseline(stars: max(existing.stars, value.stars),
                                          score: max(existing.score, value.score))
            } else {
                merged[key] = value
            }
        }
        var deltas = newBestDeltas
        for (key, value) in other.newBestDeltas {
            deltas[key] = max(deltas[key] ?? 0, value)
        }
        return EndgameAfterglowRecord(cycleID: cycleID, baselineRuns: merged,
                                      newBestBosses: newBestBosses.union(other.newBestBosses),
                                      newBestDeltas: deltas,
                                      cycleCompleteRevealed: cycleCompleteRevealed || other.cycleCompleteRevealed)
    }
}

public struct EndgameArchive: Hashable, Codable, Sendable {
    public enum Availability: String, Hashable, Sendable {
        case onThisPhoneOnly
        case onThisPhoneAndHoYoLAB
    }

    public struct Listed<Cycle: Hashable & Sendable>: Hashable, Sendable {
        public let cycle: Cycle
        public let readAt: Date
        /// When this phone first read the cycle; archives from before Wave 3 only know the latest read.
        public let firstReadAt: Date
        public let availability: Availability
    }

    struct Ledger<Cycle: StoreEndgameCycle>: Hashable, Codable, Sendable {
        struct Entry: Hashable, Codable, Sendable {
            let cycle: Cycle
            let readAt: Date
            var firstReadAt: Date?

            var firstRead: Date { firstReadAt ?? readAt }
        }

        struct LatestRead: Hashable, Codable, Sendable {
            let cycleIDs: Set<Int>
            let readAt: Date
        }

        var entries: [Int: Entry] = [:]
        var latestRead: LatestRead?

        init(entries: [Int: Entry] = [:], latestRead: LatestRead? = nil) {
            self.entries = entries
            self.latestRead = latestRead
        }

        private enum CodingKeys: String, CodingKey { case entries, latestRead }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            entries = try c.decodeIfPresent([Int: Entry].self, forKey: .entries) ?? [:]
            guard entries.allSatisfy({ $0.key == $0.value.cycle.id }) else {
                throw DecodingError.dataCorruptedError(forKey: .entries, in: c, debugDescription: "Misfiled cycle")
            }
            latestRead = try c.decodeIfPresent(LatestRead.self, forKey: .latestRead)
        }

        mutating func record(_ cycles: [Cycle], readAt: Date, complete: Bool, now: Date) {
            for cycle in cycles {
                keep(Entry(cycle: cycle, readAt: readAt, firstReadAt: readAt), now: now)
            }
            guard readAt.replacesRead(at: latestRead?.readAt, now: now) else { return }
            var available = Set(cycles.map(\.id))
            if !complete, let latestRead, latestRead.readAt <= now {
                available.formUnion(latestRead.cycleIDs)
            }
            latestRead = LatestRead(cycleIDs: available, readAt: readAt)
        }

        var listed: [Listed<Cycle>] {
            entries.values
                .sorted { ($0.cycle.opens, $0.cycle.id) > ($1.cycle.opens, $1.cycle.id) }
                .map { entry in
                    Listed(cycle: entry.cycle, readAt: entry.readAt, firstReadAt: entry.firstRead,
                           availability: latestRead?.cycleIDs.contains(entry.cycle.id) == true
                               ? .onThisPhoneAndHoYoLAB : .onThisPhoneOnly)
                }
        }

        func merging(_ other: Ledger) -> Ledger {
            var merged = self
            for entry in other.entries.values {
                merged.keep(entry, replaceEqualTimestamp: false)
            }
            if let incoming = other.latestRead, merged.latestRead.map({ incoming.readAt > $0.readAt }) ?? true {
                merged.latestRead = incoming
            }
            return merged
        }

        private mutating func keep(_ entry: Entry, now: Date = .distantFuture, replaceEqualTimestamp: Bool = true) {
            guard let kept = entries[entry.cycle.id] else {
                entries[entry.cycle.id] = entry
                return
            }
            let incomingWins = if replaceEqualTimestamp {
                entry.readAt.replacesRead(at: kept.readAt, now: now)
            } else {
                kept.readAt > now || entry.readAt > kept.readAt
            }
            var newer = incomingWins ? entry : kept
            let earliest = min(entry.firstRead, kept.firstRead)
            if earliest < newer.firstRead || (newer.firstReadAt == nil && (entry.firstReadAt != nil || kept.firstReadAt != nil)) {
                newer.firstReadAt = earliest
            }
            entries[entry.cycle.id] = newer
        }
    }

    private var shiyu: [GameUID: Ledger<ShiyuCycle>]
    private var assault: [GameUID: Ledger<AssaultCycle>]
    private var afterglow: [GameUID: [Int: EndgameAfterglowRecord]]

    private enum CodingKeys: String, CodingKey {
        case shiyu, assault, afterglow
    }

    public init() {
        shiyu = [:]
        assault = [:]
        afterglow = [:]
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        shiyu = try container.decode([GameUID: Ledger<ShiyuCycle>].self, forKey: .shiyu)
        assault = try container.decode([GameUID: Ledger<AssaultCycle>].self, forKey: .assault)
        afterglow = try container.decodeIfPresent([GameUID: [Int: EndgameAfterglowRecord]].self, forKey: .afterglow) ?? [:]
    }

    public mutating func recordShiyuRead(_ cycles: [ShiyuCycle], for uid: GameUID, readAt: Date,
                                         complete: Bool = true, now: Date = .distantFuture) {
        shiyu[uid, default: Ledger()].record(cycles, readAt: readAt, complete: complete, now: now)
    }

    public mutating func recordAssaultRead(_ cycles: [AssaultCycle], for uid: GameUID, readAt: Date,
                                           complete: Bool = true, now: Date = .distantFuture) {
        for cycle in cycles {
            if afterglow[uid]?[cycle.id] == nil {
                afterglow[uid, default: [:]][cycle.id] = .seeded(from: cycle)
            }
        }
        assault[uid, default: Ledger()].record(cycles, readAt: readAt, complete: complete, now: now)
    }

    public func assaultAfterglow(for uid: GameUID, cycleID: Int) -> EndgameAfterglowRecord? {
        afterglow[uid]?[cycleID]
    }

    public mutating func acknowledgeAssaultBeat(boss: String, stars: Int, score: Int, isNewBest: Bool,
                                                deltaScore: Int = 0, cycleID: Int, for uid: GameUID) {
        let key = EndgameAfterglowRecord.bossKey(boss)
        guard !key.isEmpty else { return }
        var record = afterglow[uid]?[cycleID] ?? EndgameAfterglowRecord(cycleID: cycleID)
        let existing = record.baselineRuns[key]
        record.baselineRuns[key] = EndgameAfterglowRecord.RunBaseline(
            stars: max(0, existing?.stars ?? 0, stars),
            score: max(0, existing?.score ?? 0, score)
        )
        if isNewBest {
            record.newBestBosses.insert(key)
            if deltaScore > 0 {
                record.newBestDeltas[key] = max(record.newBestDeltas[key] ?? 0, deltaScore)
            }
        }
        afterglow[uid, default: [:]][cycleID] = record
    }

    public mutating func acknowledgeAssaultCycleComplete(cycleID: Int, for uid: GameUID) {
        var record = afterglow[uid]?[cycleID] ?? EndgameAfterglowRecord(cycleID: cycleID)
        record.cycleCompleteRevealed = true
        afterglow[uid, default: [:]][cycleID] = record
    }

    public func shiyuCycles(of uid: GameUID) -> [Listed<ShiyuCycle>] { shiyu[uid]?.listed ?? [] }

    public func assaultCycles(of uid: GameUID) -> [Listed<AssaultCycle>] { assault[uid]?.listed ?? [] }

    func merging(_ other: EndgameArchive) -> EndgameArchive {
        var merged = self
        merged.shiyu.merge(other.shiyu) { $0.merging($1) }
        merged.assault.merge(other.assault) { $0.merging($1) }
        merged.afterglow.merge(other.afterglow) { lhs, rhs in
            lhs.merging(rhs) { $0.merging($1) }
        }
        return merged
    }
}
