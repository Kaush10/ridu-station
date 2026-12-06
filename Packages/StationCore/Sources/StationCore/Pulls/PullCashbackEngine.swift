import Foundation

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

    public static func model(for channel: SignalChannel) -> ChannelCashbackModel {
        switch channel {
        case .exclusive, .stable: .exclusive
        case .wEngine, .bangboo: .wEngine
        }
    }
}

public enum ResidualSignalPayout {
    public static let perTape = PullWallet.residualSignalPerPull
    public static let aRankNonM6 = 8
    public static let aRankM6 = 20
    public static let sRankFirstAgent = 0
    public static let sRankNonM6 = 40
    public static let sRankM6 = 100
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
        for (pulls, value) in cumulative.enumerated() where value >= confidence - PullDistribution.tolerance {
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
    private static let lossTapes = ResidualSignalPayout.sRankNonM6 / ResidualSignalPayout.perTape
    private static let pruneThreshold = 1e-10
    private static let cyclePruneThreshold = 1e-11
    private static let refundComponentThreshold = 1e-6

    private struct CycleKey: Hashable {
        let channel: SignalChannel
        let startPity: Int
        let initialRemainder: Int?
    }

    private struct MomentEntry {
        let netPulls: Int
        let probability: Double
        let mean: Double
        let variance: Double
    }

    private struct CycleTable {
        let maxPulls: Int
        let hits: [MomentEntry]
        let bustByRemaining: [MomentEntry?]
    }

    private struct GoalCycles {
        let first: CycleTable
        let afterLoss: CycleTable?
        let winRate: Double
        let winTapes: Int
    }

    private struct CashbackState {
        let maxB: Int
        let maxCredit: Int
        let values: [Double]
    }

    let probabilityEngine: GachaProbabilityEngine
    let cashbackProfile: PullCashbackProfile

    func solve(goals: [PullGoal], pity: [SignalChannel: GachaPity], budget: Int, startingResidualSignal: Int,
               rawHardCaps: [Int]) -> (cashbackCDFs: [[Double]], refundDistribution: RefundDistribution) {
        let startTapes = startingResidualSignal / ResidualSignalPayout.perTape
        let startRem = (startingResidualSignal % ResidualSignalPayout.perTape) / 4

        guard !goals.isEmpty else {
            return ([], .pointMass(at: startTapes, budget: budget))
        }

        let uniformRemDist = [Double](repeating: 1.0 / Double(Self.remStates), count: Self.remStates)
        var cycleCache: [CycleKey: CycleTable] = [:]
        func table(for channel: SignalChannel, startPity: Int, initialRemainder: Int?) -> CycleTable {
            let key = CycleKey(channel: channel, startPity: startPity, initialRemainder: initialRemainder)
            if let cached = cycleCache[key] { return cached }
            var remDist = uniformRemDist
            if let initialRemainder {
                remDist = [Double](repeating: 0, count: Self.remStates)
                remDist[initialRemainder] = 1
            }
            let computed = computeCycleTable(channel: channel, startPity: startPity, initialRemDist: remDist)
            cycleCache[key] = computed
            return computed
        }

        var currentPity = pity
        var knownRemainder: Int? = startRem
        let cycles = goals.enumerated().map { index, goal in
            let channel = goal.channel
            let channelPity = currentPity[channel] ?? .fresh
            let model = probabilityEngine.model(for: channel)
            let winRate = channelPity.guaranteed ? 1 : model.featuredRate
            let winTapes = index == goals.count - 1 ? 0 : goal.featuredResidualSignal / ResidualSignalPayout.perTape
            let first = table(for: channel, startPity: channelPity.pulls, initialRemainder: knownRemainder)
            if model.rate(atPull: channelPity.pulls + 1) < 1 { knownRemainder = nil }
            let afterLoss = winRate < 1 ? table(for: channel, startPity: 0, initialRemainder: knownRemainder) : nil
            if afterLoss != nil, model.rate(atPull: 1) < 1 { knownRemainder = nil }
            currentPity[channel] = .fresh
            return GoalCycles(first: first, afterLoss: afterLoss, winRate: winRate, winTapes: winTapes)
        }

        let cashbackCDFs = solveCashbackCDFs(cycles: cycles, startTapes: startTapes, rawHardCaps: rawHardCaps)
        let refundDistribution = solveRefundDistribution(cycles: cycles, budget: budget, startTapes: startTapes)
        return (cashbackCDFs, refundDistribution)
    }

    private func solveCashbackCDFs(cycles: [GoalCycles], startTapes: Int, rawHardCaps: [Int]) -> [[Double]] {
        let creditStates = 2 + cycles.reduce(0) { count, cycle in
            count + max(0, cycle.winTapes - 1) + (cycle.afterLoss == nil ? 0 : max(0, Self.lossTapes - 1))
        }
        var initialValues = [Double](repeating: 0, count: creditStates)
        initialValues[0] = 1
        var state = CashbackState(maxB: 0, maxCredit: 0, values: initialValues)
        var cdfs: [[Double]] = []
        cdfs.reserveCapacity(cycles.count)

        for (index, cycle) in cycles.enumerated() {
            let win = convolve(state: state, with: cycle.first, awardedTapes: cycle.winTapes, creditStates: creditStates)
            if let afterLoss = cycle.afterLoss {
                let lost = convolve(state: state, with: cycle.first, awardedTapes: Self.lossTapes, creditStates: creditStates)
                let guaranteed = convolve(state: lost, with: afterLoss, awardedTapes: cycle.winTapes, creditStates: creditStates)
                state = blend(weight: cycle.winRate, primary: win, secondary: guaranteed, creditStates: creditStates)
            } else {
                state = win
            }
            cdfs.append(collapseToCDF(state: state, startTapes: startTapes, targetMaxPulls: rawHardCaps[index],
                                      creditStates: creditStates))
        }
        return cdfs
    }

    private func solveRefundDistribution(cycles: [GoalCycles], budget: Int, startTapes: Int) -> RefundDistribution {
        guard budget > 0 || startTapes > 0 else {
            return .pointMass(at: 0, budget: budget)
        }

        var remainingCaps = [Int](repeating: 0, count: cycles.count + 1)
        for index in cycles.indices.reversed() {
            let cycle = cycles[index]
            remainingCaps[index] = remainingCaps[index + 1] + cycle.first.maxPulls + (cycle.afterLoss?.maxPulls ?? 0)
        }

        let cap = remainingCaps[0]
        let initialCap = min(budget, cap) + min(startTapes, max(0, cap - budget))
        var aliveMass = [Double](repeating: 0, count: initialCap + 1)
        var aliveM1 = [Double](repeating: 0, count: initialCap + 1)
        var aliveM2 = [Double](repeating: 0, count: initialCap + 1)
        aliveMass[initialCap] = 1
        aliveM1[initialCap] = Double(startTapes)
        aliveM2[initialCap] = Double(startTapes) * Double(startTapes)

        var pmf: [Double] = []
        var exactExpectedSum = 0.0
        var exactMassSum = 0.0
        for (index, cycle) in cycles.enumerated() {
            let nextCap = remainingCaps[index + 1]
            if let afterLoss = cycle.afterLoss {
                let (winMass, winM1, winM2) = stepRefundMoments(
                    mass: aliveMass, m1: aliveM1, m2: aliveM2, cycle: cycle.first, awardedTapes: cycle.winTapes,
                    nextCap: nextCap, weightScale: cycle.winRate, minK: startTapes, pmf: &pmf,
                    expectedSum: &exactExpectedSum, massSum: &exactMassSum
                )
                let midCap = nextCap + afterLoss.maxPulls
                let (midMass, midM1, midM2) = stepRefundMoments(
                    mass: aliveMass, m1: aliveM1, m2: aliveM2, cycle: cycle.first, awardedTapes: Self.lossTapes,
                    nextCap: midCap, weightScale: 1 - cycle.winRate, minK: startTapes, pmf: &pmf,
                    expectedSum: &exactExpectedSum, massSum: &exactMassSum
                )
                let (loseMass, loseM1, loseM2) = stepRefundMoments(
                    mass: midMass, m1: midM1, m2: midM2, cycle: afterLoss, awardedTapes: cycle.winTapes,
                    nextCap: nextCap, weightScale: 1 - cycle.winRate, minK: startTapes, pmf: &pmf,
                    expectedSum: &exactExpectedSum, massSum: &exactMassSum
                )
                var mergedMass = [Double](repeating: 0, count: nextCap + 1)
                var mergedM1 = [Double](repeating: 0, count: nextCap + 1)
                var mergedM2 = [Double](repeating: 0, count: nextCap + 1)
                let loseWeight = 1 - cycle.winRate
                var l = 0
                while l <= nextCap {
                    mergedMass[l] = cycle.winRate * winMass[l] + loseWeight * loseMass[l]
                    mergedM1[l] = cycle.winRate * winM1[l] + loseWeight * loseM1[l]
                    mergedM2[l] = cycle.winRate * winM2[l] + loseWeight * loseM2[l]
                    l &+= 1
                }
                aliveMass = mergedMass
                aliveM1 = mergedM1
                aliveM2 = mergedM2
            } else {
                (aliveMass, aliveM1, aliveM2) = stepRefundMoments(
                    mass: aliveMass, m1: aliveM1, m2: aliveM2, cycle: cycle.first, awardedTapes: cycle.winTapes,
                    nextCap: nextCap, weightScale: 1, minK: startTapes, pmf: &pmf, expectedSum: &exactExpectedSum,
                    massSum: &exactMassSum
                )
            }
        }

        var l = 0
        while l < aliveMass.count {
            let p = aliveMass[l]
            if p > 1e-12 {
                let mean = aliveM1[l] / p
                let variance = max(0, aliveM2[l] / p - mean * mean)
                exactExpectedSum += p * mean
                exactMassSum += p
                if p >= Self.refundComponentThreshold {
                    addDiscreteNormal(to: &pmf, weight: p, mean: mean, variance: variance, minK: startTapes)
                }
            }
            l &+= 1
        }

        let totalMass = pmf.reduce(0, +)
        guard totalMass > 0, exactMassSum > 0 else {
            return .pointMass(at: startTapes, budget: budget)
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

        let expected = exactExpectedSum / exactMassSum
        return RefundDistribution(probabilities: pmf, cumulative: cumulative, expectedRefundedPulls: expected,
                                  medianRefundedPulls: median, effectiveBudget: Double(budget) + expected)
    }

    private func computeCycleTable(channel: SignalChannel, startPity: Int, initialRemDist: [Double]) -> CycleTable {
        let pityModel = probabilityEngine.model(for: channel)
        let cashbackModel = ChannelCashbackModel.model(for: channel)
        let maxPulls = pityModel.hardPity - startPity
        let aHardPity = cashbackModel.aRankHardPity
        let aLast = aHardPity - 1
        let aBaseRate = cashbackModel.aRankBaseRate
        let pM6GivenA = cashbackModel.aRankAgentShare * cashbackProfile.m6ARankShare
        let pNonM6GivenA = 1 - pM6GivenA

        let nbStride = Self.remStates * aHardPity
        let dpCount = (maxPulls + 1) * nbStride
        var dp = [Double](repeating: 0, count: dpCount)
        var nextDP = [Double](repeating: 0, count: dpCount)
        var remInit = 0
        while remInit < Self.remStates {
            dp[remInit &* aHardPity] = initialRemDist[remInit]
            remInit &+= 1
        }

        var hitP = [Double](repeating: 0, count: maxPulls + 1)
        var hitM1 = [Double](repeating: 0, count: maxPulls + 1)
        var hitM2 = [Double](repeating: 0, count: maxPulls + 1)
        var bustP = [Double](repeating: 0, count: maxPulls + 1)
        var bustM1 = [Double](repeating: 0, count: maxPulls + 1)
        var bustM2 = [Double](repeating: 0, count: maxPulls + 1)

        var minNB = 0
        var maxNB = 0
        let threshold = Self.cyclePruneThreshold

        var step = 1
        while step <= maxPulls {
            let ps = pityModel.rate(atPull: startPity + step)
            let notS = 1 - ps
            let paBase = min(notS, aBaseRate)
            let pbBase = notS - paBase
            let clearStart = minNB &* nbStride
            let clearEnd = min(dpCount, (maxNB &+ 2) &* nbStride)

            var nextMinNB = maxPulls
            var nextMaxNB = 0

            dp.withUnsafeBufferPointer { curBuf in
                nextDP.withUnsafeMutableBufferPointer { nxtBuf in
                    hitP.withUnsafeMutableBufferPointer { hitPBuf in
                        hitM1.withUnsafeMutableBufferPointer { hitM1Buf in
                            hitM2.withUnsafeMutableBufferPointer { hitM2Buf in
                                bustP.withUnsafeMutableBufferPointer { bustPBuf in
                                    bustM1.withUnsafeMutableBufferPointer { bustM1Buf in
                                        bustM2.withUnsafeMutableBufferPointer { bustM2Buf in
                                            guard let cur = curBuf.baseAddress, let nxt = nxtBuf.baseAddress,
                                                  let hp = hitPBuf.baseAddress, let hm1 = hitM1Buf.baseAddress,
                                                  let hm2 = hitM2Buf.baseAddress, let bp = bustPBuf.baseAddress,
                                                  let bm1 = bustM1Buf.baseAddress, let bm2 = bustM2Buf.baseAddress
                                            else { return }

                                            var ci = clearStart
                                            while ci < clearEnd {
                                                nxt[ci] = 0
                                                ci &+= 1
                                            }

                                            var nb = minNB
                                            while nb <= maxNB {
                                                let k = Double((step &- 1) &- nb)
                                                let k2 = k * k
                                                let baseNB = nb &* nbStride
                                                let nextBaseNB = baseNB &+ nbStride
                                                var sTotal = 0.0
                                                var bustMass = 0.0
                                                var touchedStay = false
                                                var touchedAdvance = false

                                                var rem = 0
                                                let apLimit = step < aLast ? step : aLast
                                                while rem < Self.remStates {
                                                    let baseR = baseNB &+ rem &* aHardPity
                                                    let nextBaseR = nextBaseNB &+ rem &* aHardPity

                                                    var sum0toLast = 0.0
                                                    var ap = 0
                                                    while ap < apLimit {
                                                        let p = cur[baseR &+ ap]
                                                        if p > threshold {
                                                            sum0toLast += p
                                                            if pbBase > 0 {
                                                                nxt[nextBaseR &+ ap &+ 1] += p * pbBase
                                                            }
                                                        }
                                                        ap &+= 1
                                                    }
                                                    let pLast = step >= aHardPity ? cur[baseR &+ aLast] : 0
                                                    let activeLast = pLast > threshold ? pLast : 0
                                                    let totalRem = sum0toLast + activeLast
                                                    if totalRem > 0 {
                                                        sTotal += totalRem * ps
                                                        if notS > 0 {
                                                            if sum0toLast > 0 && pbBase > 0 {
                                                                bustMass += sum0toLast * pbBase
                                                                touchedAdvance = true
                                                            }
                                                            let aMass = sum0toLast * paBase + activeLast * notS
                                                            if aMass > 0 {
                                                                let nonM6Mass = aMass * pNonM6GivenA
                                                                let newRem = rem &+ 2
                                                                if newRem >= Self.remStates {
                                                                    nxt[baseNB &+ (newRem &- Self.remStates) &* aHardPity] += nonM6Mass
                                                                    touchedStay = true
                                                                } else {
                                                                    nxt[nextBaseNB &+ newRem &* aHardPity] += nonM6Mass
                                                                    bustMass += nonM6Mass
                                                                    touchedAdvance = true
                                                                }
                                                                if pM6GivenA > 0 {
                                                                    nxt[baseNB &+ rem &* aHardPity] += aMass * pM6GivenA
                                                                    touchedStay = true
                                                                }
                                                            }
                                                        }
                                                    }
                                                    rem &+= 1
                                                }

                                                let targetNB = nb &+ 1
                                                if sTotal > 0 {
                                                    hp[targetNB] += sTotal
                                                    hm1[targetNB] += sTotal * k
                                                    hm2[targetNB] += sTotal * k2
                                                }
                                                if bustMass > 0 {
                                                    bp[targetNB] += bustMass
                                                    bm1[targetNB] += bustMass * k
                                                    bm2[targetNB] += bustMass * k2
                                                }
                                                if touchedStay {
                                                    if nb < nextMinNB { nextMinNB = nb }
                                                    if nb > nextMaxNB { nextMaxNB = nb }
                                                }
                                                if touchedAdvance {
                                                    if targetNB < nextMinNB { nextMinNB = targetNB }
                                                    if targetNB > nextMaxNB { nextMaxNB = targetNB }
                                                }
                                                nb &+= 1
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            swap(&dp, &nextDP)
            if nextMinNB <= nextMaxNB {
                minNB = nextMinNB
                maxNB = nextMaxNB
            } else {
                break
            }
            step &+= 1
        }

        var hits: [MomentEntry] = []
        hits.reserveCapacity(maxPulls)
        var bustByRemaining = [MomentEntry?](repeating: nil, count: maxPulls + 1)
        var nb = 1
        while nb <= maxPulls {
            if hitP[nb] > 1e-14 {
                let mu = hitM1[nb] / hitP[nb]
                let variance = max(0, hitM2[nb] / hitP[nb] - mu * mu)
                hits.append(MomentEntry(netPulls: nb, probability: hitP[nb], mean: mu, variance: variance))
            }
            if bustP[nb] > 1e-14 {
                let mu = bustM1[nb] / bustP[nb]
                let variance = max(0, bustM2[nb] / bustP[nb] - mu * mu)
                bustByRemaining[nb] = MomentEntry(netPulls: nb, probability: bustP[nb], mean: mu, variance: variance)
            }
            nb &+= 1
        }
        return CycleTable(maxPulls: maxPulls, hits: hits, bustByRemaining: bustByRemaining)
    }

    private func convolve(state: CashbackState, with cycle: CycleTable, awardedTapes: Int,
                          creditStates: Int) -> CashbackState {
        let newMaxB = state.maxB + cycle.maxPulls
        let newMaxCredit = awardedTapes + max(0, state.maxCredit - 1)
        var out = [Double](repeating: 0, count: (newMaxB + 1) * creditStates)
        var highestB = 0
        let threshold = Self.pruneThreshold

        state.values.withUnsafeBufferPointer { source in
            out.withUnsafeMutableBufferPointer { destination in
                cycle.hits.withUnsafeBufferPointer { cycleHits in
                    guard let src = source.baseAddress, let dst = destination.baseAddress,
                          let hits = cycleHits.baseAddress else { return }

                    let hitCount = cycleHits.count
                    let lastNetPulls = cycleHits.last?.netPulls ?? 0
                    for b in 0...state.maxB {
                        let base = b &* creditStates
                        for credit in 0...state.maxCredit {
                            let mass = src[base &+ credit]
                            if mass <= threshold { continue }
                            var i = 0
                            while i < hitCount {
                                let hit = hits[i]
                                if hit.netPulls > credit { break }
                                let newCredit = credit &- hit.netPulls &+ awardedTapes
                                dst[base &+ newCredit] += mass * hit.probability
                                i &+= 1
                            }
                            highestB = max(highestB, b &+ max(0, lastNetPulls &- credit))
                            let shift = (b &- credit) &* creditStates &+ awardedTapes
                            while i < hitCount {
                                let hit = hits[i]
                                dst[shift &+ hit.netPulls &* creditStates] += mass * hit.probability
                                i &+= 1
                            }
                        }
                    }
                }
            }
        }

        if highestB < newMaxB {
            out.removeLast((newMaxB - highestB) * creditStates)
        }
        return CashbackState(maxB: highestB, maxCredit: newMaxCredit, values: out)
    }

    private func blend(weight: Double, primary: CashbackState, secondary: CashbackState,
                       creditStates: Int) -> CashbackState {
        let maxB = max(primary.maxB, secondary.maxB)
        let count = (maxB + 1) * creditStates
        var values = [Double](repeating: 0, count: count)
        let secondaryWeight = 1 - weight
        values.withUnsafeMutableBufferPointer { dstBuf in
            primary.values.withUnsafeBufferPointer { pBuf in
                secondary.values.withUnsafeBufferPointer { sBuf in
                    guard let dst = dstBuf.baseAddress, let p = pBuf.baseAddress, let s = sBuf.baseAddress else {
                        return
                    }
                    let pCount = pBuf.count
                    var i = 0
                    while i < pCount {
                        dst[i] += weight * p[i]
                        i &+= 1
                    }
                    let sCount = sBuf.count
                    var j = 0
                    while j < sCount {
                        dst[j] += secondaryWeight * s[j]
                        j &+= 1
                    }
                }
            }
        }
        return CashbackState(maxB: maxB, maxCredit: max(primary.maxCredit, secondary.maxCredit), values: values)
    }

    private func collapseToCDF(state: CashbackState, startTapes: Int, targetMaxPulls: Int,
                               creditStates: Int) -> [Double] {
        let length = max(targetMaxPulls, max(0, state.maxB - startTapes)) + 1
        var pmf = [Double](repeating: 0, count: length)
        var total = 0.0
        var b = 0
        while b <= state.maxB {
            let baseB = b &* creditStates
            var sum = 0.0
            for credit in 0...state.maxCredit {
                sum += state.values[baseB &+ credit]
            }
            if sum > 0 {
                let effectiveB = b > startTapes ? (b &- startTapes) : 0
                pmf[effectiveB] += sum
                total += sum
            }
            b &+= 1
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

    private func stepRefundMoments(mass: [Double], m1: [Double], m2: [Double], cycle: CycleTable,
                                   awardedTapes: Int, nextCap: Int, weightScale: Double, minK: Int,
                                   pmf: inout [Double], expectedSum: inout Double,
                                   massSum: inout Double) -> ([Double], [Double], [Double]) {
        var nextMass = [Double](repeating: 0, count: nextCap + 1)
        var nextM1 = [Double](repeating: 0, count: nextCap + 1)
        var nextM2 = [Double](repeating: 0, count: nextCap + 1)
        let awarded = Double(awardedTapes)
        let hitCount = cycle.hits.count

        mass.withUnsafeBufferPointer { massBuf in
            m1.withUnsafeBufferPointer { m1Buf in
                m2.withUnsafeBufferPointer { m2Buf in
                    nextMass.withUnsafeMutableBufferPointer { nmBuf in
                        nextM1.withUnsafeMutableBufferPointer { nm1Buf in
                            nextM2.withUnsafeMutableBufferPointer { nm2Buf in
                                cycle.hits.withUnsafeBufferPointer { hitsBuf in
                                    guard let mp = massBuf.baseAddress, let m1p = m1Buf.baseAddress,
                                          let m2p = m2Buf.baseAddress, let nmp = nmBuf.baseAddress,
                                          let nm1p = nm1Buf.baseAddress, let nm2p = nm2Buf.baseAddress,
                                          let hits = hitsBuf.baseAddress
                                    else { return }

                                    let count = massBuf.count
                                    var l = 0
                                    while l < count {
                                        let ps = mp[l]
                                        if ps > 1e-10 {
                                            let muS = m1p[l] / ps
                                            let varS = max(0, m2p[l] / ps - muS * muS)
                                            if l == 0 {
                                                let weighted = weightScale * ps
                                                expectedSum += weighted * muS
                                                massSum += weighted
                                                if weighted >= Self.refundComponentThreshold {
                                                    addDiscreteNormal(to: &pmf, weight: weighted, mean: muS,
                                                                      variance: varS, minK: minK)
                                                }
                                            } else {
                                                if l <= cycle.maxPulls, let bust = cycle.bustByRemaining[l] {
                                                    let weighted = weightScale * ps * bust.probability
                                                    let mean = muS + bust.mean
                                                    expectedSum += weighted * mean
                                                    massSum += weighted
                                                    if weighted >= Self.refundComponentThreshold {
                                                        addDiscreteNormal(to: &pmf, weight: weighted, mean: mean,
                                                                          variance: varS + bust.variance, minK: minK)
                                                    }
                                                }
                                                var hi = 0
                                                while hi < hitCount {
                                                    let hit = hits[hi]
                                                    if hit.netPulls > l { break }
                                                    let rawNewL = l &- hit.netPulls &+ awardedTapes
                                                    let newL = rawNewL < nextCap ? rawNewL : nextCap
                                                    let w = ps * hit.probability
                                                    let muNew = muS + hit.mean + awarded
                                                    let varNew = varS + hit.variance
                                                    nmp[newL] += w
                                                    nm1p[newL] += w * muNew
                                                    nm2p[newL] += w * (varNew + muNew * muNew)
                                                    hi &+= 1
                                                }
                                            }
                                        }
                                        l &+= 1
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        return (nextMass, nextM1, nextM2)
    }

    private func addDiscreteNormal(to pmf: inout [Double], weight: Double, mean: Double, variance: Double, minK: Int) {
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
        let invSqrt2SD = 1.0 / (sqrt(2.0) * sd)
        var total = 0.0
        var prevCDF = lo == minK ? 0.0 : 0.5 * (1.0 + erf((Double(lo) - 0.5 - mean) * invSqrt2SD))
        var bins = [Double](repeating: 0, count: hi - lo + 1)
        var k = lo
        while k <= hi {
            let nextCDF = k == hi ? 1.0 : 0.5 * (1.0 + erf((Double(k) + 0.5 - mean) * invSqrt2SD))
            let pk = max(0, nextCDF - prevCDF)
            bins[k &- lo] = pk
            total += pk
            prevCDF = nextCDF
            k &+= 1
        }
        guard total > 0 else { return }
        let scale = weight / total
        var offset = 0
        while offset < bins.count {
            pmf[lo &+ offset] += bins[offset] * scale
            offset &+= 1
        }
    }
}
