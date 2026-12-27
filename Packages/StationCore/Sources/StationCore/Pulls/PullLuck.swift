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
        guard pulls >= 0, observed >= 0 else { return 50 }
        guard let firstDist = model.pullsToFeatured(pity: 0, guaranteed: input.guaranteed),
              let stepDist = model.pullsToFeatured(pity: 0, guaranteed: false) else {
            return 50
        }
        let first = firstDist.probabilities
        let step = stepDist.probabilities
        if observed == 0 {
            let pAtLeast1 = prefixSum(first, through: pulls)
            let equal = max(0.0, 1.0 - pAtLeast1)
            return 100 * (equal * 0.5)
        }
        guard pulls >= observed else { return 100 }

        // Each featured S-rank resets pity to 0 and guarantee to false, so pull counts between
        // featured S-ranks are independent: P(count >= k) == P(T_1 + T_2 + ... + T_k <= pulls).
        let maxLen = pulls + 1
        var cur = truncate(first, maxLen: maxLen)
        if observed > 1 {
            let power = powerConvolve(step, exponent: observed - 1, maxLen: maxLen)
            cur = convolveTruncated(cur, power, maxLen: maxLen)
        }
        let pAtLeastObserved = min(1.0, sumArray(cur))
        let stepCDF = buildCDF(step)
        let pAtLeastNext = min(pAtLeastObserved, convolveTailCDF(cur, stepCDF: stepCDF, pulls: pulls))
        let below = max(0.0, 1.0 - pAtLeastObserved)
        let equal = max(0.0, pAtLeastObserved - pAtLeastNext)
        return 100 * (below + equal * 0.5)
    }

    private static func truncate(_ probs: [Double], maxLen: Int) -> [Double] {
        probs.count <= maxLen ? probs : Array(probs.prefix(maxLen))
    }

    private static func sumArray(_ values: [Double]) -> Double {
        var total = 0.0
        for v in values { total += v }
        return total
    }

    private static func prefixSum(_ probs: [Double], through index: Int) -> Double {
        guard index >= 0, !probs.isEmpty else { return 0 }
        if index >= probs.count - 1 { return 1 }
        var total = 0.0
        var i = 0
        while i <= index {
            total += probs[i]
            i &+= 1
        }
        return min(1.0, total)
    }

    private static func buildCDF(_ probs: [Double]) -> [Double] {
        var cdf = [Double](repeating: 0, count: probs.count)
        var running = 0.0
        for i in probs.indices {
            running = min(1.0, running + probs[i])
            cdf[i] = running
        }
        return cdf
    }

    /// Computes P(S_k + T <= pulls) = sum_{i=0..pulls} S_k[i] * CDF_T[pulls - i] in O(pulls).
    private static func convolveTailCDF(_ dist: [Double], stepCDF: [Double], pulls: Int) -> Double {
        let cdfMax = stepCDF.count - 1
        guard cdfMax >= 0 else { return 0 }
        var total = 0.0
        dist.withUnsafeBufferPointer { dBuf in
            stepCDF.withUnsafeBufferPointer { cBuf in
                guard let dPtr = dBuf.baseAddress, let cPtr = cBuf.baseAddress else { return }
                let limit = min(dist.count - 1, pulls)
                var i = 0
                while i <= limit {
                    let rem = pulls &- i
                    let cdfVal = rem >= cdfMax ? 1.0 : cPtr[rem]
                    total += dPtr[i] * cdfVal
                    i &+= 1
                }
            }
        }
        return total
    }

    /// Computes `base^exponent` truncated to `maxLen` via binary exponentiation.
    private static func powerConvolve(_ base: [Double], exponent: Int, maxLen: Int) -> [Double] {
        var result: [Double]?
        var factor = truncate(base, maxLen: maxLen)
        var exp = exponent
        while exp > 0 {
            if (exp & 1) != 0 {
                if let current = result {
                    result = convolveTruncated(current, factor, maxLen: maxLen)
                } else {
                    result = factor
                }
            }
            exp >>= 1
            if exp > 0 {
                factor = convolveTruncated(factor, factor, maxLen: maxLen)
            }
        }
        return result ?? [1.0]
    }

    private static func convolveTruncated(_ a: [Double], _ b: [Double], maxLen: Int) -> [Double] {
        let aCount = a.count
        let bCount = b.count
        guard aCount > 0, bCount > 0 else { return [] }
        // Tighten active non-zero windows to skip zero padding.
        var aLo = 0
        while aLo < aCount && a[aLo] == 0 { aLo &+= 1 }
        guard aLo < aCount else { return [Double](repeating: 0, count: 1) }
        var aHi = aCount &- 1
        while aHi > aLo && a[aHi] == 0 { aHi &-= 1 }

        var bLo = 0
        while bLo < bCount && b[bLo] == 0 { bLo &+= 1 }
        guard bLo < bCount else { return [Double](repeating: 0, count: 1) }
        var bHi = bCount &- 1
        while bHi > bLo && b[bHi] == 0 { bHi &-= 1 }

        guard aLo &+ bLo < maxLen else { return [Double](repeating: 0, count: 1) }
        let outCount = min(maxLen, aHi &+ bHi &+ 1)
        var out = [Double](repeating: 0, count: outCount)
        a.withUnsafeBufferPointer { aBuf in
            b.withUnsafeBufferPointer { bBuf in
                out.withUnsafeMutableBufferPointer { oBuf in
                    guard let aPtr = aBuf.baseAddress, let bPtr = bBuf.baseAddress,
                          let oPtr = oBuf.baseAddress else { return }
                    let iMax = min(aHi, outCount &- 1 &- bLo)
                    var i = aLo
                    while i <= iMax {
                        let av = aPtr[i]
                        if av != 0 {
                            let jMax = min(bHi, outCount &- 1 &- i)
                            var j = bLo
                            let aVec = SIMD4<Double>(repeating: av)
                            let jLimit4 = jMax &- 3
                            while j <= jLimit4 {
                                let bVec = SIMD4<Double>(bPtr[j], bPtr[j &+ 1], bPtr[j &+ 2], bPtr[j &+ 3])
                                let idx = i &+ j
                                let cur = SIMD4<Double>(oPtr[idx], oPtr[idx &+ 1], oPtr[idx &+ 2], oPtr[idx &+ 3])
                                let sum = cur + aVec * bVec
                                oPtr[idx] = sum[0]
                                oPtr[idx &+ 1] = sum[1]
                                oPtr[idx &+ 2] = sum[2]
                                oPtr[idx &+ 3] = sum[3]
                                j &+= 4
                            }
                            while j <= jMax {
                                oPtr[i &+ j] += av * bPtr[j]
                                j &+= 1
                            }
                        }
                        i &+= 1
                    }
                }
            }
        }
        return out
    }
}
