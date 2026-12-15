import Foundation
import Synchronization

public struct PullLuck: Hashable, Sendable {
    public let summary: PullHistory.ChannelSummary
    /// The model's chance an S-rank is the featured one when nothing is guaranteed: 0.5, 0.75, or 1 on a channel
    /// without a 50/50.
    public let featuredRate: Double
    /// Mean pulls per S-rank the model expects from a fresh pity.
    public let expectedPity: Double
    /// Where the player's featured S-rank count sits among every outcome of the same number of pulls, 0 to 100:
    /// the share of outcomes with fewer, plus half the share with as many. Counted from the newest S-rank whose
    /// streak's start is missing, where pity and the guarantee become known; nil until a pull follows it, or while the
    /// open streak is missing an S-rank.
    public var percentile: Double? { percentileInput?.value }
    public let percentileInput: PercentileInput?

    public init(history: PullHistory, channel: SignalChannel, standardPool: Set<Int>,
                engine: GachaProbabilityEngine = GachaProbabilityEngine()) {
        let summary = history.summary(of: channel, standardPool: standardPool, engine: engine)
        let model = engine.model(for: channel)
        self.summary = summary
        featuredRate = model.featuredRate
        expectedPity = model.pullsToNextS(pity: 0)?.expectedPulls ?? Double(model.hardPity)
        let start = summary.isPityExact ? summary.sRanks.lastIndex(where: { !$0.isFullStreak }) : nil
        percentileInput = start.flatMap { start in
            let scored = summary.sRanks[(start + 1)...]
            let pulls = scored.reduce(summary.pity) { $0 + $1.pity }
            guard pulls > 0 else { return nil }
            return PercentileInput(observed: scored.count(where: \.isFeatured), pulls: pulls,
                                   guaranteed: !summary.sRanks[start].isFeatured, model: model)
        }
    }

    public var hasFiftyFifty: Bool { featuredRate < 1 }

    /// Won 50/50s over 50/50s played; nil until one is played or on a channel without one.
    public var fiftyFiftyRate: Double? {
        let played = summary.fiftyFiftyWins + summary.fiftyFiftyLosses
        return hasFiftyFifty && played > 0 ? Double(summary.fiftyFiftyWins) / Double(played) : nil
    }

    public struct PercentileInput: Hashable, Sendable {
        public var value: Double {
            PullLuck.percentile(of: observed, in: pulls, guaranteed: guaranteed, model: model)
        }

        public let observed: Int
        public let pulls: Int
        let guaranteed: Bool
        let model: PityModel
    }

    private static let walked = Mutex<[PercentileInput: Double]>([:])

    static func percentile(of observed: Int, in pulls: Int, guaranteed: Bool = false, model: PityModel) -> Double {
        let outcome = PercentileInput(observed: observed, pulls: pulls, guaranteed: guaranteed, model: model)
        if let known = walked.withLock({ $0[outcome] }) { return known }
        let value = walk(outcome)
        walked.withLock { $0[outcome] = value }
        return value
    }

    private static func walk(_ input: PercentileInput) -> Double {
        let observed = input.observed, pulls = input.pulls, model = input.model
        let hard = model.hardPity, overflow = observed + 1, buckets = overflow + 1
        func slot(_ pity: Int, _ guaranteed: Int, _ count: Int) -> Int { (pity * 2 + guaranteed) * buckets + count }
        var odds = [Double](repeating: 0, count: hard * 2 * buckets)
        odds[slot(0, input.guaranteed ? 1 : 0, 0)] = 1
        for _ in 0..<pulls {
            var next = [Double](repeating: 0, count: odds.count)
            for pity in 0..<hard {
                let rate = model.rate(atPull: pity + 1)
                for guaranteed in 0...1 {
                    let featured = guaranteed == 1 ? 1 : model.featuredRate
                    for count in 0..<buckets {
                        let p = odds[slot(pity, guaranteed, count)]
                        guard p > 0 else { continue }
                        next[slot(0, 0, min(count + 1, overflow))] += p * rate * featured
                        next[slot(0, 1, count)] += p * rate * (1 - featured)
                        if pity + 1 < hard { next[slot(pity + 1, guaranteed, count)] += p * (1 - rate) }
                    }
                }
            }
            odds = next
        }
        var below = 0.0, equal = 0.0
        for index in odds.indices {
            let count = index % buckets
            if count < observed { below += odds[index] } else if count == observed { equal += odds[index] }
        }
        return 100 * (below + equal / 2)
    }
}
