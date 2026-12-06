import Foundation

public struct SavedPullPlan: Hashable, Codable, Sendable, Identifiable {
    public let id: UUID
    public var name: String
    public var goals: [PullGoal]
    public var horizonOverride: GameDay?
    public var updatedAt: Date

    public init(id: UUID = UUID(), name: String, goals: [PullGoal] = [], horizonOverride: GameDay? = nil,
                updatedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.goals = goals
        self.horizonOverride = horizonOverride
        self.updatedAt = updatedAt
    }

    public var namedTargets: [PullTarget] {
        var seen: Set<PullTarget> = []
        var result: [PullTarget] = []
        for goal in goals {
            guard case .named(let target) = goal, seen.insert(target).inserted else { continue }
            result.append(target)
        }
        return result
    }
}

public struct PullPlanner: Hashable, Sendable {
    public static let defaultPlanID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    public static let defaultPlanName = "Default Plan"
    private static let legacyEpoch = Date(timeIntervalSince1970: 0)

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
    public var plans: [SavedPullPlan]
    public var activePlanID: UUID?
    public var cashbackEnabled: Bool
    public var cashbackProfile: PullCashbackProfile

    public init(wallet: PullWallet? = nil, walletSetAt: Date? = nil, pity: [SignalChannel: ChannelPity] = [:],
                queue: [PullTarget] = [], income: PatchIncomeCalculator.Plan = .f2p, horizon: GameDay? = nil,
                plans: [SavedPullPlan]? = nil, activePlanID: UUID? = nil, cashbackEnabled: Bool = true,
                cashbackProfile: PullCashbackProfile = .mixed) {
        self.wallet = wallet
        self.walletSetAt = walletSetAt
        self.pity = pity
        self.queue = []
        self.income = income
        self.horizon = horizon
        self.cashbackEnabled = cashbackEnabled
        self.cashbackProfile = cashbackProfile
        if let plans {
            self.plans = plans
            if let activePlanID, plans.contains(where: { $0.id == activePlanID }) {
                self.activePlanID = activePlanID
            } else {
                self.activePlanID = plans.first?.id
            }
            if queue.isEmpty, let active = self.activePlan {
                self.queue = active.namedTargets
            } else {
                self.queue = Self.deduplicated(queue)
            }
        } else {
            let uniqueQueue = Self.deduplicated(queue)
            self.queue = uniqueQueue
            if uniqueQueue.isEmpty {
                self.plans = []
                self.activePlanID = nil
            } else {
                self.plans = [SavedPullPlan(id: Self.defaultPlanID, name: Self.defaultPlanName,
                                            goals: uniqueQueue.map(PullGoal.named), horizonOverride: nil,
                                            updatedAt: Self.legacyEpoch)]
                self.activePlanID = Self.defaultPlanID
            }
        }
    }

    public var plan: PullPlan {
        PullPlan(wallet: wallet ?? .empty, pity: pity.mapValues(\.pity), queue: queue)
    }

    public var activePlan: SavedPullPlan? {
        guard let activePlanID else { return nil }
        return plans.first { $0.id == activePlanID }
    }

    public var activeGoals: [PullGoal] {
        activePlan?.goals ?? queue.map(PullGoal.named)
    }

    public var effectiveHorizon: GameDay? {
        activePlan?.horizonOverride ?? horizon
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
        let index = ensureActivePlanIndex(at: Self.legacyEpoch)
        if !plans[index].goals.contains(.named(target)) {
            plans[index].goals.append(.named(target))
        }
    }

