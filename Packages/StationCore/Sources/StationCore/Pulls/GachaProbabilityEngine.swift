import Foundation

public struct GachaPity: Hashable, Codable, Sendable {
    public let pulls: Int
    public let guaranteed: Bool

    public init(pulls: Int, guaranteed: Bool) {
        self.pulls = pulls
        self.guaranteed = guaranteed
    }

    public static let fresh = GachaPity(pulls: 0, guaranteed: false)
}

public struct GachaProbabilityEngine: Hashable, Codable, Sendable {
    public var exclusive: PityModel
    public var wEngine: PityModel
    public var bangboo: PityModel
    public var stable: PityModel

    public init(exclusive: PityModel = .exclusive, wEngine: PityModel = .wEngine, bangboo: PityModel = .bangboo,
                stable: PityModel = .stable) {
        self.exclusive = exclusive
        self.wEngine = wEngine
        self.bangboo = bangboo
        self.stable = stable
    }

    public func model(for channel: SignalChannel) -> PityModel {
        switch channel {
        case .exclusive: exclusive
        case .wEngine: wEngine
        case .bangboo: bangboo
        case .stable: stable
        }
    }

    public func pullsToNextS(on channel: SignalChannel, from pity: GachaPity) -> PullDistribution? {
        model(for: channel).pullsToNextS(pity: pity.pulls)
    }

    public func pullsToFeatured(on channel: SignalChannel, from pity: GachaPity) -> PullDistribution? {
        model(for: channel).pullsToFeatured(pity: pity.pulls, guaranteed: pity.guaranteed)
    }

    func cumulativePulls(for queue: [PullTarget], from pity: [SignalChannel: GachaPity])
        throws(PullPlanError) -> [PullDistribution] {
        try cumulativePulls(forChannels: queue.map(\.channel), from: pity)
    }

    func cumulativePulls(forChannels channels: [SignalChannel], from pity: [SignalChannel: GachaPity])
        throws(PullPlanError) -> [PullDistribution] {
        var state = pity
        var total = PullDistribution.certainNow
        var cumulative: [PullDistribution] = []
        cumulative.reserveCapacity(channels.count)
        for channel in channels {
            let current = state[channel] ?? .fresh
            guard let pulls = pullsToFeatured(on: channel, from: current) else {
                throw .pityOutOfRange(channel)
            }
            total = total.convolved(with: pulls)
            cumulative.append(total)
            state[channel] = .fresh
        }
        return cumulative
    }
}
