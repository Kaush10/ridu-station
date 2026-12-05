import Foundation

public struct PullPlanner: Hashable, Sendable {
    public enum PitySource: String, Hashable, Codable, Sendable {
        case manual
        case signalSearch
    }

    public struct ChannelPity: Hashable, Codable, Sendable {
        public let pity: GachaPity
        public let source: PitySource
        public let setAt: Date?

        public init(pity: GachaPity, source: PitySource, setAt: Date?) {
            self.pity = pity
            self.source = source
            self.setAt = setAt
        }
    }

    public private(set) var wallet: PullWallet?
    public private(set) var walletSetAt: Date?
    public private(set) var pity: [SignalChannel: ChannelPity]
    public private(set) var queue: [PullTarget]
    public var income: PatchIncomeCalculator.Plan
    /// The last game day the forecast counts income for; nil until the player moves the horizon.
    public var horizon: GameDay?

    public init(wallet: PullWallet? = nil, walletSetAt: Date? = nil, pity: [SignalChannel: ChannelPity] = [:],
                queue: [PullTarget] = [], income: PatchIncomeCalculator.Plan = .f2p, horizon: GameDay? = nil) {
        self.wallet = wallet
        self.walletSetAt = walletSetAt
        self.pity = pity
        self.queue = []
        self.income = income
        self.horizon = horizon
        for target in queue { add(target) }
    }

    public var plan: PullPlan {
        PullPlan(wallet: wallet ?? .empty, pity: pity.mapValues(\.pity), queue: queue)
    }

    public func pity(on channel: SignalChannel) -> GachaPity { pity[channel]?.pity ?? .fresh }

    public mutating func setWallet(_ wallet: PullWallet, at now: Date) {
        self.wallet = wallet
        walletSetAt = now
    }

    public mutating func setPity(_ value: GachaPity, on channel: SignalChannel, at now: Date) {
        pity[channel] = ChannelPity(pity: value, source: .manual, setAt: now)
    }

    /// Takes each channel's pity and guarantee from an imported history; the wallet stays as the player set it.
    public mutating func adoptImported(_ history: PullHistory, standardPool: Set<Int>, at now: Date) {
        for channel in SignalChannel.importOrder where !history.records(on: channel).isEmpty {
            pity[channel] = ChannelPity(pity: history.summary(of: channel, standardPool: standardPool).gachaPity,
                                        source: .signalSearch, setAt: now)
        }
    }

    /// Queues `target` once; a copy already queued stays where it is.
    public mutating func add(_ target: PullTarget) {
        guard !queue.contains(target) else { return }
        queue.append(target)
    }

    public mutating func remove(_ target: PullTarget) {
        queue.removeAll { $0 == target }
    }

    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.filter(queue.indices.contains).map { queue[$0] }
        var kept = queue.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let before = source.filter { $0 < destination }.count
        kept.insert(contentsOf: moving, at: min(kept.count, max(0, destination - before)))
        queue = kept
    }

    /// The player got `target` when the channel's pity read `pityAtPull`: the pulls since the last S-rank come out of
    /// the wallet (tapes first, never below empty), the channel starts fresh and the target leaves the queue.
    public mutating func markPulled(_ target: PullTarget, pityAtPull: Int, at now: Date) throws(PullPlanError) {
        let channel = target.channel
        guard let index = queue.firstIndex(of: target) else { throw .targetNotQueued(target) }
        guard Self.markablePity(from: pity(on: channel), on: channel).contains(pityAtPull) else {
            throw .pityOutOfRange(channel)
        }
        if let wallet {
            let spent = min(pityAtPull - pity(on: channel).pulls, wallet.limitedPulls)
            self.wallet = wallet.spending(limitedPulls: spent) ?? wallet
            walletSetAt = now
        }
        pity[channel] = ChannelPity(pity: .fresh, source: .manual, setAt: now)
        queue.remove(at: index)
    }

    /// The pity values a pull for `channel` can land on from `current`: one past it, up to hard pity.
    public static func markablePity(from current: GachaPity, on channel: SignalChannel,
                                    engine: GachaProbabilityEngine = GachaProbabilityEngine()) -> ClosedRange<Int> {
        let hard = engine.model(for: channel).hardPity
        return min(current.pulls + 1, hard)...hard
    }
}

extension PullPlanner: Codable {
    private enum CodingKeys: String, CodingKey { case wallet, walletSetAt, pity, queue, income, horizon }

    /// Reads today's form and the `PullPlan` saved before it (a wallet, bare pity values and a queue).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let pity: [SignalChannel: ChannelPity]
        if let stamped = try? c.decode([SignalChannel: ChannelPity].self, forKey: .pity) {
            pity = stamped
        } else {
            pity = try c.decode([SignalChannel: GachaPity].self, forKey: .pity)
                .mapValues { ChannelPity(pity: $0, source: .manual, setAt: nil) }
        }
        self.init(wallet: try c.decodeIfPresent(PullWallet.self, forKey: .wallet),
                  walletSetAt: try c.decodeIfPresent(Date.self, forKey: .walletSetAt),
                  pity: pity,
                  queue: try c.decode([PullTarget].self, forKey: .queue),
                  income: try c.decodeIfPresent(PatchIncomeCalculator.Plan.self, forKey: .income) ?? .f2p,
                  horizon: try c.decodeIfPresent(GameDay.self, forKey: .horizon))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(wallet, forKey: .wallet)
        try c.encodeIfPresent(walletSetAt, forKey: .walletSetAt)
        try c.encode(pity, forKey: .pity)
        try c.encode(queue, forKey: .queue)
        try c.encode(income, forKey: .income)
        try c.encodeIfPresent(horizon, forKey: .horizon)
    }
}
