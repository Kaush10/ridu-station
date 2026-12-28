import Foundation

public struct PityModel: Hashable, Sendable {
    public let baseRate: Double
    public let softPityStart: Int
    public let softPityStep: Double
    public let hardPity: Int
    public let featuredRate: Double

    public init?(baseRate: Double, softPityStart: Int, softPityStep: Double, hardPity: Int, featuredRate: Double) {
        guard baseRate > 0, baseRate <= 1, softPityStep.isFinite, softPityStep >= 0,
              softPityStart > 0, softPityStart <= hardPity, featuredRate > 0, featuredRate <= 1
        else { return nil }
        self.init(checkedBaseRate: baseRate, softPityStart: softPityStart, softPityStep: softPityStep,
                  hardPity: hardPity, featuredRate: featuredRate)
    }

    private init(checkedBaseRate: Double, softPityStart: Int, softPityStep: Double, hardPity: Int,
                 featuredRate: Double) {
        baseRate = checkedBaseRate
        self.softPityStart = softPityStart
        self.softPityStep = softPityStep
        self.hardPity = hardPity
        self.featuredRate = featuredRate
    }

    public static let exclusive = PityModel(checkedBaseRate: 0.006, softPityStart: 74, softPityStep: 0.06,
                                            hardPity: 90, featuredRate: 0.5)
    public static let wEngine = PityModel(checkedBaseRate: 0.01, softPityStart: 65, softPityStep: (1 - 0.01) / 16,
                                          hardPity: 80, featuredRate: 0.75)
    public static let bangboo = wEngine.alwaysFeatured
    public static let stable = exclusive.alwaysFeatured

    private var alwaysFeatured: PityModel {
        PityModel(checkedBaseRate: baseRate, softPityStart: softPityStart, softPityStep: softPityStep,
                  hardPity: hardPity, featuredRate: 1)
    }

    public func rate(atPull pull: Int) -> Double {
        guard pull < hardPity else { return 1 }
        guard pull >= softPityStart else { return baseRate }
        return min(1, baseRate + softPityStep * Double(pull - softPityStart + 1))
    }

    private static let cachedFreshExclusive = exclusive.computePullsToNextS(pity: 0)
    private static let cachedFreshWEngine = wEngine.computePullsToNextS(pity: 0)
    private static let cachedFeaturedExclusiveUnguaranteed = exclusive.computePullsToFeatured(pity: 0, guaranteed: false)
    private static let cachedFeaturedWEngineUnguaranteed = wEngine.computePullsToFeatured(pity: 0, guaranteed: false)

    public func pullsToNextS(pity: Int) -> PullDistribution? {
        guard (0..<hardPity).contains(pity) else { return nil }
        if pity == 0 {
            if self == .exclusive || self == .stable { return Self.cachedFreshExclusive }
            if self == .wEngine || self == .bangboo { return Self.cachedFreshWEngine }
        }
        return computePullsToNextS(pity: pity)
    }

    private func computePullsToNextS(pity: Int) -> PullDistribution {
        var probabilities: [Double] = []
        // Custom models can reach certainty long before their hard pity.
        probabilities.reserveCapacity(min(hardPity - pity, Self.exclusive.hardPity) + 1)
        probabilities.append(0.0)
        var survival = 1.0
        for pull in (pity + 1)...hardPity {
            let rate = rate(atPull: pull)
            probabilities.append(survival * rate)
            if rate == 1 { break }
            survival *= 1 - rate
        }
        return PullDistribution(probabilities: probabilities)
    }

    public func pullsToFeatured(pity: Int, guaranteed: Bool) -> PullDistribution? {
        guard (0..<hardPity).contains(pity) else { return nil }
        if pity == 0 {
            if guaranteed || featuredRate >= 1 {
                if self == .exclusive || self == .stable { return Self.cachedFreshExclusive }
                if self == .wEngine || self == .bangboo { return Self.cachedFreshWEngine }
            } else {
                if self == .exclusive { return Self.cachedFeaturedExclusiveUnguaranteed }
                if self == .wEngine { return Self.cachedFeaturedWEngineUnguaranteed }
            }
        }
        return computePullsToFeatured(pity: pity, guaranteed: guaranteed)
    }

    private func computePullsToFeatured(pity: Int, guaranteed: Bool) -> PullDistribution {
        let first = computePullsToNextS(pity: pity)
        guard !guaranteed, featuredRate < 1 else { return first }
        let fresh = (self == .exclusive ? Self.cachedFreshExclusive : self == .wEngine ? Self.cachedFreshWEngine : computePullsToNextS(pity: 0))
        return first.blended(featuredRate, with: first.convolved(with: fresh))
    }
}

extension PityModel: Codable {
    private enum CodingKeys: String, CodingKey { case baseRate, softPityStart, softPityStep, hardPity, featuredRate }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let model = PityModel(baseRate: try c.decode(Double.self, forKey: .baseRate),
                                    softPityStart: try c.decode(Int.self, forKey: .softPityStart),
                                    softPityStep: try c.decode(Double.self, forKey: .softPityStep),
                                    hardPity: try c.decode(Int.self, forKey: .hardPity),
                                    featuredRate: try c.decode(Double.self, forKey: .featuredRate))
        else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Illegal pity model")) }
        self = model
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(baseRate, forKey: .baseRate)
        try c.encode(softPityStart, forKey: .softPityStart)
        try c.encode(softPityStep, forKey: .softPityStep)
        try c.encode(hardPity, forKey: .hardPity)
        try c.encode(featuredRate, forKey: .featuredRate)
    }
}