    public mutating func remove(_ target: PullTarget) {
        queue.removeAll { $0 == target }
        if let index = activePlanIndex {
            plans[index].goals.removeAll { $0 == .named(target) }
        }
    }

    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.filter(queue.indices.contains).map { queue[$0] }
        var kept = queue.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let before = source.filter { $0 < destination }.count
        kept.insert(contentsOf: moving, at: min(kept.count, max(0, destination - before)))
        queue = kept
        if let index = activePlanIndex {
            var namedCursor = 0
            for goalIndex in plans[index].goals.indices {
                if case .named = plans[index].goals[goalIndex], namedCursor < queue.count {
                    plans[index].goals[goalIndex] = .named(queue[namedCursor])
                    namedCursor += 1
                }
            }
        }
    }

    @discardableResult
    public mutating func selectPlan(_ id: UUID) -> Bool {
        guard let plan = plans.first(where: { $0.id == id }) else { return false }
        activePlanID = id
        queue = plan.namedTargets
        return true
    }

    @discardableResult
    public mutating func createPlan(name: String, goals: [PullGoal] = [], horizonOverride: GameDay? = nil,
                                    select: Bool = true, at now: Date = Date()) -> SavedPullPlan {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmed.isEmpty ? "Plan \(plans.count + 1)" : trimmed
        let created = SavedPullPlan(id: UUID(), name: resolvedName, goals: goals, horizonOverride: horizonOverride,
                                    updatedAt: now)
        plans.append(created)
        if select || activePlanID == nil {
            activePlanID = created.id
            queue = created.namedTargets
        }
        return created
    }

    @discardableResult
    public mutating func renamePlan(_ id: UUID, to name: String, at now: Date = Date()) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = plans.firstIndex(where: { $0.id == id }) else { return false }
        plans[index].name = trimmed
        plans[index].updatedAt = now
        return true
    }

    @discardableResult
    public mutating func deletePlan(_ id: UUID) -> Bool {
        guard let index = plans.firstIndex(where: { $0.id == id }) else { return false }
        plans.remove(at: index)
        if activePlanID == id {
            activePlanID = plans.first?.id
            queue = activePlan?.namedTargets ?? []
        }
        return true
    }

    public mutating func updateGoals(_ goals: [PullGoal], for planID: UUID? = nil, at now: Date = Date()) {
        let targetIndex: Int
        if let planID {
            guard let found = plans.firstIndex(where: { $0.id == planID }) else { return }
            targetIndex = found
        } else {
            targetIndex = ensureActivePlanIndex(at: now)
        }
        plans[targetIndex].goals = goals
        plans[targetIndex].updatedAt = now
        if plans[targetIndex].id == activePlanID {
            queue = plans[targetIndex].namedTargets
        }
    }

    public mutating func setHorizonOverride(_ horizonOverride: GameDay?, for planID: UUID? = nil,
                                            at now: Date = Date()) {
        let targetIndex: Int
        if let planID {
            guard let found = plans.firstIndex(where: { $0.id == planID }) else { return }
            targetIndex = found
        } else {
            targetIndex = ensureActivePlanIndex(at: now)
        }
        plans[targetIndex].horizonOverride = horizonOverride
        plans[targetIndex].updatedAt = now
    }

    public mutating func setCashback(enabled: Bool, profile: PullCashbackProfile? = nil) {
        cashbackEnabled = enabled
        if let profile {
            cashbackProfile = profile
        }
    }

    public func simulate(budget: Int? = nil, engine: GachaProbabilityEngine = GachaProbabilityEngine())
        throws(PullPlanError) -> PullSimulationReport {
        let simulation = PullSimulationEngine(probabilityEngine: engine)
        return try simulation.solve(goals: activeGoals, pity: pity.mapValues(\.pity),
                                    budget: budget ?? (wallet?.limitedPulls ?? 0),
                                    startingResidualSignal: wallet?.residualSignal ?? 0,
                                    cashbackProfile: cashbackProfile)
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
        if let planIndex = activePlanIndex {
            plans[planIndex].goals.removeAll { $0 == .named(target) }
            plans[planIndex].updatedAt = now
        }
    }

    /// The pity values a pull for `channel` can land on from `current`: one past it, up to hard pity.
    public static func markablePity(from current: GachaPity, on channel: SignalChannel,
                                    engine: GachaProbabilityEngine = GachaProbabilityEngine()) -> ClosedRange<Int> {
        let hard = engine.model(for: channel).hardPity
        return min(current.pulls + 1, hard)...hard
    }

    private var activePlanIndex: Int? {
        guard let activePlanID else { return nil }
        return plans.firstIndex { $0.id == activePlanID }
    }

    private mutating func ensureActivePlanIndex(at now: Date) -> Int {
        if let index = activePlanIndex { return index }
        if !plans.isEmpty {
            activePlanID = plans[0].id
            return 0
        }
        let created = SavedPullPlan(id: Self.defaultPlanID, name: Self.defaultPlanName,
                                    goals: queue.map(PullGoal.named), horizonOverride: nil, updatedAt: now)
        plans.append(created)
        activePlanID = created.id
        return 0
    }

    private static func deduplicated(_ targets: [PullTarget]) -> [PullTarget] {
        var seen: Set<PullTarget> = []
        var result: [PullTarget] = []
        result.reserveCapacity(targets.count)
        for target in targets where seen.insert(target).inserted {
            result.append(target)
        }
        return result
    }
}

