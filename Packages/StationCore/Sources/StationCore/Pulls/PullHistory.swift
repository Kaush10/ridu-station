import Foundation

public struct PullHistory: Hashable, Sendable {
    private final class Storage: Sendable {
        let records: [PullRecord]

        init(records: [PullRecord]) {
            self.records = records
        }
    }

    private static let emptyStorage = Storage(records: [])
    private let storage: Storage

    public var records: [PullRecord] { storage.records }

    public init(records: [PullRecord] = []) {
        if records.isEmpty {
            storage = Self.emptyStorage
            return
        }
        // Saved archives are already strictly ascending and unique by PullID; verify in one O(N) pass.
        var strictlyAscending = true
        for index in 1..<records.count {
            if records[index - 1].id >= records[index].id {
                strictlyAscending = false
                break
            }
        }
        if strictlyAscending {
            storage = Storage(records: records)
            return
        }
        var byID: [PullID: PullRecord] = [:]
        byID.reserveCapacity(records.count)
        for record in records where byID[record.id] == nil {
            byID[record.id] = record
        }
        storage = Storage(records: byID.values.sorted { $0.id < $1.id })
    }

    init(validatedSortedUnique records: [PullRecord]) {
        storage = records.isEmpty ? Self.emptyStorage : Storage(records: records)
    }

    func sharesStorage(with other: PullHistory) -> Bool { storage === other.storage }

    public static func == (lhs: PullHistory, rhs: PullHistory) -> Bool {
        lhs.storage === rhs.storage || lhs.storage.records == rhs.storage.records
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(storage.records)
    }

    // Pity follows ID order. Only compare pairs touching an inserted row, so a pre-existing clock
    // discrepancy elsewhere in the archive cannot block a valid backfill. Both inputs are in ID order.
    func reversesTime(around additions: [PullRecord]) -> Bool {
        guard !additions.isEmpty else { return false }
        var previous: [SignalChannel: (time: TimeInterval, added: Bool)] = [:]
        var next = additions.startIndex
        for record in records {
            let added = next < additions.endIndex && additions[next].id == record.id
            if added { next += 1 }
            let time = record.timeReferenceInterval
            if let last = previous[record.channel], added || last.added, time < last.time { return true }
            previous[record.channel] = (time, added)
        }
        return false
    }

    public var isEmpty: Bool { storage.records.isEmpty }

