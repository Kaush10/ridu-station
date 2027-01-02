import Foundation
import Synchronization

public enum PullCashbackProfile: Hashable, Sendable {
    case early
    case mixed
    case veteran
    case custom(m6ARankShare: Double)

    public var m6ARankShare: Double {
        switch self {
        case .early: 0.0
        case .mixed: 0.5
        case .veteran: 0.9
        case .custom(let share): Self.clamp(share)
        }
    }

    /// Expected Residual Signal tapes awarded on an off-banner S-rank loss.
    /// W-Engine 75/25 losses always grant 40 Signal (2 tapes); Exclusive Agent 50/50 losses scale
    /// from 0 tapes (unowned standard S-rank on early F2P rosters) up to 3 tapes on veteran rosters.
    public func lossTapes(on channel: SignalChannel) -> Int {
        switch channel {
        case .wEngine:
            ResidualSignalPayout.sRankNonM6 / ResidualSignalPayout.perTape
        case .exclusive:
            if m6ARankShare < 0.25 {
                ResidualSignalPayout.sRankFirstAgent / ResidualSignalPayout.perTape
            } else if m6ARankShare < 0.85 {
                ResidualSignalPayout.sRankNonM6 / ResidualSignalPayout.perTape
            } else {
                3
            }
        case .stable, .bangboo:
            0
        }
    }

    public static func fromRoster(_ agents: [HoYoLABAgentSummary]) -> PullCashbackProfile {
        let aRanks = agents.filter { $0.rarity == .a }
        guard !aRanks.isEmpty else { return .mixed }
        let m6Count = aRanks.filter { $0.mindscape >= 6 }.count
        return .custom(m6ARankShare: clamp(Double(m6Count) / Double(aRanks.count)))
    }

    private static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(1, max(0, value))
    }
}

extension PullCashbackProfile: Codable {
    private enum CodingKeys: String, CodingKey { case kind, m6ARankShare }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .kind) {
        case "early": self = .early
        case "mixed": self = .mixed
        case "veteran": self = .veteran
        case "custom":
            let raw = try c.decode(Double.self, forKey: .m6ARankShare)
            self = .custom(m6ARankShare: min(1, max(0, raw.isFinite ? raw : 0)))
        default:
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "Unknown cashback profile"))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .early:
            try c.encode("early", forKey: .kind)
        case .mixed:
            try c.encode("mixed", forKey: .kind)
        case .veteran:
            try c.encode("veteran", forKey: .kind)
        case .custom(let share):
            try c.encode("custom", forKey: .kind)
            try c.encode(min(1, max(0, share.isFinite ? share : 0)), forKey: .m6ARankShare)
        }
    }
}

public struct ChannelCashbackModel: Hashable, Codable, Sendable {
    public let aRankBaseRate: Double
    public let aRankHardPity: Int
    public let aRankAgentShare: Double

    public init(aRankBaseRate: Double, aRankHardPity: Int, aRankAgentShare: Double) {
        self.aRankBaseRate = aRankBaseRate
        self.aRankHardPity = aRankHardPity
        self.aRankAgentShare = aRankAgentShare
    }

    public static let exclusive = ChannelCashbackModel(aRankBaseRate: 0.094, aRankHardPity: 10, aRankAgentShare: 0.75)
    public static let wEngine = ChannelCashbackModel(aRankBaseRate: 0.15, aRankHardPity: 10, aRankAgentShare: 0.25)
    public static let none = ChannelCashbackModel(aRankBaseRate: 0, aRankHardPity: 10, aRankAgentShare: 0)

    public static func model(for channel: SignalChannel) -> ChannelCashbackModel {
        switch channel {
        case .exclusive, .stable: .exclusive
        case .wEngine: .wEngine
        case .bangboo: .none
        }
    }
}

public enum ResidualSignalPayout {
    public static let perTape = PullWallet.residualSignalPerPull
    static let aRankNonM6 = 8
    public static let sRankFirstAgent = 0
    public static let sRankNonM6 = 40
}

public struct RefundDistribution: Hashable, Sendable {
    public let probabilities: [Double]
    public let cumulative: [Double]
    public let expectedRefundedPulls: Double
    public let medianRefundedPulls: Int
    public let effectiveBudget: Double

    public var maxRefundedPulls: Int { max(0, probabilities.count - 1) }

    public func probability(within pulls: Int) -> Double {
        guard pulls >= 0 else { return 0 }
        guard pulls < cumulative.count else { return 1 }
        return cumulative[pulls]
    }

    public func probability(atLeast pulls: Int) -> Double {
        guard pulls > 0 else { return 1 }
        return max(0, 1 - probability(within: pulls - 1))
    }

    public func pullsNeeded(confidence: Double) -> Int {
        for (pulls, value) in cumulative.enumerated() where value >= PullDistribution.threshold(for: confidence) {
            return pulls
        }
        return maxRefundedPulls
    }

    static func pointMass(at refundedPulls: Int, budget: Int) -> RefundDistribution {
        let count = max(0, refundedPulls)
        var probabilities = [Double](repeating: 0, count: count + 1)
        probabilities[count] = 1
        var cumulative = [Double](repeating: 0, count: count + 1)
        cumulative[count] = 1
        return RefundDistribution(probabilities: probabilities, cumulative: cumulative,
                                  expectedRefundedPulls: Double(count), medianRefundedPulls: count,
                                  effectiveBudget: Double(budget) + Double(count))
    }
}

struct PullCashbackSolver {
    private static let remStates = 5
    private static let pruneThreshold = 1e-10
    private static let cyclePruneThreshold = 1e-11
    private static let refundComponentThreshold = 1e-6

    private struct SharedCycleKey: Hashable, Sendable {
        let channel: SignalChannel
        let pityModel: PityModel
        let cashbackProfile: PullCashbackProfile
        let startPity: Int
        let startSub: Int
    }

    private static let sharedCycleCacheLimit = 64
    private static let sharedCycleCache = Mutex<[SharedCycleKey: CycleTable]>([:])

    private struct CycleKey: Hashable {
        let channel: SignalChannel
        let startPity: Int
        let startSub: Int
    }

    struct MomentEntry: Sendable {
        let netPulls: Int
        let remainder: Int
        let probability: Double
        let mean: Double
        let variance: Double
    }

    private struct CycleMoments {
        var mass = 0.0
        var first = 0.0
        var second = 0.0

        mutating func add(mass: Double, refund: Double) {
            self.mass += mass
            first += mass * refund
            second += mass * refund * refund
        }

        mutating func add(_ other: Self, extraRefund: Int) {
            let extra = Double(extraRefund)
            mass += other.mass
            first += other.first + other.mass * extra
            second += other.second + 2 * extra * other.first + other.mass * extra * extra
        }

        func entry(netPulls: Int, remainder: Int) -> MomentEntry? {
            guard mass > 1e-14 else { return nil }
            let mean = first / mass
            return MomentEntry(netPulls: netPulls, remainder: remainder, probability: mass,
                               mean: mean, variance: max(0, second / mass - mean * mean))
        }
    }

    private struct CycleOutcomes {
        var hit = CycleMoments()
        var bRank = CycleMoments()
        var aRankWithoutM6 = CycleMoments()
    }

    struct NetHit: Sendable {
        let netPulls: Int
        let probability: Double
    }

    struct BudgetHit: Sendable {
        let netPulls: Int
        let prob: Double
        let mean: Double
        let twoMean: Double
        let refundVarMeanSq: Double
        let spent: Double
        let twoSpent: Double
        let spentVarMeanSq: Double

        init(_ entry: MomentEntry) {
            netPulls = entry.netPulls
            prob = entry.probability
            mean = entry.mean
            twoMean = 2 * entry.mean
            refundVarMeanSq = entry.variance + entry.mean * entry.mean
            spent = Double(entry.netPulls) + entry.mean
            twoSpent = 2 * spent
            spentVarMeanSq = entry.variance + spent * spent
        }
    }

    private struct UnclampedCoeffs {
        let off: Int
        let w, wR, w2R, wRV: Double
        let wV, wRVV, w2RV, wRefVarV: SIMD2<Double>

        @inline(__always)
        init(_ hit: BudgetHit, weight: Double, awardedTapes: Int) {
            let awarded = Double(awardedTapes)
            off = hit.netPulls &- awardedTapes
            w = weight * hit.prob
            wR = w * (hit.mean + awarded)
            w2R = 2 * wR
            wRV = w * (hit.refundVarMeanSq + awarded * (hit.twoMean + awarded))
            wV = SIMD2<Double>(repeating: w)
            wRVV = SIMD2<Double>(repeating: wR)
            w2RV = SIMD2<Double>(repeating: w2R)
            wRefVarV = SIMD2<Double>(repeating: wRV)
        }
    }

    private struct SpentCoeffs {
        let netPulls: Int
        let off: Int
        let w, wR, w2R, wRV, wS, w2S, wSV: Double
        let wV, wRVV, w2RV, wRefVarV, wSVV, w2SV, wSpVarV: SIMD2<Double>

        @inline(__always)
        init(_ hit: BudgetHit, weight: Double, awardedTapes: Int) {
            let awarded = Double(awardedTapes)
            netPulls = hit.netPulls
            off = hit.netPulls &- awardedTapes
            w = weight * hit.prob
            wR = w * (hit.mean + awarded)
            w2R = 2 * wR
            wRV = w * (hit.refundVarMeanSq + awarded * (hit.twoMean + awarded))
            wS = w * hit.spent
            w2S = w * hit.twoSpent
            wSV = w * hit.spentVarMeanSq
            wV = SIMD2<Double>(repeating: w)
            wRVV = SIMD2<Double>(repeating: wR)
            w2RV = SIMD2<Double>(repeating: w2R)
            wRefVarV = SIMD2<Double>(repeating: wRV)
            wSVV = SIMD2<Double>(repeating: wS)
            w2SV = SIMD2<Double>(repeating: w2S)
            wSpVarV = SIMD2<Double>(repeating: wSV)
        }
    }

    struct CycleTable: Sendable {
        struct FromRemainder: Sendable {
            let hits: [MomentEntry]
            let hitsByEndRem: [[NetHit]]
            let summedHits: [NetHit]
            let budgetHitsByEndRem: [[BudgetHit]]
            let bustByRemaining: [MomentEntry?]
        }

        let maxPulls: Int
        let starts: [FromRemainder]
    }

    struct GoalCycles: Sendable {
        let first: CycleTable
        let afterLoss: CycleTable?
        let winRate: Double
        let winTapes: Int
        let lossTapes: Int
    }

    /// Layout: `(credit * remStates + rem) * bStride + b` so `b` is stride-1 contiguous.
    private struct CashbackState {
        let maxB: Int
        let maxCredit: Int
        let bStride: Int
        let values: [Double]
    }

    private struct BudgetSuffixSums {
        var mass: [Double] = []
        var r1: [Double] = []
        var r2: [Double] = []
        var s1: [Double] = []
        var s2: [Double] = []