extension PullPlanner: Codable {
    private enum CodingKeys: String, CodingKey {
        case wallet, walletSetAt, pity, queue, income, horizon, plans, activePlanID, cashbackEnabled, cashbackProfile
    }

    /// Reads today's form and legacy plans saved before multi-plan support.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let pity: [SignalChannel: ChannelPity]
        if let stamped = try? c.decode([SignalChannel: ChannelPity].self, forKey: .pity) {
            pity = stamped
        } else {
            pity = try c.decode([SignalChannel: GachaPity].self, forKey: .pity)
                .mapValues { ChannelPity(pity: $0, source: .manual, setAt: nil) }
        }
        let decodedQueue = try c.decode([PullTarget].self, forKey: .queue)
        let decodedPlans = try c.decodeIfPresent([SavedPullPlan].self, forKey: .plans)
        let decodedActiveID = try c.decodeIfPresent(UUID.self, forKey: .activePlanID)
        let resolvedPlans: [SavedPullPlan]
        let resolvedActiveID: UUID?
        if let decodedPlans {
            resolvedPlans = decodedPlans
            resolvedActiveID = decodedActiveID
        } else {
            let uniqueQueue = Self.deduplicated(decodedQueue)
            let migrated = SavedPullPlan(id: Self.defaultPlanID, name: Self.defaultPlanName,
                                         goals: uniqueQueue.map(PullGoal.named), horizonOverride: nil,
                                         updatedAt: Self.legacyEpoch)
            resolvedPlans = [migrated]
            resolvedActiveID = migrated.id
        }
        self.init(wallet: try c.decodeIfPresent(PullWallet.self, forKey: .wallet),
                  walletSetAt: try c.decodeIfPresent(Date.self, forKey: .walletSetAt),
                  pity: pity,
                  queue: decodedQueue,
                  income: try c.decodeIfPresent(PatchIncomeCalculator.Plan.self, forKey: .income) ?? .f2p,
                  horizon: try c.decodeIfPresent(GameDay.self, forKey: .horizon),
                  plans: resolvedPlans,
                  activePlanID: resolvedActiveID,
                  cashbackEnabled: try c.decodeIfPresent(Bool.self, forKey: .cashbackEnabled) ?? true,
                  cashbackProfile: try c.decodeIfPresent(PullCashbackProfile.self, forKey: .cashbackProfile) ?? .mixed)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(wallet, forKey: .wallet)
        try c.encodeIfPresent(walletSetAt, forKey: .walletSetAt)
        try c.encode(pity, forKey: .pity)
        try c.encode(queue, forKey: .queue)
        try c.encode(income, forKey: .income)
        try c.encodeIfPresent(horizon, forKey: .horizon)
        try c.encode(plans, forKey: .plans)
        try c.encodeIfPresent(activePlanID, forKey: .activePlanID)
        try c.encode(cashbackEnabled, forKey: .cashbackEnabled)
        try c.encode(cashbackProfile, forKey: .cashbackProfile)
    }
}
