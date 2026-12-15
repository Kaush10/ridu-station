import Foundation

public struct PullHistory: Hashable, Sendable {
    public let records: [PullRecord]
    private let ids: Set<PullID>

    public init(records: [PullRecord] = []) {
        var byID: [PullID: PullRecord] = [:]
        for record in records where byID[record.id] == nil {
            byID[record.id] = record
        }
        self.records = byID.values.sorted { $0.id < $1.id }
        ids = Set(byID.keys)
    }

    public var isEmpty: Bool { records.isEmpty }

    public func contains(_ id: PullID) -> Bool { ids.contains(id) }

    public func merging(_ imported: [PullRecord]) -> PullHistory {
        PullHistory(records: records + imported)
    }

    public func records(on channel: SignalChannel) -> [PullRecord] {
        records.filter { $0.channel == channel }
    }

    public func summary(of channel: SignalChannel, standardPool: Set<Int>) -> ChannelSummary {
        let tracksFeatured = channel == .exclusive || channel == .wEngine
        let pulls = records(on: channel)
        var sinceS = 0
        var sinceA = 0
        var sRanks: [SRankPull] = []
        var guaranteed = false
        for record in pulls {
            sinceS += 1
            sinceA += 1
            if record.rarity >= .a { sinceA = 0 }
            guard record.rarity == .s else { continue }
            let offBanner = standardPool.contains(record.itemID)
            let startKnown = !sRanks.isEmpty
            let outcome: SRankPull.Outcome = switch (tracksFeatured, guaranteed, offBanner) {
            case (false, _, _): .noFiftyFifty
            case (true, true, _): .guaranteed
            // A guaranteed S-rank is never off-banner, so this one lost even when its streak's start is missing.
            case (true, false, true): .lost
            case (true, false, false): startKnown ? .won : .noFiftyFifty
            }
            sRanks.append(SRankPull(record: record, pity: sinceS, outcome: outcome, isFullStreak: startKnown))
            sinceS = 0
            if tracksFeatured { guaranteed = offBanner }
        }
        return ChannelSummary(channel: channel, totalPulls: pulls.count, pity: sinceS, aRankPity: sinceA,
                              isGuaranteed: guaranteed, sRanks: sRanks)
    }

    /// Every pull on the channel with its place in the streak, oldest first. Pity restarts after an S-rank.
    public func log(of channel: SignalChannel) -> [LoggedPull] {
        var pity = 0
        var startKnown = false
        return records(on: channel).map { record in
            pity += 1
            defer {
                if record.rarity == .s {
                    pity = 0
                    startKnown = true
                }
            }
            return LoggedPull(record: record, pity: pity, isPityExact: startKnown)
        }
    }

    public struct LoggedPull: Hashable, Sendable, Identifiable {
        public let record: PullRecord
        public let pity: Int
        /// False before the first S-rank on the channel, where earlier pulls may be missing and `pity` is a lower bound.
        public let isPityExact: Bool

        public var id: PullID { record.id }
    }

    /// An S-rank pull: how many pulls it took and what it did to the channel's 50/50.
    public struct SRankPull: Hashable, Sendable, Identifiable {
        public enum Outcome: Hashable, Sendable {
            case won
            case lost
            case guaranteed
            /// No 50/50 to count: the channel has none, or this is the first saved S-rank and it was featured, which a
            /// guarantee from before the history may explain.
            case noFiftyFifty
        }

        public let record: PullRecord
        public let pity: Int
        public let outcome: Outcome
        /// False for the first S-rank on the channel: pulls before the history may be missing, so `pity` is a lower bound.
        public let isFullStreak: Bool

        public var id: PullID { record.id }

        public var isFeatured: Bool { outcome != .lost }
    }

    public struct ChannelSummary: Hashable, Sendable {
        public let channel: SignalChannel
        public let totalPulls: Int
        public let pity: Int
        public let aRankPity: Int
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
        /// Before the first S-rank, earlier pulls may be missing: `pity` is a lower bound and the guarantee is unknown.
        public var isPityExact: Bool { !sRanks.isEmpty }
        public var fiftyFiftyWins: Int { sRanks.count { $0.outcome == .won } }
        public var fiftyFiftyLosses: Int { sRanks.count { $0.outcome == .lost } }

        public var gachaPity: GachaPity { GachaPity(pulls: pity, guaranteed: isGuaranteed) }
    }
}

extension PullHistory: Codable {
    public init(from decoder: Decoder) throws {
        self.init(records: try decoder.singleValueContainer().decode([PullRecord].self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(records)
    }
}