        init(enabled: Bool, stride: Int) {
            guard enabled else { return }
            let count = stride + 1
            mass = [Double](repeating: 0, count: count)
            r1 = [Double](repeating: 0, count: count)
            r2 = [Double](repeating: 0, count: count)
            s1 = [Double](repeating: 0, count: count)
            s2 = [Double](repeating: 0, count: count)
        }

        mutating func fill(from source: BudgetSoA, sBase: Int, lo: Int, hi: Int) {
            var aM = 0.0, aR1 = 0.0, aR2 = 0.0, aS1 = 0.0, aS2 = 0.0
            mass[hi &+ 1] = 0; r1[hi &+ 1] = 0; r2[hi &+ 1] = 0; s1[hi &+ 1] = 0; s2[hi &+ 1] = 0
            var r = hi
            while r >= lo {
                let idx = sBase &+ r
                aM += source.mass[idx]; mass[r] = aM
                aR1 += source.r1[idx]; r1[r] = aR1
                aR2 += source.r2[idx]; r2[r] = aR2
                aS1 += source.s1[idx]; s1[r] = aS1
                aS2 += source.s2[idx]; s2[r] = aS2
                r &-= 1
            }
        }
    }

    /// Structure-of-Arrays for budget DP: `rem * stride + remaining` so `remaining` is stride-1 contiguous.
    /// Until a state clamps at `nextCap`, `spent == (initialCap - remaining - startTapes) + refund` is an exact
    /// conservation law, so `s1` and `s2` are only materialized and propagated once clamping can occur.
    private struct BudgetSoA {
        let stride: Int
        var tracksSpent: Bool
        var mass: [Double]
        var r1: [Double]
        var r2: [Double]
        var s1: [Double]
        var s2: [Double]

        init(cap: Int, tracksSpent: Bool) {
            let stride = cap + 1
            let count = stride * PullCashbackSolver.remStates
            self.stride = stride
            self.tracksSpent = tracksSpent
            mass = [Double](repeating: 0, count: count)
            r1 = [Double](repeating: 0, count: count)
            r2 = [Double](repeating: 0, count: count)
            s1 = tracksSpent ? [Double](repeating: 0, count: count) : []
            s2 = tracksSpent ? [Double](repeating: 0, count: count) : []
        }

        @inline(__always)
        func moments(at idx: Int, spentOffset: Int) -> BudgetMoments {
            let m = mass[idx], r1v = r1[idx], r2v = r2[idx]
            if tracksSpent {
                return BudgetMoments(mass: m, refundFirst: r1v, refundSecond: r2v, spentFirst: s1[idx], spentSecond: s2[idx])
            }
            let c = Double(spentOffset)
            return BudgetMoments(mass: m, refundFirst: r1v, refundSecond: r2v,
                                 spentFirst: c * m + r1v, spentSecond: c * c * m + 2 * c * r1v + r2v)
        }

        func activeRanges() -> (ranges: [(lo: Int, hi: Int)], maxHi: Int) {
            var ranges: [(lo: Int, hi: Int)] = []
            ranges.reserveCapacity(PullCashbackSolver.remStates)
            var maxHi = 0
            for rem in 0..<PullCashbackSolver.remStates {
                let base = rem &* stride
                var lo = stride, hi = 0, r = 1
                while r < stride {
                    if mass[base &+ r] > 1e-14 {
                        if r < lo { lo = r }
                        hi = r
                    }
                    r &+= 1
                }
                if hi > maxHi { maxHi = hi }
                ranges.append((lo, hi))
            }
            return (ranges, maxHi)
        }

        mutating func materializeSpent(baseOffset: Int) {
            guard !tracksSpent else { return }
            let count = mass.count
            s1 = [Double](repeating: 0, count: count)
            s2 = [Double](repeating: 0, count: count)
            for rem in 0..<PullCashbackSolver.remStates {
                let base = rem &* stride
                var r = 0
                while r < stride {
                    let idx = base &+ r
                    let m = mass[idx]
                    if m > 0 {
                        let c = Double(baseOffset &- r)
                        let r1v = r1[idx]
                        s1[idx] = c * m + r1v
                        s2[idx] = c * c * m + 2 * c * r1v + r2[idx]
                    }
                    r &+= 1
                }
            }
            tracksSpent = true
        }

