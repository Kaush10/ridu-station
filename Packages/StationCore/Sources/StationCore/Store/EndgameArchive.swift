import Foundation
import Synchronization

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

    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    public static func bossKey(_ name: String) -> String {
        if let fast = fastBossKey(name) { return fast }
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                  locale: posixLocale)
        var out = ""
        out.reserveCapacity(folded.utf8.count)
        var inSpace = true
        for scalar in folded.unicodeScalars {
            let mapped: UnicodeScalar
            switch scalar.value {
            case 0x2010, 0x2011, 0x2012, 0x2013, 0x2014, 0x2212:
                mapped = "-"
            case 0x5F: // "_"
                if !inSpace { out.append(" "); inSpace = true }
                continue
            default:
                if Character(scalar).isWhitespace {
                    if !inSpace { out.append(" "); inSpace = true }
                    continue
                }
                mapped = scalar
            }
            out.unicodeScalars.append(mapped)
            inSpace = false
        }
        if out.last == " " { out.removeLast() }
        return out
    }

    private static func fastBossKey(_ name: String) -> String? {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(name.utf8.count)
        var inSpace = true
        let utf8 = name.utf8
        var i = utf8.startIndex
        while i < utf8.endIndex {
            let b = utf8[i]
            if b < 0x80 {
                if b == 0x20 || b == 0x5F || (b >= 0x09 && b <= 0x0D) {
                    if !inSpace { bytes.append(0x20); inSpace = true }
                } else if b >= 0x41 && b <= 0x5A {
                    bytes.append(b &+ 32)
                    inSpace = false
                } else {
                    bytes.append(b)
                    inSpace = false
                }
                i = utf8.index(after: i)
            } else if b == 0xE2 {
                // Match UTF-8 encodings of Unicode dashes U+2010..U+2014 (E2 80 90..94) and U+2212 (E2 88 92).
                let i1 = utf8.index(after: i)
                guard i1 < utf8.endIndex else { return nil }
                let i2 = utf8.index(after: i1)
                guard i2 < utf8.endIndex else { return nil }
                let b1 = utf8[i1], b2 = utf8[i2]
                if (b1 == 0x80 && b2 >= 0x90 && b2 <= 0x94) || (b1 == 0x88 && b2 == 0x92) {
                    bytes.append(0x2D) // "-"
                    inSpace = false
                    i = utf8.index(after: i2)
                } else {
                    return nil
                }
            } else {
                return nil
            }
        }
        if bytes.last == 0x20 { bytes.removeLast() }
        return String(decoding: bytes, as: UTF8.self)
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

    private struct ListedCache: Sendable {
        var shiyu: [GameUID: [Listed<ShiyuCycle>]] = [:]
        var assault: [GameUID: [Listed<AssaultCycle>]] = [:]
    }

    private final class Storage: @unchecked Sendable {
        var shiyu: [GameUID: Ledger<ShiyuCycle>]
        var assault: [GameUID: Ledger<AssaultCycle>]
        var afterglow: [GameUID: [Int: EndgameAfterglowRecord]]
        let listedCache = Mutex<ListedCache>(ListedCache())

        init(shiyu: [GameUID: Ledger<ShiyuCycle>] = [:],
             assault: [GameUID: Ledger<AssaultCycle>] = [:],
             afterglow: [GameUID: [Int: EndgameAfterglowRecord]] = [:]) {
            self.shiyu = shiyu
            self.assault = assault
            self.afterglow = afterglow
        }

        func copy() -> Storage {
            Storage(shiyu: shiyu, assault: assault, afterglow: afterglow)
        }
    }

    private var storage: Storage

    private enum CodingKeys: String, CodingKey {
        case shiyu, assault, afterglow
    }

    public init() {
        storage = Storage()
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let shiyu = try container.decode([GameUID: Ledger<ShiyuCycle>].self, forKey: .shiyu)
        let assault = try container.decode([GameUID: Ledger<AssaultCycle>].self, forKey: .assault)
        let afterglow = try container.decodeIfPresent([GameUID: [Int: EndgameAfterglowRecord]].self, forKey: .afterglow) ?? [:]
        storage = Storage(shiyu: shiyu, assault: assault, afterglow: afterglow)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(storage.shiyu, forKey: .shiyu)
        try container.encode(storage.assault, forKey: .assault)
        try container.encode(storage.afterglow, forKey: .afterglow)
    }

    public static func == (lhs: EndgameArchive, rhs: EndgameArchive) -> Bool {
        if lhs.storage === rhs.storage { return true }
        return lhs.storage.shiyu == rhs.storage.shiyu
            && lhs.storage.assault == rhs.storage.assault
            && lhs.storage.afterglow == rhs.storage.afterglow
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(storage.shiyu)
        hasher.combine(storage.assault)
        hasher.combine(storage.afterglow)
    }

    private mutating func ensureUnique() {
        if !isKnownUniquelyReferenced(&storage) {
            storage = storage.copy()
        }
    }

    public mutating func recordShiyuRead(_ cycles: [ShiyuCycle], for uid: GameUID, readAt: Date,
                                         complete: Bool = true, now: Date = .distantFuture) {
        ensureUnique()
        storage.shiyu[uid, default: Ledger()].record(cycles, readAt: readAt, complete: complete, now: now)
        _ = storage.listedCache.withLock { $0.shiyu.removeValue(forKey: uid) }
    }

    public mutating func recordAssaultRead(_ cycles: [AssaultCycle], for uid: GameUID, readAt: Date,
                                           complete: Bool = true, now: Date = .distantFuture) {
        ensureUnique()
        for cycle in cycles {
            if storage.afterglow[uid]?[cycle.id] == nil {
                storage.afterglow[uid, default: [:]][cycle.id] = .seeded(from: cycle)
            }
        }
        storage.assault[uid, default: Ledger()].record(cycles, readAt: readAt, complete: complete, now: now)
        _ = storage.listedCache.withLock { $0.assault.removeValue(forKey: uid) }
    }

    public func assaultAfterglow(for uid: GameUID, cycleID: Int) -> EndgameAfterglowRecord? {
        storage.afterglow[uid]?[cycleID]
    }

    public mutating func acknowledgeAssaultBeat(boss: String, stars: Int, score: Int, isNewBest: Bool,
                                                deltaScore: Int = 0, cycleID: Int, for uid: GameUID) {
        let key = EndgameAfterglowRecord.bossKey(boss)
        guard !key.isEmpty else { return }
        ensureUnique()
        var record = storage.afterglow[uid]?[cycleID] ?? EndgameAfterglowRecord(cycleID: cycleID)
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
        storage.afterglow[uid, default: [:]][cycleID] = record
    }

    public mutating func acknowledgeAssaultCycleComplete(cycleID: Int, for uid: GameUID) {
        ensureUnique()
        var record = storage.afterglow[uid]?[cycleID] ?? EndgameAfterglowRecord(cycleID: cycleID)
        record.cycleCompleteRevealed = true
        storage.afterglow[uid, default: [:]][cycleID] = record
    }

    public func shiyuCycles(of uid: GameUID) -> [Listed<ShiyuCycle>] {
        if let cached = storage.listedCache.withLock({ $0.shiyu[uid] }) { return cached }
        let listed = storage.shiyu[uid]?.listed ?? []
        storage.listedCache.withLock { $0.shiyu[uid] = listed }
        return listed
    }

    public func assaultCycles(of uid: GameUID) -> [Listed<AssaultCycle>] {
        if let cached = storage.listedCache.withLock({ $0.assault[uid] }) { return cached }
        let listed = storage.assault[uid]?.listed ?? []
        storage.listedCache.withLock { $0.assault[uid] = listed }
        return listed
    }

    func merging(_ other: EndgameArchive) -> EndgameArchive {
        var shiyu = storage.shiyu
        shiyu.merge(other.storage.shiyu) { $0.merging($1) }
        var assault = storage.assault
        assault.merge(other.storage.assault) { $0.merging($1) }
        var afterglow = storage.afterglow
        afterglow.merge(other.storage.afterglow) { lhs, rhs in
            lhs.merging(rhs) { $0.merging($1) }
        }
        var merged = EndgameArchive()
        merged.storage = Storage(shiyu: shiyu, assault: assault, afterglow: afterglow)
        return merged
    }
}
