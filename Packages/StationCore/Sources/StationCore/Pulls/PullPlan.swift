import Foundation

public struct PullWallet: Hashable, Sendable {
    public static let polychromesPerPull = 160
    public static let residualSignalPerPull = 20

    public let polychromes: Int
    public let encryptedMasterTapes: Int
    public let masterTapes: Int
    public let boopons: Int
    public let residualSignal: Int

    public init?(polychromes: Int, encryptedMasterTapes: Int, masterTapes: Int = 0, boopons: Int = 0,
                 residualSignal: Int = 0) {
        guard polychromes >= 0, encryptedMasterTapes >= 0, masterTapes >= 0, boopons >= 0, residualSignal >= 0 else {
            return nil
        }
        self.polychromes = polychromes
        self.encryptedMasterTapes = encryptedMasterTapes
        self.masterTapes = masterTapes
        self.boopons = boopons
        self.residualSignal = residualSignal
    }

    public static let empty = PullWallet(polychromes: 0, encryptedMasterTapes: 0)!

    public var limitedPulls: Int {
        Self.saturatingSum(encryptedMasterTapes, polychromes / Self.polychromesPerPull)
    }
    public var residualSignalTapes: Int { residualSignal / Self.residualSignalPerPull }
    public var residualSignalRemainder: Int { residualSignal % Self.residualSignalPerPull }
    public var totalLimitedPullsWithResidualSignal: Int {
        Self.saturatingSum(limitedPulls, residualSignalTapes)
    }

    private static func saturatingSum(_ first: Int, _ second: Int) -> Int {
        let (sum, overflow) = first.addingReportingOverflow(second)
        return overflow ? .max : sum
    }

    public func adding(polychromes extraPolychromes: Int, encryptedMasterTapes extraTapes: Int) -> PullWallet? {
        PullWallet(polychromes: Self.saturatingSum(polychromes, extraPolychromes),
                   encryptedMasterTapes: Self.saturatingSum(encryptedMasterTapes, extraTapes),
                   masterTapes: masterTapes, boopons: boopons, residualSignal: residualSignal)
    }

    func spending(limitedPulls pulls: Int) -> PullWallet? {
        guard pulls >= 0, pulls <= totalLimitedPullsWithResidualSignal else { return nil }
        let fromTapes = min(pulls, encryptedMasterTapes)
        let fromPolychromes = min(pulls - fromTapes, polychromes / Self.polychromesPerPull)
        let fromSignal = pulls - fromTapes - fromPolychromes
        return PullWallet(polychromes: polychromes - fromPolychromes * Self.polychromesPerPull,
                          encryptedMasterTapes: encryptedMasterTapes - fromTapes, masterTapes: masterTapes,
                          boopons: boopons, residualSignal: residualSignal - fromSignal * Self.residualSignalPerPull)
    }
}

extension PullWallet: Codable {
    private enum CodingKeys: String, CodingKey {
        case polychromes, encryptedMasterTapes, masterTapes, boopons, residualSignal
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let wallet = PullWallet(polychromes: try c.decode(Int.self, forKey: .polychromes),
                                      encryptedMasterTapes: try c.decode(Int.self, forKey: .encryptedMasterTapes),
                                      masterTapes: try c.decode(Int.self, forKey: .masterTapes),
                                      boopons: try c.decode(Int.self, forKey: .boopons),
                                      residualSignal: try c.decodeIfPresent(Int.self, forKey: .residualSignal) ?? 0)
        else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Negative wallet")) }
        self = wallet
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(polychromes, forKey: .polychromes)
        try c.encode(encryptedMasterTapes, forKey: .encryptedMasterTapes)
        try c.encode(masterTapes, forKey: .masterTapes)
        try c.encode(boopons, forKey: .boopons)
        try c.encode(residualSignal, forKey: .residualSignal)
    }
}

public enum PullPlanError: Error, Hashable, Sendable {
    case pityOutOfRange(SignalChannel)
    case residualSignalOutOfRange
    case targetNotQueued(PullTarget)
    case goalNotQueued(UUID)
    /// The channel's next S-rank is featured, so it can't be off-banner.
    case lossNotPossible(SignalChannel)
}

public struct PullQuantiles: Hashable, Sendable {
    public let fifty: Int
    public let eighty: Int
    public let ninetyFive: Int

    public init(fifty: Int, eighty: Int, ninetyFive: Int) {
        self.fifty = fifty
        self.eighty = eighty
        self.ninetyFive = ninetyFive
    }

    init(_ pulls: (Double) -> Int) {
        self.init(fifty: pulls(0.5), eighty: pulls(0.8), ninetyFive: pulls(0.95))
    }
}

public struct PullTargetOdds: Hashable, Sendable {
    public let target: PullTarget
    public let probability: Double
    public let pullsNeeded: PullQuantiles
    public let shortfall: PullQuantiles
    public let cumulativePulls: PullDistribution
}

public struct PullPlan: Hashable, Codable, Sendable {
    public var wallet: PullWallet
    public var pity: [SignalChannel: GachaPity]
    public var queue: [PullTarget]

    public init(wallet: PullWallet, pity: [SignalChannel: GachaPity], queue: [PullTarget]) {
        self.wallet = wallet
        self.pity = pity
        self.queue = queue
    }

    public func solve(engine: GachaProbabilityEngine = GachaProbabilityEngine()) throws(PullPlanError)
        -> [PullTargetOdds] {
        try solve(budget: wallet.limitedPulls, engine: engine)
    }

    public func solve(budget: Int, engine: GachaProbabilityEngine = GachaProbabilityEngine()) throws(PullPlanError)
        -> [PullTargetOdds] {
        let available = max(0, budget)
        let cumulative = try engine.cumulativePulls(for: queue, from: pity)
        return zip(queue, cumulative).map { target, pulls in
            let needed = PullQuantiles(pulls.pullsNeeded(confidence:))
            return PullTargetOdds(target: target, probability: pulls.probability(within: available),
                                  pullsNeeded: needed,
                                  shortfall: PullQuantiles { max(0, pulls.pullsNeeded(confidence: $0) - available) },
                                  cumulativePulls: pulls)
        }
    }
}