        mutating func accumulate(from source: BudgetSoA, sBase: Int, table: CycleTable.FromRemainder,
                                 lo: Int, hi: Int, weight: Double, awardedTapes: Int, dstCap: Int,
                                 suffix: BudgetSuffixSums?) {
            let dstStride = stride
            if !tracksSpent {
                source.mass.withUnsafeBufferPointer { sM in
                    source.r1.withUnsafeBufferPointer { sR1 in
                        source.r2.withUnsafeBufferPointer { sR2 in
                            mass.withUnsafeMutableBufferPointer { dM in
                                r1.withUnsafeMutableBufferPointer { dR1 in
                                    r2.withUnsafeMutableBufferPointer { dR2 in
                                        guard let sM = sM.baseAddress, let sR1 = sR1.baseAddress, let sR2 = sR2.baseAddress,
                                              let dM = dM.baseAddress, let dR1 = dR1.baseAddress, let dR2 = dR2.baseAddress else { return }
                                        for endRem in 0..<PullCashbackSolver.remStates {
                                            let dBase = endRem &* dstStride
                                            table.budgetHitsByEndRem[endRem].withUnsafeBufferPointer { hits in
                                                guard let base = hits.baseAddress else { return }
                                                PullCashbackSolver.stepBudgetUnclampedBlocked(
                                                    srcM: sM + sBase, srcR1: sR1 + sBase, srcR2: sR2 + sBase,
                                                    dstM: dM + dBase, dstR1: dR1 + dBase, dstR2: dR2 + dBase,
                                                    hits: base, hitCount: hits.count, lo: lo, hi: hi,
                                                    weight: weight, awardedTapes: awardedTapes
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            } else {
                let suf = suffix ?? BudgetSuffixSums(enabled: false, stride: 0)
                let useSuffix = suffix != nil
                source.mass.withUnsafeBufferPointer { sM in
                    source.r1.withUnsafeBufferPointer { sR1 in
                        source.r2.withUnsafeBufferPointer { sR2 in
                            source.s1.withUnsafeBufferPointer { sS1 in
                                source.s2.withUnsafeBufferPointer { sS2 in
                                    mass.withUnsafeMutableBufferPointer { dM in
                                        r1.withUnsafeMutableBufferPointer { dR1 in
                                            r2.withUnsafeMutableBufferPointer { dR2 in
                                                s1.withUnsafeMutableBufferPointer { dS1 in
                                                    s2.withUnsafeMutableBufferPointer { dS2 in
                                                        suf.mass.withUnsafeBufferPointer { fM in
                                                            suf.r1.withUnsafeBufferPointer { fR1 in
                                                                suf.r2.withUnsafeBufferPointer { fR2 in
                                                                    suf.s1.withUnsafeBufferPointer { fS1 in
                                                                        suf.s2.withUnsafeBufferPointer { fS2 in
                                                                            guard let sM = sM.baseAddress, let sR1 = sR1.baseAddress,
                                                                                  let sR2 = sR2.baseAddress, let sS1 = sS1.baseAddress,
                                                                                  let sS2 = sS2.baseAddress, let dM = dM.baseAddress,
                                                                                  let dR1 = dR1.baseAddress, let dR2 = dR2.baseAddress,
                                                                                  let dS1 = dS1.baseAddress, let dS2 = dS2.baseAddress else { return }
                                                                            for endRem in 0..<PullCashbackSolver.remStates {
                                                                                let dBase = endRem &* dstStride
                                                                                table.budgetHitsByEndRem[endRem].withUnsafeBufferPointer { hits in
                                                                                    guard let base = hits.baseAddress else { return }
                                                                                    PullCashbackSolver.stepBudgetSpentBlocked(
                                                                                        srcM: sM + sBase, srcR1: sR1 + sBase, srcR2: sR2 + sBase,
                                                                                        srcS1: sS1 + sBase, srcS2: sS2 + sBase,
                                                                                        dstM: dM + dBase, dstR1: dR1 + dBase, dstR2: dR2 + dBase,
                                                                                        dstS1: dS1 + dBase, dstS2: dS2 + dBase,
                                                                                        sufM: useSuffix ? fM.baseAddress : nil,
                                                                                        sufR1: useSuffix ? fR1.baseAddress : nil,
                                                                                        sufR2: useSuffix ? fR2.baseAddress : nil,
                                                                                        sufS1: useSuffix ? fS1.baseAddress : nil,
                                                                                        sufS2: useSuffix ? fS2.baseAddress : nil,
                                                                                        hits: base, hitCount: hits.count, lo: lo, hi: hi,
                                                                                        weight: weight, awardedTapes: awardedTapes, dstCap: dstCap
                                                                                    )
                                                                                }
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private struct BudgetMoments {
        var mass = 0.0
        var refundFirst = 0.0
        var refundSecond = 0.0
        var spentFirst = 0.0
        var spentSecond = 0.0

        mutating func add(_ source: Self, weight: Double, refund: Double = 0, spent: Double = 0, variance: Double = 0) {
            let addedMass = source.mass * weight
            mass += addedMass
            refundFirst += weight * source.refundFirst + addedMass * refund
            refundSecond += weight * (source.refundSecond + 2 * refund * source.refundFirst)
                + addedMass * (variance + refund * refund)
            spentFirst += weight * source.spentFirst + addedMass * spent
            spentSecond += weight * (source.spentSecond + 2 * spent * source.spentFirst)
                + addedMass * (variance + spent * spent)
        }
    }

    let probabilityEngine: GachaProbabilityEngine
    let cashbackProfile: PullCashbackProfile

    func prepareCurves(goals: [PullGoal], pity: [SignalChannel: GachaPity], startingResidualSignal: Int,
                       rawHardCaps: [Int]) -> (cycles: [GoalCycles], cashbackCDFs: [[Double]]) {
        let startTapes = startingResidualSignal / ResidualSignalPayout.perTape
        let startSignalRemainder = startingResidualSignal % ResidualSignalPayout.perTape
        let startRem = startSignalRemainder / 4
        let startSub = startSignalRemainder % 4

        guard !goals.isEmpty else {
            return ([], [])
        }

        var cycleCache: [CycleKey: CycleTable] = [:]
        func table(for channel: SignalChannel, startPity: Int) -> CycleTable {
            let key = CycleKey(channel: channel, startPity: startPity, startSub: startSub)
            if let cached = cycleCache[key] { return cached }
            let sharedKey = SharedCycleKey(channel: channel, pityModel: probabilityEngine.model(for: channel),
                                           cashbackProfile: cashbackProfile, startPity: startPity, startSub: startSub)
            if let hit = Self.sharedCycleCache.withLock({ $0[sharedKey] }) {
                cycleCache[key] = hit
                return hit
            }
            let computed = computeCycleTable(channel: channel, startPity: startPity, startSub: startSub)
            Self.sharedCycleCache.withLock { cache in
                if cache.count >= Self.sharedCycleCacheLimit {
                    cache = cache.filter { $0.key.startPity == 0 && $0.key.startSub == 0 }
                    if cache.count >= Self.sharedCycleCacheLimit { cache.removeAll(keepingCapacity: true) }
                }
                cache[sharedKey] = computed
            }
            cycleCache[key] = computed
            return computed
        }

        var currentPity = pity
        let cycles = goals.enumerated().map { index, goal in
            let channel = goal.channel
            let channelPity = currentPity[channel] ?? .fresh
            let model = probabilityEngine.model(for: channel)
            let winRate = channelPity.guaranteed ? 1 : model.featuredRate
            let winTapes = index == goals.count - 1 ? 0 : goal.featuredResidualSignal / ResidualSignalPayout.perTape
            let lossTapes = cashbackProfile.lossTapes(on: channel)
            let first = table(for: channel, startPity: channelPity.pulls)
            let afterLoss = winRate < 1 ? table(for: channel, startPity: 0) : nil
            currentPity[channel] = .fresh
            return GoalCycles(first: first, afterLoss: afterLoss, winRate: winRate, winTapes: winTapes, lossTapes: lossTapes)
        }

        let cashbackCDFs = solveCashbackCDFs(cycles: cycles, startTapes: startTapes, startRem: startRem, rawHardCaps: rawHardCaps)
        return (cycles, cashbackCDFs)
    }

    func solveBudget(cycles: [GoalCycles], budget: Int, startingResidualSignal: Int) -> (RefundDistribution, PullOutcomeStats) {
        let startTapes = startingResidualSignal / ResidualSignalPayout.perTape
        let startRem = (startingResidualSignal % ResidualSignalPayout.perTape) / 4
        guard !cycles.isEmpty else {
            let outcome = PullOutcomeStats(mean: 0, secondMoment: 0,
                                           remainingOnSuccess: Double(budget) + Double(startTapes), maximumPulls: 0,
                                           milestoneStopProbabilities: [1])
            return (.pointMass(at: startTapes, budget: budget), outcome)
        }
        return solveBudget(cycles: cycles, budget: budget, startTapes: startTapes, startRem: startRem)
    }

    private func solveCashbackCDFs(cycles: [GoalCycles], startTapes: Int, startRem: Int, rawHardCaps: [Int]) -> [[Double]] {
        var initialValues = [Double](repeating: 0, count: Self.remStates)
        initialValues[startRem] = 1
        var state = CashbackState(maxB: 0, maxCredit: 0, bStride: 1, values: initialValues)
        var cdfs: [[Double]] = []
        cdfs.reserveCapacity(cycles.count)
        var collapsedScratch: [Double] = []

        for (index, cycle) in cycles.enumerated() {
            let isLast = index == cycles.count - 1
            if isLast {
                if let afterLoss = cycle.afterLoss {
                    let base = convolve(state: state, creditOffset: 0, with: cycle.first, awardedTapes: 0,
                                        collapsed: &collapsedScratch)
                    cdfs.append(convolveFinalToCDF(base: base, winRate: cycle.winRate, creditOffset: cycle.lossTapes,
                                                   afterLoss: afterLoss, startTapes: startTapes,
                                                   targetMaxPulls: rawHardCaps[index], collapsed: &collapsedScratch))
                } else {
                    cdfs.append(convolveFinalToCDF(base: state, winRate: 0, creditOffset: 0,
                                                   afterLoss: cycle.first, startTapes: startTapes,
                                                   targetMaxPulls: rawHardCaps[index], collapsed: &collapsedScratch))
                }
            } else if let afterLoss = cycle.afterLoss {
                // Both win and loss branches convolve the same `state` with `cycle.first`;
                // they differ only by the constant credit shift (`winTapes` vs `lossTapes`).
                let base = convolve(state: state, creditOffset: 0, with: cycle.first, awardedTapes: 0,
                                    collapsed: &collapsedScratch)
                let guaranteed = convolve(state: base, creditOffset: cycle.lossTapes, with: afterLoss,
                                          awardedTapes: cycle.winTapes, collapsed: &collapsedScratch)
                state = blendShifted(weight: cycle.winRate, primary: base, primaryCreditShift: cycle.winTapes,
                                     secondary: guaranteed)
                cdfs.append(collapseToCDF(state: state, startTapes: startTapes, targetMaxPulls: rawHardCaps[index]))
            } else {
                state = convolve(state: state, creditOffset: 0, with: cycle.first, awardedTapes: cycle.winTapes,
                                 collapsed: &collapsedScratch)
                cdfs.append(collapseToCDF(state: state, startTapes: startTapes, targetMaxPulls: rawHardCaps[index]))
            }
        }
        return cdfs
    }

    private func solveBudget(cycles: [GoalCycles], budget: Int, startTapes: Int, startRem: Int) -> (RefundDistribution, PullOutcomeStats) {
        guard budget > 0 || startTapes > 0 else {
            let stops = [1.0] + [Double](repeating: 0, count: cycles.count)
            let outcome = PullOutcomeStats(mean: 0, secondMoment: 0, remainingOnSuccess: nil, maximumPulls: 0,
                                           milestoneStopProbabilities: stops)
            return (.pointMass(at: 0, budget: budget), outcome)
        }

        var remainingCaps = [Int](repeating: 0, count: cycles.count + 1)
        for index in cycles.indices.reversed() {
            let cycle = cycles[index]
            remainingCaps[index] = remainingCaps[index + 1] + cycle.first.maxPulls + (cycle.afterLoss?.maxPulls ?? 0)
        }

        let cap = remainingCaps[0]
        let initialCap = min(budget, cap) + min(startTapes, max(0, cap - budget))
        let initialRefund = Double(startTapes)
        let spentBaseOffset = initialCap - startTapes
        var alive = BudgetSoA(cap: initialCap, tracksSpent: false)
        let startIndex = startRem * alive.stride + initialCap
        alive.mass[startIndex] = 1
        alive.r1[startIndex] = initialRefund
        alive.r2[startIndex] = initialRefund * initialRefund

        var stops: [BudgetMoments] = []
        var pmf: [Double] = []
        var binsScratch: [Double] = []
        for (index, cycle) in cycles.enumerated() {
            let nextCap = remainingCaps[index + 1]
            var stopped = BudgetMoments()
            if let afterLoss = cycle.afterLoss {
                let loseRate = 1 - cycle.winRate
                let midCap = nextCap + afterLoss.maxPulls
                let (win, mid) = stepBudgetSplit(alive, cycle: cycle.first,
                                                 winTapes: cycle.winTapes, winCap: nextCap, winWeight: cycle.winRate,
                                                 lossTapes: cycle.lossTapes, lossCap: midCap, lossWeight: loseRate,
                                                 spentBaseOffset: spentBaseOffset,
                                                 minK: startTapes, stopped: &stopped, pmf: &pmf, bins: &binsScratch)
                var lose = stepBudget(mid, cycle: afterLoss, awardedTapes: cycle.winTapes, nextCap: nextCap,
                                      weight: 1, spentBaseOffset: spentBaseOffset,
                                      minK: startTapes, stopped: &stopped, pmf: &pmf, bins: &binsScratch)
                var merged = win
                if merged.tracksSpent != lose.tracksSpent {
                    merged.materializeSpent(baseOffset: spentBaseOffset)
                    lose.materializeSpent(baseOffset: spentBaseOffset)
                }
                let totalCount = merged.mass.count
                var k = 0
                if merged.tracksSpent {
                    while k < totalCount {
                        merged.mass[k] += lose.mass[k]
                        merged.r1[k] += lose.r1[k]
                        merged.r2[k] += lose.r2[k]
                        merged.s1[k] += lose.s1[k]
                        merged.s2[k] += lose.s2[k]
                        k &+= 1
                    }
                } else {
                    while k < totalCount {
                        merged.mass[k] += lose.mass[k]
                        merged.r1[k] += lose.r1[k]
                        merged.r2[k] += lose.r2[k]
                        k &+= 1
                    }
                }
                alive = merged
            } else {
                alive = stepBudget(alive, cycle: cycle.first, awardedTapes: cycle.winTapes, nextCap: nextCap,
                                   weight: cycle.winRate, spentBaseOffset: spentBaseOffset,
                                   minK: startTapes, stopped: &stopped, pmf: &pmf, bins: &binsScratch)
            }
            stops.append(stopped)
        }

        if !alive.tracksSpent {
            alive.materializeSpent(baseOffset: spentBaseOffset)
        }
        var success = BudgetMoments()
        for k in alive.mass.indices {
            success.mass += alive.mass[k]
            success.refundFirst += alive.r1[k]
            success.refundSecond += alive.r2[k]
            success.spentFirst += alive.s1[k]
            success.spentSecond += alive.s2[k]
        }
        stops.append(success)
        addRefundComponent(success, to: &pmf, minK: startTapes, bins: &binsScratch)
        var terminal = BudgetMoments()
        for stop in stops {
            terminal.add(stop, weight: 1)
        }
        let remaining = success.mass > 0
            ? max(0, Double(budget) + (success.refundFirst - success.spentFirst) / success.mass) : nil
        let outcome = PullOutcomeStats(mean: terminal.spentFirst / terminal.mass,
                                       secondMoment: terminal.spentSecond / terminal.mass,
                                       remainingOnSuccess: remaining, maximumPulls: cap,
                                       milestoneStopProbabilities: stops.map { $0.mass / terminal.mass })

        let totalMass = pmf.reduce(0, +)
        guard totalMass > 0 else {
            return (.pointMass(at: startTapes, budget: budget), outcome)
        }
        var i = 0
        while i < pmf.count {
            pmf[i] /= totalMass
            i &+= 1
        }
        while pmf.count > 1, pmf.last ?? 0 < 1e-12 {
            pmf.removeLast()
        }
        let renormalized = pmf.reduce(0, +)
        if renormalized > 0 {
            var j = 0
            while j < pmf.count {
                pmf[j] /= renormalized
                j &+= 1
            }
        }

        var cumulative = [Double](repeating: 0, count: pmf.count)
        var running = 0.0
        var median = 0
        var foundMedian = false
        var k = 0
        while k < pmf.count {
            running = min(1, running + pmf[k])
            cumulative[k] = running
            if !foundMedian && running >= 0.5 - PullDistribution.tolerance {
                median = k
                foundMedian = true
            }
            k &+= 1
        }
        if !cumulative.isEmpty {
            cumulative[cumulative.count - 1] = 1
        }

        let expected = terminal.refundFirst / terminal.mass
        let refunds = RefundDistribution(probabilities: pmf, cumulative: cumulative, expectedRefundedPulls: expected,
                                         medianRefundedPulls: median, effectiveBudget: Double(budget) + expected)
        return (refunds, outcome)
    }

    private func computeCycleTable(channel: SignalChannel, startPity: Int, startSub: Int) -> CycleTable {
        let pityModel = probabilityEngine.model(for: channel)
        let cashbackModel = ChannelCashbackModel.model(for: channel)
        // Custom ramps can reach certainty before hard pity.
        let remaining = pityModel.hardPity - startPity
        let maxPulls = (1...remaining).first { pityModel.rate(atPull: startPity + $0) == 1 } ?? remaining
        let aHardPity = cashbackModel.aRankHardPity
        let aLast = aHardPity - 1
        let aBaseRate = cashbackModel.aRankBaseRate
        let yieldsCashback = aBaseRate > 0
        let pM6GivenA = cashbackModel.aRankAgentShare * cashbackProfile.m6ARankShare
        let pNonM6GivenA = 1 - pM6GivenA

        let nbStride = Self.remStates * aHardPity
        let dpCount = (maxPulls + 1) * nbStride
        var dp = [Double](repeating: 0, count: dpCount)
        var nextDP = [Double](repeating: 0, count: dpCount)
        dp[0] = 1
        var outcomes = [CycleOutcomes](repeating: CycleOutcomes(), count: (maxPulls + 1) * Self.remStates)
        var minNB = 0
        var maxNB = 0
        let threshold = Self.cyclePruneThreshold

        for step in 1...maxPulls {
            let ps = pityModel.rate(atPull: startPity + step)
            let notS = 1 - ps
            let paBase = yieldsCashback ? min(notS, aBaseRate) : 0
            let pbBase = notS - paBase
            let clearStart = minNB &* nbStride
            let clearEnd = min(dpCount, (maxNB &+ 2) &* nbStride)

            var nextMinNB = maxPulls
            var nextMaxNB = 0

            dp.withUnsafeBufferPointer { cur in
                nextDP.withUnsafeMutableBufferPointer { nxt in
                    outcomes.withUnsafeMutableBufferPointer { outcomes in
                        for index in clearStart..<clearEnd { nxt[index] = 0 }

                        for nb in minNB...maxNB {
                            let refund = Double((step &- 1) &- nb)
                            let baseNB = nb &* nbStride
                            let nextBaseNB = baseNB &+ nbStride
                            var touchedStay = false
                            var touchedAdvance = false

                            let apLimit = min(step, aLast)
                            for rem in 0..<Self.remStates {
                                let baseR = baseNB &+ rem &* aHardPity
                                let nextBaseR = nextBaseNB &+ rem &* aHardPity
                                if yieldsCashback {
                                    var sum0toLast = 0.0
                                    for ap in 0..<apLimit {
                                        let p = cur[baseR &+ ap]
                                        if p > threshold {
                                            sum0toLast += p
                                            if pbBase > 0 { nxt[nextBaseR &+ ap &+ 1] += p * pbBase }
                                        }
                                    }
                                    let pLast = step >= aHardPity ? cur[baseR &+ aLast] : 0
                                    let activeLast = pLast > threshold ? pLast : 0
                                    let totalRem = sum0toLast + activeLast
                                    guard totalRem > 0 else { continue }

                                    let index = (nb &+ 1) &* Self.remStates &+ rem
                                    outcomes[index].hit.add(mass: totalRem * ps, refund: refund)
                                    if notS > 0 {
                                        if sum0toLast > 0 && pbBase > 0 {
                                            outcomes[index].bRank.add(mass: sum0toLast * pbBase, refund: refund)
                                            touchedAdvance = true
                                        }
                                        let aMass = sum0toLast * paBase + activeLast * notS
                                        if aMass > 0 {
                                            let nonM6Mass = aMass * pNonM6GivenA
                                            outcomes[index].aRankWithoutM6.add(mass: nonM6Mass, refund: refund)
                                            let newRem = rem &+ 2
                                            if newRem >= Self.remStates {
                                                nxt[baseNB &+ (newRem &- Self.remStates) &* aHardPity] += nonM6Mass
                                                touchedStay = true
                                            } else {
                                                nxt[nextBaseNB &+ newRem &* aHardPity] += nonM6Mass
                                                touchedAdvance = true
                                            }
                                            if pM6GivenA > 0 {
                                                nxt[baseR] += aMass * pM6GivenA
                                                touchedStay = true
                                            }
                                        }
                                    }
                                } else {
                                    let p = cur[baseR]
                                    guard p > threshold else { continue }
                                    let index = (nb &+ 1) &* Self.remStates &+ rem
                                    outcomes[index].hit.add(mass: p * ps, refund: refund)
                                    if notS > 0 {
                                        let nextMass = p * notS
                                        outcomes[index].bRank.add(mass: nextMass, refund: refund)
                                        nxt[nextBaseR] += nextMass
                                        touchedAdvance = true
                                    }
                                }
                            }

                            if touchedStay {
                                nextMinNB = min(nextMinNB, nb)
                                nextMaxNB = max(nextMaxNB, nb)
                            }
                            if touchedAdvance {
                                nextMinNB = min(nextMinNB, nb &+ 1)
                                nextMaxNB = max(nextMaxNB, nb &+ 1)
                            }
                        }
                    }
                }
            }

            swap(&dp, &nextDP)
            if nextMinNB > nextMaxNB { break }
            minNB = nextMinNB
            maxNB = nextMaxNB
        }

        // Starting with residual signal can shift a path by one tape. Reuse the zero-start
        // outcomes in exact 0..<20 Signal units (`start * 4 + startSub`) without truncating mod-4 remainders.
        let starts = (0..<Self.remStates).map { start in
            let startSignal = start * 4 + startSub
            var hits: [MomentEntry] = []
            var busts = [CycleMoments](repeating: CycleMoments(), count: maxPulls + 1)
            for net in 1...maxPulls {
                for rem in 0..<Self.remStates {
                    let outcomes = outcomes[net * Self.remStates + rem]
                    let (carry, endSignal) = (startSignal + rem * 4)
                        .quotientAndRemainder(dividingBy: ResidualSignalPayout.perTape)
                    let end = endSignal / 4
                    let cost = net - carry
                    var hit = CycleMoments()
                    hit.add(outcomes.hit, extraRefund: carry)
                    if let entry = hit.entry(netPulls: cost, remainder: end) { hits.append(entry) }
                    busts[cost].add(outcomes.bRank, extraRefund: carry)
                    if endSignal + ResidualSignalPayout.aRankNonM6 < ResidualSignalPayout.perTape {
                        busts[cost].add(outcomes.aRankWithoutM6, extraRefund: carry)
                    }
                }
            }
            hits.sort { $0.netPulls < $1.netPulls }
            var hitsByEndRem = [[NetHit]](repeating: [], count: Self.remStates)
            var budgetHitsByEndRem = [[BudgetHit]](repeating: [], count: Self.remStates)
            var summedHits: [NetHit] = []
            summedHits.reserveCapacity(maxPulls)
            for hit in hits {
                hitsByEndRem[hit.remainder].append(NetHit(netPulls: hit.netPulls, probability: hit.probability))
                budgetHitsByEndRem[hit.remainder].append(BudgetHit(hit))
                if let last = summedHits.last, last.netPulls == hit.netPulls {
                    summedHits[summedHits.count - 1] = NetHit(netPulls: last.netPulls,
                                                              probability: last.probability + hit.probability)
                } else {
                    summedHits.append(NetHit(netPulls: hit.netPulls, probability: hit.probability))
                }
            }
            let bustByRemaining = busts.enumerated().map { $0.element.entry(netPulls: $0.offset, remainder: 0) }
            return CycleTable.FromRemainder(hits: hits, hitsByEndRem: hitsByEndRem, summedHits: summedHits,
                                            budgetHitsByEndRem: budgetHitsByEndRem, bustByRemaining: bustByRemaining)
        }
        return CycleTable(maxPulls: maxPulls, starts: starts)
    }

    private func convolve(state: CashbackState, creditOffset: Int, with cycle: CycleTable, awardedTapes: Int,
                          collapsed: inout [Double]) -> CashbackState {
        let maxEffCredit = state.maxCredit + creditOffset
        let newMaxB = state.maxB + cycle.maxPulls
        let newMaxCredit = awardedTapes + max(0, maxEffCredit - 1)
        let remStates = Self.remStates
        let srcBStride = state.bStride
        let outBStride = newMaxB + 1
        var out = [Double](repeating: 0, count: (newMaxCredit + 1) * remStates * outBStride)
        var highestB = 0
        let threshold = Self.pruneThreshold
        let collapsedCount = state.maxB + maxEffCredit + 1
        if collapsed.count < collapsedCount {
            collapsed = [Double](repeating: 0, count: collapsedCount)
        }

        state.values.withUnsafeBufferPointer { source in
            out.withUnsafeMutableBufferPointer { destination in
                collapsed.withUnsafeMutableBufferPointer { collapsedBuf in
                    guard let src = source.baseAddress, let dst = destination.baseAddress,
                          let col = collapsedBuf.baseAddress else { return }
                    for remainder in 0..<remStates {
                        let table = cycle.starts[remainder]
                        guard let lastHit = table.hits.last else { continue }
                        let lastNetPulls = lastHit.netPulls

                        var minIdx = collapsedCount
                        var maxIdx = -1
                        var z = 0
                        while z < collapsedCount {
                            col[z] = 0
                            z &+= 1
                        }

                        var smallCount = 0
                        while smallCount < table.hits.count && table.hits[smallCount].netPulls <= maxEffCredit {
                            smallCount &+= 1
                        }

                        table.hits.withUnsafeBufferPointer { cycleHits in
                            guard let hits = cycleHits.baseAddress else { return }
                            for c in 0...state.maxCredit {
                                let effCredit = c &+ creditOffset
                                let srcRow = src + (c &* remStates &+ remainder) &* srcBStride
                                var b = 0
                                while b <= state.maxB {
                                    let mass = srcRow[b]
                                    if mass > threshold {
                                        if smallCount > 0 {
                                            var i = 0
                                            while i < smallCount {
                                                let hit = hits[i]
                                                if hit.netPulls > effCredit { break }
                                                let newCredit = effCredit &- hit.netPulls &+ awardedTapes
                                                let dstRow = (newCredit &* remStates &+ hit.remainder) &* outBStride
                                                dst[dstRow &+ b] += mass * hit.probability
                                                i &+= 1
                                            }
                                            while i < smallCount {
                                                let hit = hits[i]
                                                let dstB = b &- effCredit &+ hit.netPulls
                                                let dstRow = (awardedTapes &* remStates &+ hit.remainder) &* outBStride
                                                dst[dstRow &+ dstB] += mass * hit.probability
                                                i &+= 1
                                            }
                                        }
                                        let peakB = b &+ max(0, lastNetPulls &- effCredit)
                                        if peakB > highestB { highestB = peakB }
                                        let sIdx = (b &- effCredit) &+ maxEffCredit
                                        col[sIdx] += mass
                                        if sIdx < minIdx { minIdx = sIdx }
                                        if sIdx > maxIdx { maxIdx = sIdx }
                                    }
                                    b &+= 1
                                }
                            }
                        }

                        if minIdx <= maxIdx {
                            for endRem in 0..<remStates {
                                let endHits = table.hitsByEndRem[endRem]
                                let dstRow = dst + (awardedTapes &* remStates &+ endRem) &* outBStride
                                endHits.withUnsafeBufferPointer { endBuf in
                                    guard let hits = endBuf.baseAddress else { return }
                                    Self.convolveBlocked(col: col, minIdx: minIdx, maxIdx: maxIdx, dstRow: dstRow,
                                                         hits: hits, count: endBuf.count, maxEffCredit: maxEffCredit)
                                }
                            }
                        }
                    }
                }
            }
        }

        return CashbackState(maxB: highestB, maxCredit: newMaxCredit, bStride: outBStride, values: out)
    }

    private func convolveFinalToCDF(base: CashbackState, winRate: Double, creditOffset: Int, afterLoss: CycleTable,
                                    startTapes: Int, targetMaxPulls: Int, collapsed: inout [Double]) -> [Double] {
        let maxEffCredit = base.maxCredit + creditOffset
        let rawMaxB = max(targetMaxPulls + startTapes, base.maxB + afterLoss.maxPulls)
        let remStates = Self.remStates
        let srcBStride = base.bStride
        let threshold = Self.pruneThreshold
        let loseWeight = 1 - winRate
        var rawPMF = [Double](repeating: 0, count: rawMaxB + 1)
        let collapsedCount = base.maxB + maxEffCredit + 1
        if collapsed.count < collapsedCount {
            collapsed = [Double](repeating: 0, count: collapsedCount)
        }

        base.values.withUnsafeBufferPointer { source in
            rawPMF.withUnsafeMutableBufferPointer { pmfBuf in
                collapsed.withUnsafeMutableBufferPointer { collapsedBuf in
                    guard let src = source.baseAddress, let dst = pmfBuf.baseAddress,
                          let col = collapsedBuf.baseAddress else { return }
                    for remainder in 0..<remStates {
                        let table = afterLoss.starts[remainder]
                        let summed = table.summedHits
                        guard !summed.isEmpty else { continue }

                        var minIdx = collapsedCount
                        var maxIdx = -1
                        var z = 0
                        while z < collapsedCount {
                            col[z] = 0
                            z &+= 1
                        }

                        var smallCount = 0
                        while smallCount < summed.count && summed[smallCount].netPulls <= maxEffCredit {
                            smallCount &+= 1
                        }

                        summed.withUnsafeBufferPointer { sumBuf in
                            guard let hits = sumBuf.baseAddress else { return }
                            for c in 0...base.maxCredit {
                                let effCredit = c &+ creditOffset
                                let srcRow = src + (c &* remStates &+ remainder) &* srcBStride
                                var b = 0
                                while b <= base.maxB {
                                    let mass = srcRow[b]
                                    if winRate > 0 && mass > 0 {
                                        dst[b] += winRate * mass
                                    }
                                    if mass > threshold {
                                        let loseMass = loseWeight * mass
                                        if smallCount > 0 {
                                            var i = 0
                                            while i < smallCount {
                                                let hit = hits[i]
                                                if hit.netPulls > effCredit { break }
                                                dst[b] += loseMass * hit.probability
                                                i &+= 1
                                            }
                                            while i < smallCount {
                                                let hit = hits[i]
                                                dst[b &- effCredit &+ hit.netPulls] += loseMass * hit.probability
                                                i &+= 1
                                            }
                                        }
                                        let sIdx = (b &- effCredit) &+ maxEffCredit
                                        col[sIdx] += loseMass
                                        if sIdx < minIdx { minIdx = sIdx }
                                        if sIdx > maxIdx { maxIdx = sIdx }
                                    }
                                    b &+= 1
                                }
                            }
                            if minIdx <= maxIdx {
                                Self.convolveBlocked(col: col, minIdx: minIdx, maxIdx: maxIdx, dstRow: dst,
                                                     hits: hits, count: sumBuf.count, maxEffCredit: maxEffCredit)
                            }
                        }
                    }
                }
            }
        }

        var total = 0.0
        for v in rawPMF { total += v }
        let scale = total > 0 ? 1.0 / total : 1.0
        var cdf = [Double](repeating: 0, count: targetMaxPulls + 1)
        var running = 0.0
        let foldEnd = min(startTapes, rawPMF.count - 1)
        var i = 0
        while i <= foldEnd {
            running += rawPMF[i] * scale
            i &+= 1
        }
        running = min(1, running)
        cdf[0] = running
        var n = 1
        while n <= targetMaxPulls {
            let idx = n &+ startTapes
            if idx < rawPMF.count {
                running = min(1, running + rawPMF[idx] * scale)
            }
            cdf[n] = running
            n &+= 1
        }
        if !cdf.isEmpty {
            cdf[targetMaxPulls] = 1
        }
        return cdf
    }

    @inline(__always)
    private static func load2(_ ptr: UnsafePointer<Double>) -> SIMD2<Double> {
        UnsafeRawPointer(ptr).loadUnaligned(as: SIMD2<Double>.self)
    }

    @inline(__always)
    private static func store2(_ ptr: UnsafeMutablePointer<Double>, _ value: SIMD2<Double>) {
        UnsafeMutableRawPointer(ptr).storeBytes(of: value, as: SIMD2<Double>.self)
    }

    /// 8-hit SIMD2-blocked 1D convolution avoiding per-hit store-to-load forwarding stalls on `dstRow`.
    @inline(__always)
    private static func convolveBlocked(col: UnsafePointer<Double>, minIdx: Int, maxIdx: Int,
                                        dstRow: UnsafeMutablePointer<Double>,
                                        hits: UnsafePointer<NetHit>, count: Int, maxEffCredit: Int) {
        var i = 0
        while i < count && hits[i].netPulls <= maxEffCredit { i &+= 1 }
        while i &+ 7 < count {
            let s0 = hits[i].netPulls &- maxEffCredit, s7 = hits[i &+ 7].netPulls &- maxEffCredit
            let dLo = minIdx &+ s7, dHi = maxIdx &+ s0
            guard dLo <= dHi else { break }
            let h = hits + i
            let shifts = (s0, h[1].netPulls &- maxEffCredit, h[2].netPulls &- maxEffCredit, h[3].netPulls &- maxEffCredit,
                          h[4].netPulls &- maxEffCredit, h[5].netPulls &- maxEffCredit, h[6].netPulls &- maxEffCredit, s7)
            let ps = (SIMD2<Double>(repeating: h[0].probability), SIMD2<Double>(repeating: h[1].probability),
                      SIMD2<Double>(repeating: h[2].probability), SIMD2<Double>(repeating: h[3].probability),
                      SIMD2<Double>(repeating: h[4].probability), SIMD2<Double>(repeating: h[5].probability),
                      SIMD2<Double>(repeating: h[6].probability), SIMD2<Double>(repeating: h[7].probability))

            var d = dLo
            while d <= dHi &- 3 {
                var a0 = load2(dstRow + d), a1 = load2(dstRow + (d &+ 2))
                a0 = a0.addingProduct(load2(col + (d &- shifts.0)), ps.0); a1 = a1.addingProduct(load2(col + (d &+ 2 &- shifts.0)), ps.0)
                a0 = a0.addingProduct(load2(col + (d &- shifts.1)), ps.1); a1 = a1.addingProduct(load2(col + (d &+ 2 &- shifts.1)), ps.1)
                a0 = a0.addingProduct(load2(col + (d &- shifts.2)), ps.2); a1 = a1.addingProduct(load2(col + (d &+ 2 &- shifts.2)), ps.2)
                a0 = a0.addingProduct(load2(col + (d &- shifts.3)), ps.3); a1 = a1.addingProduct(load2(col + (d &+ 2 &- shifts.3)), ps.3)
                a0 = a0.addingProduct(load2(col + (d &- shifts.4)), ps.4); a1 = a1.addingProduct(load2(col + (d &+ 2 &- shifts.4)), ps.4)
                a0 = a0.addingProduct(load2(col + (d &- shifts.5)), ps.5); a1 = a1.addingProduct(load2(col + (d &+ 2 &- shifts.5)), ps.5)
                a0 = a0.addingProduct(load2(col + (d &- shifts.6)), ps.6); a1 = a1.addingProduct(load2(col + (d &+ 2 &- shifts.6)), ps.6)
                a0 = a0.addingProduct(load2(col + (d &- shifts.7)), ps.7); a1 = a1.addingProduct(load2(col + (d &+ 2 &- shifts.7)), ps.7)
                store2(dstRow + d, a0); store2(dstRow + (d &+ 2), a1)
                d &+= 4
            }
            while d <= dHi &- 1 {
                var a = load2(dstRow + d)
                a = a.addingProduct(load2(col + (d &- shifts.0)), ps.0).addingProduct(load2(col + (d &- shifts.1)), ps.1)
                a = a.addingProduct(load2(col + (d &- shifts.2)), ps.2).addingProduct(load2(col + (d &- shifts.3)), ps.3)
                a = a.addingProduct(load2(col + (d &- shifts.4)), ps.4).addingProduct(load2(col + (d &- shifts.5)), ps.5)
                a = a.addingProduct(load2(col + (d &- shifts.6)), ps.6).addingProduct(load2(col + (d &- shifts.7)), ps.7)
                store2(dstRow + d, a)
                d &+= 2
            }
            if d <= dHi {
                dstRow[d] += col[d &- shifts.0] * h[0].probability + col[d &- shifts.1] * h[1].probability
                    + col[d &- shifts.2] * h[2].probability + col[d &- shifts.3] * h[3].probability
                    + col[d &- shifts.4] * h[4].probability + col[d &- shifts.5] * h[5].probability
                    + col[d &- shifts.6] * h[6].probability + col[d &- shifts.7] * h[7].probability
            }
            for k in 0..<8 {
                let shift = h[k].netPulls &- maxEffCredit, p = h[k].probability
                var s = minIdx
                let leftEnd = dLo &- shift
                while s < leftEnd { dstRow[s &+ shift] += col[s] * p; s &+= 1 }
                s = dHi &+ 1 &- shift
                while s <= maxIdx { dstRow[s &+ shift] += col[s] * p; s &+= 1 }
            }
            i &+= 8
        }
        while i < count {
            let hit = hits[i], p = hit.probability, pVec = SIMD2<Double>(repeating: p)
            let dstShifted = dstRow + (hit.netPulls &- maxEffCredit)
            var s = minIdx
            while s <= maxIdx &- 3 {
                store2(dstShifted + s, load2(dstShifted + s).addingProduct(load2(col + s), pVec))
                store2(dstShifted + (s &+ 2), load2(dstShifted + (s &+ 2)).addingProduct(load2(col + (s &+ 2)), pVec))
                s &+= 4
            }
            while s <= maxIdx &- 1 {
                store2(dstShifted + s, load2(dstShifted + s).addingProduct(load2(col + s), pVec))
                s &+= 2
            }
            if s <= maxIdx { dstShifted[s] += col[s] * p }
            i &+= 1
        }
    }

    private func blendShifted(weight: Double, primary: CashbackState, primaryCreditShift: Int,
                              secondary: CashbackState) -> CashbackState {
        let maxB = max(primary.maxB, secondary.maxB)
        let primaryMaxCredit = primary.maxCredit + primaryCreditShift
        let maxCredit = max(primaryMaxCredit, secondary.maxCredit)
        let remStates = Self.remStates
        let outBStride = maxB + 1
        var values = [Double](repeating: 0, count: (maxCredit + 1) * remStates * outBStride)
        let secondaryWeight = 1 - weight
        values.withUnsafeMutableBufferPointer { dstBuf in
            primary.values.withUnsafeBufferPointer { pBuf in
                secondary.values.withUnsafeBufferPointer { sBuf in
                    guard let dst = dstBuf.baseAddress, let p = pBuf.baseAddress, let s = sBuf.baseAddress else {
                        return
                    }
                    let pBStride = primary.bStride
                    let pRows = (primary.maxCredit &+ 1) &* remStates
                    let pRowShift = primaryCreditShift &* remStates
                    let pCopyCols = primary.maxB &+ 1
                    var row = 0
                    while row < pRows {
                        let srcRow = p + row &* pBStride
                        let dstRow = dst + (row &+ pRowShift) &* outBStride
                        var b = 0
                        while b < pCopyCols {
                            dstRow[b] = weight * srcRow[b]
                            b &+= 1
                        }
                        row &+= 1
                    }

                    let sBStride = secondary.bStride
                    let sRows = (secondary.maxCredit &+ 1) &* remStates
                    let sCopyCols = secondary.maxB &+ 1
                    var sRowIdx = 0
                    while sRowIdx < sRows {
                        let srcRow = s + sRowIdx &* sBStride
                        let dstRow = dst + sRowIdx &* outBStride
                        var b = 0
                        while b < sCopyCols {
                            dstRow[b] += secondaryWeight * srcRow[b]
                            b &+= 1
                        }
                        sRowIdx &+= 1
                    }
                }
            }
        }
        return CashbackState(maxB: maxB, maxCredit: maxCredit, bStride: outBStride, values: values)
    }

    private func collapseToCDF(state: CashbackState, startTapes: Int, targetMaxPulls: Int) -> [Double] {
        let length = max(targetMaxPulls, max(0, state.maxB - startTapes)) + 1
        var pmf = [Double](repeating: 0, count: length)
        let rows = (state.maxCredit + 1) * Self.remStates
        let bStride = state.bStride
        var total = 0.0
        state.values.withUnsafeBufferPointer { srcBuf in
            pmf.withUnsafeMutableBufferPointer { pmfBuf in
                guard let src = srcBuf.baseAddress, let dst = pmfBuf.baseAddress else { return }
                var row = 0
                while row < rows {
                    let rowPtr = src + row &* bStride
                    var b = 0
                    while b <= state.maxB {
                        let v = rowPtr[b]
                        if v > 0 {
                            let effectiveB = b > startTapes ? (b &- startTapes) : 0
                            dst[effectiveB] += v
                            total += v
                        }
                        b &+= 1
                    }
                    row &+= 1
                }
            }
        }
        let scale = total > 0 ? 1.0 / total : 1.0
        var cdf = [Double](repeating: 0, count: targetMaxPulls + 1)
        var running = 0.0
        var n = 0
        while n <= targetMaxPulls {
            running = min(1, running + pmf[n] * scale)
            cdf[n] = running
            n &+= 1
        }
        if !cdf.isEmpty {
            cdf[targetMaxPulls] = 1
        }
        return cdf
    }

    private func recordExhausted(from source: BudgetSoA, weight: Double, spentBaseOffset: Int, minK: Int,
                                 stopped: inout BudgetMoments, pmf: inout [Double], bins: inout [Double]) {
        var exhausted = BudgetMoments()
        for remainder in 0..<Self.remStates {
            let idx = remainder &* source.stride
            if source.mass[idx] > 0 {
                exhausted.add(source.moments(at: idx, spentOffset: spentBaseOffset), weight: weight)
            }
        }
        stopped.add(exhausted, weight: 1)
        addRefundComponent(exhausted, to: &pmf, minK: minK, bins: &bins)
    }

    private func recordBusts(from source: BudgetSoA, sBase: Int, lo: Int, hi: Int, maxPulls: Int,
                             table: CycleTable.FromRemainder, weight: Double, spentBaseOffset: Int, minK: Int,
                             stopped: inout BudgetMoments, pmf: inout [Double], bins: inout [Double]) {
        let bustLimit = min(hi, maxPulls)
        var br = lo
        while br <= bustLimit {
            let idx = sBase &+ br
            if source.mass[idx] > 1e-14, let bust = table.bustByRemaining[br] {
                var miss = BudgetMoments()
                miss.add(source.moments(at: idx, spentOffset: spentBaseOffset &- br),
                         weight: weight * bust.probability, refund: bust.mean,
                         spent: Double(br) + bust.mean, variance: bust.variance)
                stopped.add(miss, weight: 1)
                addRefundComponent(miss, to: &pmf, minK: minK, bins: &bins)
            }
            br &+= 1
        }
    }

    private func stepBudget(_ alive: BudgetSoA, cycle: CycleTable, awardedTapes: Int, nextCap: Int,
                            weight: Double, spentBaseOffset: Int, minK: Int, stopped: inout BudgetMoments,
                            pmf: inout [Double], bins: inout [Double]) -> BudgetSoA {
        recordExhausted(from: alive, weight: weight, spentBaseOffset: spentBaseOffset, minK: minK,
                        stopped: &stopped, pmf: &pmf, bins: &bins)
        let (ranges, maxActiveHi) = alive.activeRanges()
        let mayClamp = maxActiveHi + awardedTapes > nextCap
        var source = alive
        if mayClamp && !source.tracksSpent {
            source.materializeSpent(baseOffset: spentBaseOffset)
        }
        var next = BudgetSoA(cap: nextCap, tracksSpent: source.tracksSpent)
        var suffix = BudgetSuffixSums(enabled: mayClamp, stride: source.stride)

        for startRem in 0..<Self.remStates {
            let (lo, hi) = ranges[startRem]
            if lo > hi { continue }
            let sBase = startRem &* source.stride
            let table = cycle.starts[startRem]
            recordBusts(from: source, sBase: sBase, lo: lo, hi: hi, maxPulls: cycle.maxPulls, table: table,
                        weight: weight, spentBaseOffset: spentBaseOffset, minK: minK,
                        stopped: &stopped, pmf: &pmf, bins: &bins)
            if mayClamp { suffix.fill(from: source, sBase: sBase, lo: lo, hi: hi) }
            next.accumulate(from: source, sBase: sBase, table: table, lo: lo, hi: hi,
                            weight: weight, awardedTapes: awardedTapes, dstCap: nextCap,
                            suffix: mayClamp ? suffix : nil)
        }
        return next
    }

    /// Computes both the win and loss branches of a 50/50 cycle in one stride-1 pass over `alive × cycle.hits`.
    private func stepBudgetSplit(_ alive: BudgetSoA, cycle: CycleTable,
                                 winTapes: Int, winCap: Int, winWeight: Double,
                                 lossTapes: Int, lossCap: Int, lossWeight: Double,
                                 spentBaseOffset: Int, minK: Int, stopped: inout BudgetMoments, pmf: inout [Double],
                                 bins: inout [Double]) -> (win: BudgetSoA, mid: BudgetSoA) {
        let srcStride = alive.stride
        let tracksSpent = alive.tracksSpent
        recordExhausted(from: alive, weight: 1, spentBaseOffset: spentBaseOffset, minK: minK,
                        stopped: &stopped, pmf: &pmf, bins: &bins)
        let (ranges, maxActiveHi) = alive.activeRanges()

        // When `spent` moments are already materialized, any `rem0 >= max(winCap - winTapes, lossCap - lossTapes)`
        // clamps into the top slot of BOTH `win` and `mid`, so we can clamp `raw` via O(1) suffix sums.
        let rawCap = tracksSpent
            ? min(srcStride - 1, max(0, max(winCap - winTapes, lossCap - lossTapes)))
            : (srcStride - 1)
        let mayClampRaw = tracksSpent && maxActiveHi > rawCap
        var raw = BudgetSoA(cap: rawCap, tracksSpent: tracksSpent)
        var suffix = BudgetSuffixSums(enabled: mayClampRaw, stride: srcStride)

        for startRem in 0..<Self.remStates {
            let (lo, hi) = ranges[startRem]
            if lo > hi { continue }
            let sBase = startRem &* srcStride
            let table = cycle.starts[startRem]
            recordBusts(from: alive, sBase: sBase, lo: lo, hi: hi, maxPulls: cycle.maxPulls, table: table,
                        weight: 1, spentBaseOffset: spentBaseOffset, minK: minK,
                        stopped: &stopped, pmf: &pmf, bins: &bins)
            if mayClampRaw { suffix.fill(from: alive, sBase: sBase, lo: lo, hi: hi) }
            raw.accumulate(from: alive, sBase: sBase, table: table, lo: lo, hi: hi,
                           weight: 1, awardedTapes: 0, dstCap: rawCap,
                           suffix: mayClampRaw ? suffix : nil)
        }

        let maxRawRem = min(maxActiveHi, rawCap)
        let winTracksSpent = tracksSpent || (maxRawRem + winTapes > winCap)
        let midTracksSpent = tracksSpent || (maxRawRem + lossTapes > lossCap)
        var win = BudgetSoA(cap: winCap, tracksSpent: winTracksSpent)
        var mid = BudgetSoA(cap: lossCap, tracksSpent: midTracksSpent)
        let winRef = Double(winTapes), twoWinRef = 2 * winRef, winRefSq = winRef * winRef
        let lossRef = Double(lossTapes), twoLossRef = 2 * lossRef, lossRefSq = lossRef * lossRef
        for rem in 0..<Self.remStates {
            let rBase = rem &* raw.stride, wBase = rem &* win.stride, mBase = rem &* mid.stride
            var rem0 = 0
            while rem0 <= maxRawRem {
                let sIdx = rBase &+ rem0
                let m = raw.mass[sIdx]
                if m > 0 {
                    let r1v = raw.r1[sIdx], r2v = raw.r2[sIdx]
                    let s1v: Double, s2v: Double
                    if tracksSpent {
                        s1v = raw.s1[sIdx]; s2v = raw.s2[sIdx]
                    } else if winTracksSpent || midTracksSpent {
                        let c = Double(spentBaseOffset &- rem0)
                        s1v = c * m + r1v; s2v = c * c * m + 2 * c * r1v + r2v
                    } else {
                        s1v = 0; s2v = 0
                    }

                    let wIdx = wBase &+ min(winCap, rem0 &+ winTapes), wm = winWeight * m
                    win.mass[wIdx] += wm
                    win.r1[wIdx] += winWeight * r1v + wm * winRef
                    win.r2[wIdx] += winWeight * (r2v + twoWinRef * r1v) + wm * winRefSq
                    if winTracksSpent { win.s1[wIdx] += winWeight * s1v; win.s2[wIdx] += winWeight * s2v }

                    let mIdx = mBase &+ min(lossCap, rem0 &+ lossTapes), lm = lossWeight * m
                    mid.mass[mIdx] += lm
                    mid.r1[mIdx] += lossWeight * r1v + lm * lossRef
                    mid.r2[mIdx] += lossWeight * (r2v + twoLossRef * r1v) + lm * lossRefSq
                    if midTracksSpent { mid.s1[mIdx] += lossWeight * s1v; mid.s2[mIdx] += lossWeight * s2v }
                }
                rem0 &+= 1
            }
        }
        return (win, mid)
    }

    @inline(__always)
    private static func accum3(
        _ c: UnclampedCoeffs, d: Int,
        srcM: UnsafePointer<Double>, srcR1: UnsafePointer<Double>, srcR2: UnsafePointer<Double>,
        dm: inout SIMD2<Double>, dr1: inout SIMD2<Double>, dr2: inout SIMD2<Double>
    ) {
        let r = d &+ c.off
        let m = load2(srcM + r), r1 = load2(srcR1 + r), r2 = load2(srcR2 + r)
        dm = dm.addingProduct(c.wV, m)
        dr1 = dr1.addingProduct(c.wV, r1).addingProduct(c.wRVV, m)
        dr2 = dr2.addingProduct(c.wV, r2).addingProduct(c.w2RV, r1).addingProduct(c.wRefVarV, m)
    }

    @inline(__always)
    private static func stepUnclampedScalar(
        _ c: UnclampedCoeffs, dStart: Int, dEnd: Int,
        srcM: UnsafePointer<Double>, srcR1: UnsafePointer<Double>, srcR2: UnsafePointer<Double>,
        dstM: UnsafeMutablePointer<Double>, dstR1: UnsafeMutablePointer<Double>, dstR2: UnsafeMutablePointer<Double>
    ) {
        var d = dStart
        while d <= dEnd {
            let r = d &+ c.off, m = srcM[r], r1v = srcR1[r]
            dstM[d] += c.w * m
            dstR1[d] += c.w * r1v + c.wR * m
            dstR2[d] += c.w * srcR2[r] + c.w2R * r1v + c.wRV * m
            d &+= 1
        }
    }

    /// 4-hit SIMD2-blocked pass for unclamped budget DP (`!tracksSpent`).
    @inline(__always)
    private static func stepBudgetUnclampedBlocked(
        srcM: UnsafePointer<Double>, srcR1: UnsafePointer<Double>, srcR2: UnsafePointer<Double>,
        dstM: UnsafeMutablePointer<Double>, dstR1: UnsafeMutablePointer<Double>, dstR2: UnsafeMutablePointer<Double>,
        hits: UnsafePointer<BudgetHit>, hitCount: Int, lo: Int, hi: Int,
        weight: Double, awardedTapes: Int
    ) {
        var activeHits = 0
        while activeHits < hitCount && hits[activeHits].netPulls <= hi { activeHits &+= 1 }
        var i = 0
        while i &+ 3 < activeHits {
            let c0 = UnclampedCoeffs(hits[i], weight: weight, awardedTapes: awardedTapes)
            let c1 = UnclampedCoeffs(hits[i &+ 1], weight: weight, awardedTapes: awardedTapes)
            let c2 = UnclampedCoeffs(hits[i &+ 2], weight: weight, awardedTapes: awardedTapes)
            let c3 = UnclampedCoeffs(hits[i &+ 3], weight: weight, awardedTapes: awardedTapes)
            let dLo = max(lo &- c0.off, awardedTapes), dHi = hi &- c3.off
            guard dLo <= dHi else { break }

            var d = dLo
            while d <= dHi &- 1 {
                var dm = load2(dstM + d), dr1 = load2(dstR1 + d), dr2 = load2(dstR2 + d)
                accum3(c0, d: d, srcM: srcM, srcR1: srcR1, srcR2: srcR2, dm: &dm, dr1: &dr1, dr2: &dr2)
                accum3(c1, d: d, srcM: srcM, srcR1: srcR1, srcR2: srcR2, dm: &dm, dr1: &dr1, dr2: &dr2)
                accum3(c2, d: d, srcM: srcM, srcR1: srcR1, srcR2: srcR2, dm: &dm, dr1: &dr1, dr2: &dr2)
                accum3(c3, d: d, srcM: srcM, srcR1: srcR1, srcR2: srcR2, dm: &dm, dr1: &dr1, dr2: &dr2)
                store2(dstM + d, dm); store2(dstR1 + d, dr1); store2(dstR2 + d, dr2)
                d &+= 2
            }
            if d <= dHi {
                stepUnclampedScalar(c0, dStart: d, dEnd: d, srcM: srcM, srcR1: srcR1, srcR2: srcR2, dstM: dstM, dstR1: dstR1, dstR2: dstR2)
                stepUnclampedScalar(c1, dStart: d, dEnd: d, srcM: srcM, srcR1: srcR1, srcR2: srcR2, dstM: dstM, dstR1: dstR1, dstR2: dstR2)
                stepUnclampedScalar(c2, dStart: d, dEnd: d, srcM: srcM, srcR1: srcR1, srcR2: srcR2, dstM: dstM, dstR1: dstR1, dstR2: dstR2)
                stepUnclampedScalar(c3, dStart: d, dEnd: d, srcM: srcM, srcR1: srcR1, srcR2: srcR2, dstM: dstM, dstR1: dstR1, dstR2: dstR2)
            }
            // Right fringes (c0..c2) and left fringes (c1..c3)
            stepUnclampedScalar(c0, dStart: dHi &+ 1, dEnd: hi &- c0.off, srcM: srcM, srcR1: srcR1, srcR2: srcR2, dstM: dstM, dstR1: dstR1, dstR2: dstR2)
            stepUnclampedScalar(c1, dStart: dHi &+ 1, dEnd: hi &- c1.off, srcM: srcM, srcR1: srcR1, srcR2: srcR2, dstM: dstM, dstR1: dstR1, dstR2: dstR2)
            stepUnclampedScalar(c2, dStart: dHi &+ 1, dEnd: hi &- c2.off, srcM: srcM, srcR1: srcR1, srcR2: srcR2, dstM: dstM, dstR1: dstR1, dstR2: dstR2)
            stepUnclampedScalar(c1, dStart: max(lo &- c1.off, awardedTapes), dEnd: dLo &- 1, srcM: srcM, srcR1: srcR1, srcR2: srcR2, dstM: dstM, dstR1: dstR1, dstR2: dstR2)
            stepUnclampedScalar(c2, dStart: max(lo &- c2.off, awardedTapes), dEnd: dLo &- 1, srcM: srcM, srcR1: srcR1, srcR2: srcR2, dstM: dstM, dstR1: dstR1, dstR2: dstR2)
            stepUnclampedScalar(c3, dStart: max(lo &- c3.off, awardedTapes), dEnd: dLo &- 1, srcM: srcM, srcR1: srcR1, srcR2: srcR2, dstM: dstM, dstR1: dstR1, dstR2: dstR2)
            i &+= 4
        }
        while i < activeHits {
            let c = UnclampedCoeffs(hits[i], weight: weight, awardedTapes: awardedTapes)
            let dEnd = hi &- c.off
            var d = max(lo &- c.off, awardedTapes)
            while d <= dEnd &- 1 {
                var dm = load2(dstM + d), dr1 = load2(dstR1 + d), dr2 = load2(dstR2 + d)
                accum3(c, d: d, srcM: srcM, srcR1: srcR1, srcR2: srcR2, dm: &dm, dr1: &dr1, dr2: &dr2)
                store2(dstM + d, dm); store2(dstR1 + d, dr1); store2(dstR2 + d, dr2)
                d &+= 2
            }
            if d <= dEnd {
                stepUnclampedScalar(c, dStart: d, dEnd: d, srcM: srcM, srcR1: srcR1, srcR2: srcR2, dstM: dstM, dstR1: dstR1, dstR2: dstR2)
            }
            i &+= 1
        }
    }

    @inline(__always)
    private static func accum5(
        _ c: SpentCoeffs, d: Int,
        srcM: UnsafePointer<Double>, srcR1: UnsafePointer<Double>, srcR2: UnsafePointer<Double>,
        srcS1: UnsafePointer<Double>, srcS2: UnsafePointer<Double>,
        dm: inout SIMD2<Double>, dr1: inout SIMD2<Double>, dr2: inout SIMD2<Double>,
        ds1: inout SIMD2<Double>, ds2: inout SIMD2<Double>
    ) {
        let r = d &+ c.off
        let m = load2(srcM + r), r1 = load2(srcR1 + r), r2 = load2(srcR2 + r)
        let s1 = load2(srcS1 + r), s2 = load2(srcS2 + r)
        dm = dm.addingProduct(c.wV, m)
        dr1 = dr1.addingProduct(c.wV, r1).addingProduct(c.wRVV, m)
        dr2 = dr2.addingProduct(c.wV, r2).addingProduct(c.w2RV, r1).addingProduct(c.wRefVarV, m)
        ds1 = ds1.addingProduct(c.wV, s1).addingProduct(c.wSVV, m)
        ds2 = ds2.addingProduct(c.wV, s2).addingProduct(c.w2SV, s1).addingProduct(c.wSpVarV, m)
    }

    @inline(__always)
    private static func addClamped5(
        _ c: SpentCoeffs, lo: Int, hi: Int, dstCap: Int,
        sufM: UnsafePointer<Double>, sufR1: UnsafePointer<Double>, sufR2: UnsafePointer<Double>,
        sufS1: UnsafePointer<Double>, sufS2: UnsafePointer<Double>,
        dstM: UnsafeMutablePointer<Double>, dstR1: UnsafeMutablePointer<Double>, dstR2: UnsafeMutablePointer<Double>,
        dstS1: UnsafeMutablePointer<Double>, dstS2: UnsafeMutablePointer<Double>
    ) {
        let cStart = max(max(lo, c.netPulls), dstCap &+ c.off)
        guard cStart <= hi else { return }
        let cM = sufM[cStart], cR1 = sufR1[cStart], cR2 = sufR2[cStart], cS1 = sufS1[cStart], cS2 = sufS2[cStart]
        dstM[dstCap] += c.w * cM
        dstR1[dstCap] += c.w * cR1 + c.wR * cM
        dstR2[dstCap] += c.w * cR2 + c.w2R * cR1 + c.wRV * cM
        dstS1[dstCap] += c.w * cS1 + c.wS * cM
        dstS2[dstCap] += c.w * cS2 + c.w2S * cS1 + c.wSV * cM
    }

    @inline(__always)
    private static func stepSpentScalar(
        _ c: SpentCoeffs, dStart: Int, dEnd: Int,
        srcM: UnsafePointer<Double>, srcR1: UnsafePointer<Double>, srcR2: UnsafePointer<Double>,
        srcS1: UnsafePointer<Double>, srcS2: UnsafePointer<Double>,
        dstM: UnsafeMutablePointer<Double>, dstR1: UnsafeMutablePointer<Double>, dstR2: UnsafeMutablePointer<Double>,
        dstS1: UnsafeMutablePointer<Double>, dstS2: UnsafeMutablePointer<Double>
    ) {
        var d = dStart
        while d <= dEnd {
            let r = d &+ c.off, m = srcM[r], r1v = srcR1[r], s1v = srcS1[r]
            dstM[d] += c.w * m
            dstR1[d] += c.w * r1v + c.wR * m
            dstR2[d] += c.w * srcR2[r] + c.w2R * r1v + c.wRV * m
            dstS1[d] += c.w * s1v + c.wS * m
            dstS2[d] += c.w * srcS2[r] + c.w2S * s1v + c.wSV * m
            d &+= 1
        }
    }

    /// 2-hit SIMD2-blocked pass with O(1) suffix-sum clamping for budget DP (`tracksSpent`).
    @inline(__always)
    private static func stepBudgetSpentBlocked(
        srcM: UnsafePointer<Double>, srcR1: UnsafePointer<Double>, srcR2: UnsafePointer<Double>,
        srcS1: UnsafePointer<Double>, srcS2: UnsafePointer<Double>,
        dstM: UnsafeMutablePointer<Double>, dstR1: UnsafeMutablePointer<Double>, dstR2: UnsafeMutablePointer<Double>,
        dstS1: UnsafeMutablePointer<Double>, dstS2: UnsafeMutablePointer<Double>,
        sufM: UnsafePointer<Double>?, sufR1: UnsafePointer<Double>?, sufR2: UnsafePointer<Double>?,
        sufS1: UnsafePointer<Double>?, sufS2: UnsafePointer<Double>?,
        hits: UnsafePointer<BudgetHit>, hitCount: Int, lo: Int, hi: Int,
        weight: Double, awardedTapes: Int, dstCap: Int
    ) {
        var activeHits = 0
        while activeHits < hitCount && hits[activeHits].netPulls <= hi { activeHits &+= 1 }
        let unclampedCap = sufM != nil ? (dstCap &- 1) : dstCap
        var i = 0
        while i &+ 1 < activeHits {
            let c0 = SpentCoeffs(hits[i], weight: weight, awardedTapes: awardedTapes)
            let c1 = SpentCoeffs(hits[i &+ 1], weight: weight, awardedTapes: awardedTapes)
            if let sufM, let sufR1, let sufR2, let sufS1, let sufS2 {
                addClamped5(c0, lo: lo, hi: hi, dstCap: dstCap, sufM: sufM, sufR1: sufR1, sufR2: sufR2, sufS1: sufS1, sufS2: sufS2,
                            dstM: dstM, dstR1: dstR1, dstR2: dstR2, dstS1: dstS1, dstS2: dstS2)
                addClamped5(c1, lo: lo, hi: hi, dstCap: dstCap, sufM: sufM, sufR1: sufR1, sufR2: sufR2, sufS1: sufS1, sufS2: sufS2,
                            dstM: dstM, dstR1: dstR1, dstR2: dstR2, dstS1: dstS1, dstS2: dstS2)
            }
            let dMin0 = max(lo &- c0.off, awardedTapes), dMax0 = min(hi &- c0.off, unclampedCap)
            let dMin1 = max(lo &- c1.off, awardedTapes), dMax1 = min(hi &- c1.off, unclampedCap)
            if dMin0 <= dMax1 {
                var d = dMin0
                while d <= dMax1 &- 1 {
                    var dm = load2(dstM + d), dr1 = load2(dstR1 + d), dr2 = load2(dstR2 + d)
                    var ds1 = load2(dstS1 + d), ds2 = load2(dstS2 + d)
                    accum5(c0, d: d, srcM: srcM, srcR1: srcR1, srcR2: srcR2, srcS1: srcS1, srcS2: srcS2,
                           dm: &dm, dr1: &dr1, dr2: &dr2, ds1: &ds1, ds2: &ds2)
                    accum5(c1, d: d, srcM: srcM, srcR1: srcR1, srcR2: srcR2, srcS1: srcS1, srcS2: srcS2,
                           dm: &dm, dr1: &dr1, dr2: &dr2, ds1: &ds1, ds2: &ds2)
                    store2(dstM + d, dm); store2(dstR1 + d, dr1); store2(dstR2 + d, dr2)
                    store2(dstS1 + d, ds1); store2(dstS2 + d, ds2)
                    d &+= 2
                }
                if d <= dMax1 {
                    stepSpentScalar(c0, dStart: d, dEnd: d, srcM: srcM, srcR1: srcR1, srcR2: srcR2, srcS1: srcS1, srcS2: srcS2,
                                    dstM: dstM, dstR1: dstR1, dstR2: dstR2, dstS1: dstS1, dstS2: dstS2)
                    stepSpentScalar(c1, dStart: d, dEnd: d, srcM: srcM, srcR1: srcR1, srcR2: srcR2, srcS1: srcS1, srcS2: srcS2,
                                    dstM: dstM, dstR1: dstR1, dstR2: dstR2, dstS1: dstS1, dstS2: dstS2)
                }
                stepSpentScalar(c0, dStart: dMax1 &+ 1, dEnd: dMax0, srcM: srcM, srcR1: srcR1, srcR2: srcR2, srcS1: srcS1, srcS2: srcS2,
                                dstM: dstM, dstR1: dstR1, dstR2: dstR2, dstS1: dstS1, dstS2: dstS2)
                stepSpentScalar(c1, dStart: dMin1, dEnd: dMin0 &- 1, srcM: srcM, srcR1: srcR1, srcR2: srcR2, srcS1: srcS1, srcS2: srcS2,
                                dstM: dstM, dstR1: dstR1, dstR2: dstR2, dstS1: dstS1, dstS2: dstS2)
            } else {
                stepSpentScalar(c0, dStart: dMin0, dEnd: dMax0, srcM: srcM, srcR1: srcR1, srcR2: srcR2, srcS1: srcS1, srcS2: srcS2,
                                dstM: dstM, dstR1: dstR1, dstR2: dstR2, dstS1: dstS1, dstS2: dstS2)
                stepSpentScalar(c1, dStart: dMin1, dEnd: dMax1, srcM: srcM, srcR1: srcR1, srcR2: srcR2, srcS1: srcS1, srcS2: srcS2,
                                dstM: dstM, dstR1: dstR1, dstR2: dstR2, dstS1: dstS1, dstS2: dstS2)
            }
            i &+= 2
        }
        if i < activeHits {
            let c = SpentCoeffs(hits[i], weight: weight, awardedTapes: awardedTapes)
            stepSpentScalar(c, dStart: max(lo &- c.off, awardedTapes), dEnd: min(hi &- c.off, unclampedCap),
                            srcM: srcM, srcR1: srcR1, srcR2: srcR2, srcS1: srcS1, srcS2: srcS2,
                            dstM: dstM, dstR1: dstR1, dstR2: dstR2, dstS1: dstS1, dstS2: dstS2)
            if let sufM, let sufR1, let sufR2, let sufS1, let sufS2 {
                addClamped5(c, lo: lo, hi: hi, dstCap: dstCap, sufM: sufM, sufR1: sufR1, sufR2: sufR2, sufS1: sufS1, sufS2: sufS2,
                            dstM: dstM, dstR1: dstR1, dstR2: dstR2, dstS1: dstS1, dstS2: dstS2)
            }
        }
    }

    private func addRefundComponent(_ moments: BudgetMoments, to pmf: inout [Double], minK: Int, bins: inout [Double]) {
        guard moments.mass >= Self.refundComponentThreshold else { return }
        let mean = moments.refundFirst / moments.mass
        let variance = max(0, moments.refundSecond / moments.mass - mean * mean)
        addDiscreteNormal(to: &pmf, weight: moments.mass, mean: mean, variance: variance, minK: minK, bins: &bins)
    }

    private func addDiscreteNormal(to pmf: inout [Double], weight: Double, mean: Double, variance: Double,
                                   minK: Int, bins: inout [Double]) {
        guard weight >= Self.refundComponentThreshold else { return }
        if variance < 1e-6 {
            let k = max(minK, Int(mean.rounded()))
            if pmf.count <= k {
                pmf.append(contentsOf: repeatElement(0, count: k - pmf.count + 1))
            }
            pmf[k] += weight
            return
        }
        let sd = sqrt(variance)
        let lo = max(minK, Int(floor(mean - 5 * sd)))
        let hi = max(lo, Int(ceil(mean + 5 * sd)))
        if pmf.count <= hi {
            pmf.append(contentsOf: repeatElement(0, count: hi - pmf.count + 1))
        }
        let binCount = hi &- lo &+ 1
        if bins.count < binCount {
            bins = [Double](repeating: 0, count: binCount)
        }
        bins.withUnsafeMutableBufferPointer { binsBuf in
            guard let bPtr = binsBuf.baseAddress else { return }
            var total = 0.0
            if sd >= 1.5 && (lo > minK || binCount > 1) {
                // Simpson's rule at half-integer step h = 0.5 / sd uses 3 exp() calls (plus 1 erf() if clamped at minK)
                // instead of ~50 erf() calls while matching exact normal bin integrals to < 1e-4.
                let invSD = 1.0 / sd
                let h = 0.5 * invSD
                var offset = 0
                let z0: Double
                if lo == minK {
                    let p0 = 6.0 * sqrt(2.0 * .pi) * sd * 0.5
                        * (1.0 + erf((Double(lo) + 0.5 - mean) / (sqrt(2.0) * sd)))
                    bPtr[0] = p0
                    total = p0
                    offset = 1
                    z0 = (Double(lo) + 0.5 - mean) * invSD
                } else {
                    z0 = (Double(lo) - 0.5 - mean) * invSD
                }
                var f = exp(-0.5 * z0 * z0)
                var ratio = exp(-z0 * h - 0.5 * h * h)
                let step = exp(-h * h)
                while offset < binCount {
                    let fLeft = f
                    f *= ratio; ratio *= step
                    let fMid = f
                    f *= ratio; ratio *= step
                    let fRight = f
                    let pk = fLeft + 4.0 * fMid + fRight
                    bPtr[offset] = pk
                    total += pk
                    offset &+= 1
                }
            } else {
                let invSqrt2SD = 1.0 / (sqrt(2.0) * sd)
                var prevCDF = lo == minK ? 0.0 : 0.5 * (1.0 + erf((Double(lo) - 0.5 - mean) * invSqrt2SD))
                var k = lo
                while k <= hi {
                    let nextCDF = k == hi ? 1.0 : 0.5 * (1.0 + erf((Double(k) + 0.5 - mean) * invSqrt2SD))
                    let pk = max(0, nextCDF - prevCDF)
                    bPtr[k &- lo] = pk
                    total += pk
                    prevCDF = nextCDF
                    k &+= 1
                }
            }
            guard total > 0 else { return }
            let scale = weight / total
            pmf.withUnsafeMutableBufferPointer { pmfBuf in
                guard let pPtr = pmfBuf.baseAddress else { return }
                var offset = 0
                while offset < binCount {
                    pPtr[lo &+ offset] += bPtr[offset] * scale
                    offset &+= 1
                }
            }
        }
    }
}