    subscript(id: PullID) -> PullRecord? {
        let records = storage.records
        var lo = 0
        var hi = records.count
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            let current = records[mid]
            if current.id == id { return current }
            if current.id < id { lo = mid + 1 } else { hi = mid }
        }
        return nil
    }

    public func contains(_ id: PullID) -> Bool {
        self[id] != nil
    }

    public func merging(_ imported: [PullRecord]) -> PullHistory {
        merge(PullHistory(records: imported)).history
    }

    struct Merge {
        let history: PullHistory
        let added: [PullRecord]
        let contradictsSaved: Bool
    }

    func merge(_ incoming: PullHistory) -> Merge {
        let saved = storage.records
        let offered = incoming.records
        if offered.isEmpty { return Merge(history: self, added: [], contradictsSaved: false) }
        if saved.isEmpty { return Merge(history: incoming, added: offered, contradictsSaved: false) }
        var merged: [PullRecord] = []
        merged.reserveCapacity(saved.count + offered.count)
        var added: [PullRecord] = []
        var contradictsSaved = false
        var savedIndex = 0
        var offeredIndex = 0
        while savedIndex < saved.count && offeredIndex < offered.count {
            let old = saved[savedIndex]
            let new = offered[offeredIndex]
            if old.id < new.id {
                merged.append(old)
                savedIndex += 1
            } else if new.id < old.id {
                merged.append(new)
                added.append(new)
                offeredIndex += 1
            } else {
                merged.append(old)
                if !old.isSamePull(as: new) { contradictsSaved = true }
                savedIndex += 1
                offeredIndex += 1
            }
        }
        merged.append(contentsOf: saved[savedIndex...])
        merged.append(contentsOf: offered[offeredIndex...])
        added.append(contentsOf: offered[offeredIndex...])
        let history = added.isEmpty ? self : PullHistory(validatedSortedUnique: merged)
        return Merge(history: history, added: added, contradictsSaved: contradictsSaved)
    }

    public func records(on channel: SignalChannel) -> [PullRecord] {
        records.filter { $0.channel == channel }
    }

    /// Computes channel summaries for all four channels in one pass over `records`.
    func summaries(standardPool: Set<Int>,
                   engine: GachaProbabilityEngine = GachaProbabilityEngine()) -> [SignalChannel: ChannelSummary] {
        var total = (0, 0, 0, 0)
        var sinceS = (0, 0, 0, 0)
        var sinceA = (0, 0, 0, 0)
        var guaranteed = (false, false, false, false)
        var sRanks0: [SRankPull] = []
        var sRanks1: [SRankPull] = []
        var sRanks2: [SRankPull] = []
        var sRanks3: [SRankPull] = []
        let hard0 = engine.model(for: .exclusive).hardPity
        let hard1 = engine.model(for: .wEngine).hardPity
        let hard2 = engine.model(for: .stable).hardPity
        let hard3 = engine.model(for: .bangboo).hardPity

        @inline(__always)
        func step(ptr: UnsafePointer<PullRecord>, tracksFeatured: Bool, hardPity: Int,
                  total: inout Int, sinceS: inout Int, sinceA: inout Int,
                  guaranteed: inout Bool, sRanks: inout [SRankPull]) {
            total &+= 1
            sinceS &+= 1
            sinceA &+= 1
            let rarity = ptr.pointee.rarity
            if rarity >= .a { sinceA = 0 }
            guard rarity == .s else { return }
            let offBanner = standardPool.contains(ptr.pointee.itemID)
            let gap = sinceS > hardPity || (guaranteed && offBanner)
            let startKnown = !sRanks.isEmpty && !gap
            let outcome: SRankPull.Outcome = switch (tracksFeatured, offBanner, startKnown) {
            case (false, _, _): .noFiftyFifty
            case (true, true, _): .lost
            case (true, false, true): guaranteed ? .guaranteed : .won
            case (true, false, false): .noFiftyFifty
            }
            sRanks.append(SRankPull(record: ptr.pointee, pity: sinceS, outcome: outcome, isFullStreak: startKnown,
                                    hasGap: gap))
            sinceS = 0
            if tracksFeatured { guaranteed = offBanner }
        }

        storage.records.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            var i = 0
            let count = buf.count
            while i < count {
                let p = base + i
                switch p.pointee.channel {
                case .exclusive:
                    step(ptr: p, tracksFeatured: true, hardPity: hard0,
                         total: &total.0, sinceS: &sinceS.0, sinceA: &sinceA.0, guaranteed: &guaranteed.0, sRanks: &sRanks0)
                case .wEngine:
                    step(ptr: p, tracksFeatured: true, hardPity: hard1,
                         total: &total.1, sinceS: &sinceS.1, sinceA: &sinceA.1, guaranteed: &guaranteed.1, sRanks: &sRanks1)
                case .stable:
                    step(ptr: p, tracksFeatured: false, hardPity: hard2,
                         total: &total.2, sinceS: &sinceS.2, sinceA: &sinceA.2, guaranteed: &guaranteed.2, sRanks: &sRanks2)
                case .bangboo:
                    step(ptr: p, tracksFeatured: false, hardPity: hard3,
                         total: &total.3, sinceS: &sinceS.3, sinceA: &sinceA.3, guaranteed: &guaranteed.3, sRanks: &sRanks3)
                }
                i &+= 1
            }
        }

        func finish(_ ch: SignalChannel, _ total: Int, _ sinceS: Int, _ sinceA: Int, _ guaranteed: Bool,
                    _ sRanks: [SRankPull], _ hardPity: Int) -> ChannelSummary {
            let isPityExact = !sRanks.isEmpty && sinceS < hardPity
            return ChannelSummary(channel: ch, totalPulls: total, pity: sinceS, aRankPity: sinceA,
                                  isPityExact: isPityExact, isGuaranteed: isPityExact && guaranteed, sRanks: sRanks)
        }
        return [
            .exclusive: finish(.exclusive, total.0, sinceS.0, sinceA.0, guaranteed.0, sRanks0, hard0),
            .wEngine: finish(.wEngine, total.1, sinceS.1, sinceA.1, guaranteed.1, sRanks1, hard1),
            .stable: finish(.stable, total.2, sinceS.2, sinceA.2, guaranteed.2, sRanks2, hard2),
            .bangboo: finish(.bangboo, total.3, sinceS.3, sinceA.3, guaranteed.3, sRanks3, hard3),
        ]
    }

    /// A streak can't run past hard pity, and a guaranteed S-rank can't be off-banner. Either one means HoYo purged an
    /// S-rank before it could be imported, so the streak it left behind is never scored as a full one.
    public func summary(of channel: SignalChannel, standardPool: Set<Int>,
                        engine: GachaProbabilityEngine = GachaProbabilityEngine()) -> ChannelSummary {
        let tracksFeatured = channel == .exclusive || channel == .wEngine
        let hardPity = engine.model(for: channel).hardPity
        var totalPulls = 0
        var sinceS = 0
        var sinceA = 0
        var sRanks: [SRankPull] = []
        var guaranteed = false
        storage.records.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            var i = 0
            let count = buf.count
            while i < count {
                let p = base + i
                i &+= 1
                guard p.pointee.channel == channel else { continue }
                totalPulls &+= 1
                sinceS &+= 1
                sinceA &+= 1
                let rarity = p.pointee.rarity
                if rarity >= .a { sinceA = 0 }
                guard rarity == .s else { continue }
                let offBanner = standardPool.contains(p.pointee.itemID)
                let gap = sinceS > hardPity || (guaranteed && offBanner)
                let startKnown = !sRanks.isEmpty && !gap
                let outcome: SRankPull.Outcome = switch (tracksFeatured, offBanner, startKnown) {
                case (false, _, _): .noFiftyFifty
                // A guaranteed S-rank is never off-banner, so this one lost even when its streak's start is missing.
                case (true, true, _): .lost
                case (true, false, true): guaranteed ? .guaranteed : .won
                case (true, false, false): .noFiftyFifty
                }
                sRanks.append(SRankPull(record: p.pointee, pity: sinceS, outcome: outcome, isFullStreak: startKnown,
                                        hasGap: gap))
                sinceS = 0
                if tracksFeatured { guaranteed = offBanner }
            }
        }
        let isPityExact = !sRanks.isEmpty && sinceS < hardPity
        return ChannelSummary(channel: channel, totalPulls: totalPulls, pity: sinceS, aRankPity: sinceA,
                              isPityExact: isPityExact, isGuaranteed: isPityExact && guaranteed, sRanks: sRanks)
    }

    /// Every pull on the channel with its place in the streak, oldest first. Pity restarts after an S-rank.
    public func log(of channel: SignalChannel, standardPool: Set<Int> = [],
                    engine: GachaProbabilityEngine = GachaProbabilityEngine()) -> [LoggedPull] {
        let tracksFeatured = channel == .exclusive || channel == .wEngine
        let hardPity = engine.model(for: channel).hardPity
        var result: [LoggedPull] = []
        result.reserveCapacity(storage.records.count / 4 + 16)
        var streakStart = 0
        var pity = 0
        var hasSRank = false
        var guaranteed = false
        storage.records.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            var i = 0
            let count = buf.count
            while i < count {
                let p = base + i
                i &+= 1
                guard p.pointee.channel == channel else { continue }
                pity &+= 1
                result.append(LoggedPull(record: p.pointee, pity: pity, isPityExact: false, hasGap: false))
                guard p.pointee.rarity == .s else { continue }
                let offBanner = standardPool.contains(p.pointee.itemID)
                let gap = pity > hardPity || (guaranteed && offBanner)
                let startKnown = hasSRank && !gap
                if startKnown || gap {
                    let end = result.count
                    result.withUnsafeMutableBufferPointer { outBuf in
                        guard let outBase = outBuf.baseAddress else { return }
                        var idx = streakStart
                        while idx < end {
                            outBase[idx].isPityExact = startKnown
                            outBase[idx].hasGap = gap
                            idx &+= 1
                        }
                    }
                }
                hasSRank = true
                pity = 0
                streakStart = result.count
                if tracksFeatured { guaranteed = offBanner }
            }
        }
        if streakStart < result.count {
            let isPityExact = hasSRank && pity < hardPity
            let openGap = pity >= hardPity
            if isPityExact || openGap {
                let end = result.count
                result.withUnsafeMutableBufferPointer { outBuf in
                    guard let outBase = outBuf.baseAddress else { return }
                    var idx = streakStart
                    while idx < end {
                        outBase[idx].isPityExact = isPityExact
                        outBase[idx].hasGap = openGap
                        idx &+= 1
                    }
                }
            }
        }
        return result
    }

    public struct LoggedPull: Hashable, Sendable, Identifiable {
        public let record: PullRecord
        public let pity: Int
        /// False before the first S-rank on the channel, where earlier pulls may be missing, and in a streak that runs
        /// past hard pity, which is missing an S-rank. `pity` then only counts the saved pulls.
        public internal(set) var isPityExact: Bool
        public internal(set) var hasGap: Bool

        public var id: PullID { record.id }
    }

    /// An S-rank pull: how many pulls it took and what it did to the channel's 50/50.
    public struct SRankPull: Hashable, Sendable, Identifiable {
        public enum Outcome: Hashable, Sendable {
            case won
            case lost
            case guaranteed
            /// No 50/50 to count: the channel has none, or this S-rank was featured and its streak's start is missing,
            /// so a guarantee from an unsaved S-rank may explain it.
            case noFiftyFifty
        }

        public let record: PullRecord
        public let pity: Int
        public let outcome: Outcome
        /// False when the streak's start is missing: the first S-rank on the channel, or one that can't directly follow
        /// the S-rank saved before it. `pity` then only counts the saved pulls.
        public let isFullStreak: Bool
        public let hasGap: Bool

        public var id: PullID { record.id }

        public var isFeatured: Bool { outcome != .lost }
    }

    public struct ChannelSummary: Hashable, Sendable {
        public let channel: SignalChannel
        public let totalPulls: Int
        public let pity: Int
        public let aRankPity: Int
        /// False before the first S-rank, and once the open streak reaches hard pity without one: an S-rank may be
        /// missing, so `pity` only counts the saved pulls and the guarantee is unknown.
        public let isPityExact: Bool
        public let isGuaranteed: Bool
        /// Oldest first.
        public let sRanks: [SRankPull]

        public var pullsPerS: [Int] { sRanks.map(\.pity) }
        /// Streaks with a known start, the only ones whose length can be compared with the model.
        public var fullStreaks: [SRankPull] { sRanks.filter(\.isFullStreak) }
        public var averagePullsPerS: Double? {
            let streaks = fullStreaks
            return streaks.isEmpty ? nil : Double(streaks.reduce(0) { $0 + $1.pity }) / Double(streaks.count)
        }
        public var fiftyFiftyWins: Int { sRanks.count { $0.outcome == .won } }
        public var fiftyFiftyLosses: Int { sRanks.count { $0.outcome == .lost } }

        public var gachaPity: GachaPity { GachaPity(pulls: pity, guaranteed: isGuaranteed) }
        /// Nil when an S-rank may be missing from the archive (before the first S-rank or an open streak at/past hard pity).
        public var verifiedGachaPity: GachaPity? { isPityExact ? gachaPity : nil }
    }
}

extension PullHistory: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let decoded = try container.decode([PullRecord].self)
        self.init(records: decoded)
        if records.count != decoded.count, !decoded.allSatisfy({ self[$0.id]?.isSamePull(as: $0) == true }) {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Conflicting records for one pull ID")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(records)
    }
}
