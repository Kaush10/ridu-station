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
        let featuredRate = model.featuredRate
        let loseRate = 1.0 - featuredRate
        let hasFiftyFifty = featuredRate < 1.0
        let totalSlots = hard * 2 * buckets
        var odds = [Double](repeating: 0, count: totalSlots)
        var next = [Double](repeating: 0, count: totalSlots)
        odds[(input.guaranteed ? 1 : 0) * buckets] = 1

        var rates = [Double](repeating: 0, count: hard)
        var notRates = [Double](repeating: 0, count: hard)
        for pity in 0..<hard {
            let r = model.rate(atPull: pity + 1)
            rates[pity] = r
            notRates[pity] = 1.0 - r
        }

        let maxG = (hasFiftyFifty || input.guaranteed) ? 1 : 0
        for step in 0..<pulls {
            let activeMaxPity = min(hard - 1, step)
            let activeMaxCount = min(overflow, step)

            odds.withUnsafeBufferPointer { curBuf in
                next.withUnsafeMutableBufferPointer { nxtBuf in
                    rates.withUnsafeBufferPointer { rBuf in
                        notRates.withUnsafeBufferPointer { nrBuf in
                            guard let cur = curBuf.baseAddress, let nxt = nxtBuf.baseAddress,
                                  let rPtr = rBuf.baseAddress, let nrPtr = nrBuf.baseAddress else { return }
                            // Only pity 0 accumulates across all prior pity values; pity >= 1 is overwritten 1-to-1.
                            nxt.update(repeating: 0, count: (maxG &+ 1) &* buckets)
                            let hitWinBase = 0
                            let hitLoseBase = buckets

                            for pity in 0...activeMaxPity {
                                let rate = rPtr[pity]
                                let notRate = nrPtr[pity]
                                let advancePity = pity + 1 < hard
                                let baseG0 = (pity &* 2) &* buckets
                                let advG0 = ((pity &+ 1) &* 2) &* buckets
                                let winFactor0 = rate * featuredRate
                                let loseFactor0 = rate * loseRate

                                var count = 0
                                if hasFiftyFifty {
                                    if advancePity {
                                        while count <= activeMaxCount {
                                            let p = cur[baseG0 &+ count]
                                            let winIdx = count < overflow ? (count &+ 1) : overflow
                                            nxt[hitWinBase &+ winIdx] += p * winFactor0
                                            nxt[hitLoseBase &+ count] += p * loseFactor0
                                            nxt[advG0 &+ count] = p * notRate
                                            count &+= 1
                                        }
                                    } else {
                                        while count <= activeMaxCount {
                                            let p = cur[baseG0 &+ count]
                                            let winIdx = count < overflow ? (count &+ 1) : overflow
                                            nxt[hitWinBase &+ winIdx] += p * winFactor0
                                            nxt[hitLoseBase &+ count] += p * loseFactor0
                                            count &+= 1
                                        }
                                    }
                                } else if advancePity {
                                    while count <= activeMaxCount {
                                        let p = cur[baseG0 &+ count]
                                        let winIdx = count < overflow ? (count &+ 1) : overflow
                                        nxt[hitWinBase &+ winIdx] += p * winFactor0
                                        nxt[advG0 &+ count] = p * notRate
                                        count &+= 1
                                    }
                                } else {
                                    while count <= activeMaxCount {
                                        let p = cur[baseG0 &+ count]
                                        let winIdx = count < overflow ? (count &+ 1) : overflow
                                        nxt[hitWinBase &+ winIdx] += p * winFactor0
                                        count &+= 1
                                    }
                                }

                                if maxG == 1 {
                                    let baseG1 = (pity &* 2 &+ 1) &* buckets
                                    let advG1 = ((pity &+ 1) &* 2 &+ 1) &* buckets
                                    var c1 = 0
                                    if advancePity {
                                        while c1 <= activeMaxCount {
                                            let p = cur[baseG1 &+ c1]
                                            let winIdx = c1 < overflow ? (c1 &+ 1) : overflow
                                            nxt[hitWinBase &+ winIdx] += p * rate
                                            nxt[advG1 &+ c1] = p * notRate
                                            c1 &+= 1
                                        }
                                    } else {
                                        while c1 <= activeMaxCount {
                                            let p = cur[baseG1 &+ c1]
                                            let winIdx = c1 < overflow ? (c1 &+ 1) : overflow
                                            nxt[hitWinBase &+ winIdx] += p * rate
                                            c1 &+= 1
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            swap(&odds, &next)
        }
        var below = 0.0, equal = 0.0
        for index in odds.indices {
            let count = index % buckets
            if count < observed { below += odds[index] } else if count == observed { equal += odds[index] }
        }
        return 100 * (below + equal / 2)
    }
}
