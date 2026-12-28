import Foundation
import Testing
@testable import StationCore

struct GachaProbabilityEngineTests {
    let engine = GachaProbabilityEngine()

    func nextS(_ channel: SignalChannel, pity: Int) throws -> PullDistribution {
        try #require(engine.pullsToNextS(on: channel, from: GachaPity(pulls: pity, guaranteed: false)))
    }

    func featured(_ channel: SignalChannel, pity: Int, guaranteed: Bool) throws -> PullDistribution {
        try #require(engine.pullsToFeatured(on: channel, from: GachaPity(pulls: pity, guaranteed: guaranteed)))
    }

    @Test(arguments: [(0, 0.006), (72, 0.006), (73, 0.066), (74, 0.126), (88, 0.966), (89, 1.0)])
    func exclusiveChanceOfSOnTheNextPull(pity: Int, chance: Double) throws {
        #expect(abs(try nextS(.exclusive, pity: pity).probabilities[1] - chance) < 1e-12)
    }

    @Test func certainFirstPullDoesNotAllocateThroughDistantHardPity() throws {
        let model = try #require(PityModel(baseRate: 1, softPityStart: 1, softPityStep: 0,
                                           hardPity: .max, featuredRate: 1))
        #expect(model.pullsToNextS(pity: 0)?.probabilities == [0, 1])
    }

    @Test func positiveConfidenceRequiresAReachablePull() throws {
        let first = try nextS(.exclusive, pity: 89)
        #expect(first.pullsNeeded(confidence: 0) == 0)
        #expect(first.pullsNeeded(confidence: 1e-13) == 1)
        let pair = first.convolved(with: first)
        #expect(pair.pullsNeeded(confidence: 1e-13) == 2)
    }

    @Test func exclusiveRampAfterPity73() throws {
        let fromPity88 = try nextS(.exclusive, pity: 88)
        #expect(fromPity88.maxPulls == 2)
        #expect(abs(fromPity88.probabilities[1] - 0.966) < 1e-12)
        #expect(abs(fromPity88.probabilities[2] - 0.034) < 1e-12)
        let fromPity73 = try nextS(.exclusive, pity: 73)
        #expect(fromPity73.maxPulls == 17)
        #expect(abs(fromPity73.probabilities[2] - 0.117684) < 1e-12)
    }

    @Test func exclusiveFromZeroMatchesTheExactExpectation() throws {
        let fromZero = try nextS(.exclusive, pity: 0)
        #expect(fromZero.maxPulls == 90)
        #expect(abs(fromZero.expectedPulls - 62.29733203963097) < 1e-9)
        #expect(abs(fromZero.probability(within: 73) - 0.3555250210429846) < 1e-12)
        #expect(fromZero.probability(within: 90) == 1)
    }

    @Test(arguments: [(0, 0.01), (63, 0.01), (64, 0.071875), (78, 0.938125), (79, 1.0)])
    func wEngineReachesCertaintyAtPull80(pity: Int, chance: Double) throws {
        #expect(abs(try nextS(.wEngine, pity: pity).probabilities[1] - chance) < 1e-12)
    }

    @Test func wEngineAndBangbooShareTheRamp() throws {
        #expect(abs(try nextS(.wEngine, pity: 0).expectedPulls - 49.85447515946431) < 1e-9)
        #expect(try nextS(.bangboo, pity: 0) == nextS(.wEngine, pity: 0))
    }

    @Test(arguments: [(SignalChannel.exclusive, 90), (.exclusive, -1), (.wEngine, 80)])
    func pityAtOrPastHardPityHasNoDistribution(channel: SignalChannel, pity: Int) {
        #expect(engine.pullsToNextS(on: channel, from: GachaPity(pulls: pity, guaranteed: false)) == nil)
    }

    @Test func guaranteeTurnsTheFirstSIntoTheFeaturedAgent() throws {
        #expect(abs(try featured(.exclusive, pity: 73, guaranteed: true).probabilities[1] - 0.066) < 1e-12)
        #expect(abs(try featured(.exclusive, pity: 73, guaranteed: false).probabilities[1] - 0.033) < 1e-12)
    }

    @Test func fiftyFiftyAtPity89SplitsBetweenNowAndAFreshRun() throws {
        let odds = try featured(.exclusive, pity: 89, guaranteed: false)
        #expect(odds.maxPulls == 91)
        #expect(abs(odds.probabilities[1] - 0.5) < 1e-12)
        #expect(abs(odds.probabilities[2] - 0.003) < 1e-12)
        #expect(abs(odds.probability(within: 90) - 0.9999999638636542) < 1e-12)
    }

    @Test(arguments: [SignalChannel.exclusive, .wEngine])
    func certaintyIncludesEvenTheRarestLossAndGuaranteedHit(channel: SignalChannel) throws {
        let odds = try featured(channel, pity: 0, guaranteed: false)
        #expect(odds.pullsNeeded(confidence: 1) == 2 * engine.model(for: channel).hardPity)
    }

    @Test func featuredFromZeroOnAFiftyFifty() throws {
        let odds = try featured(.exclusive, pity: 0, guaranteed: false)
        #expect(odds.maxPulls == 180)
        #expect(abs(odds.expectedPulls - 93.44599805944645) < 1e-9)
        #expect([0.5, 0.8, 0.95].map(odds.pullsNeeded(confidence:)) == [80, 150, 158])
    }

    @Test func bangbooIsAlwaysTheChosenOne() throws {
        #expect(try featured(.bangboo, pity: 10, guaranteed: false) == nextS(.bangboo, pity: 10))
    }

    @Test(arguments: SignalChannel.allCases)
    func everyDistributionSumsToOne(channel: SignalChannel) throws {
        let hard = engine.model(for: channel).hardPity
        for pity in 0..<hard {
            for guaranteed in [false, true] {
                let total = try featured(channel, pity: pity, guaranteed: guaranteed).probabilities.reduce(0, +)
                #expect(abs(total - 1) < 1e-12, "pity \(pity) guaranteed \(guaranteed): \(total)")
            }
        }
    }

    @Test func pityModelsRejectIllegalShapesAndRoundTrip() throws {
        #expect(PityModel(baseRate: 0, softPityStart: 74, softPityStep: 0.06, hardPity: 90, featuredRate: 0.5) == nil)
        #expect(PityModel(baseRate: 0.006, softPityStart: 91, softPityStep: 0.06, hardPity: 90, featuredRate: 0.5) == nil)
        #expect(PityModel(baseRate: 0.006, softPityStart: 74, softPityStep: 0.06, hardPity: 90, featuredRate: 1.5) == nil)
        let json = try JSONEncoder().encode(GachaProbabilityEngine())
        #expect(try JSONDecoder().decode(GachaProbabilityEngine.self, from: json) == GachaProbabilityEngine())
        let broken = #"{"baseRate":0.006,"softPityStart":74,"softPityStep":0.06,"hardPity":90,"featuredRate":0}"#
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(PityModel.self, from: Data(broken.utf8)) }
    }
    @Test func rejectsNonPositiveHardPityAndNonFiniteSoftPity() {
        #expect(PityModel(baseRate: 0.01, softPityStart: 1, softPityStep: 0, hardPity: 0, featuredRate: 1) == nil)
        #expect(PityModel(baseRate: 0.01, softPityStart: 1, softPityStep: .infinity, hardPity: 2, featuredRate: 1) == nil)
        #expect(PityModel.exclusive.rate(atPull: Int.min) == 0.006)
    }
}
