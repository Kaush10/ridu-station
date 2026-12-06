import CryptoKit
import Foundation

public struct SavedPullPlan: Hashable, Codable, Sendable, Identifiable {
    public let id: UUID
    public var name: String
    public fileprivate(set) var goals: [PullGoal]
    public var horizonOverride: GameDay?
    public var updatedAt: Date

    public init(id: UUID = UUID(), name: String, goals: [PullGoal] = [], horizonOverride: GameDay? = nil,
                updatedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.goals = Self.uniqueGoals(goals)
        self.horizonOverride = horizonOverride
        self.updatedAt = updatedAt
    }

    public var namedTargets: [PullTarget] { goals.compactMap(\.namedTarget) }

    fileprivate static func uniqueGoals(_ goals: [PullGoal]) -> [PullGoal] {
        var seenIDs = Set<UUID>()
        var seenTargets = Set<PullTarget>()
        return goals.compactMap { goal in
            if let target = goal.namedTarget, !seenTargets.insert(target).inserted { return nil }
            return seenIDs.insert(goal.id).inserted ? goal : goal.withFreshID()
        }
    }

    private enum CodingKeys: String, CodingKey { case id, name, goals, horizonOverride, updatedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(UUID.self, forKey: .id)
        var decoded = try c.nestedUnkeyedContainer(forKey: .goals)
        var goals: [PullGoal] = []
        while !decoded.isAtEnd {
            let index = decoded.currentIndex
            let goal = try PullGoal(from: decoded.superDecoder(), fallbackID: Self.legacyGoalID(planID: id, index: index))
            goals.append(goal)
        }
        self.init(id: id,
                  name: try c.decode(String.self, forKey: .name),
                  goals: goals,
                  horizonOverride: try c.decodeIfPresent(GameDay.self, forKey: .horizonOverride),
                  updatedAt: try c.decode(Date.self, forKey: .updatedAt))
    }

    fileprivate static func legacyGoalID(planID: UUID, index: Int) -> UUID {
        let name = "PullGoal:\(planID.uuidString):\(index)"
        let digest = Array(SHA256.hash(data: Data(name.utf8)))
        return UUID(uuid: (digest[0], digest[1], digest[2], digest[3], digest[4], digest[5],
                           (digest[6] & 0x0F) | 0x80, digest[7], (digest[8] & 0x3F) | 0x80, digest[9],
                           digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]))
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
    public var queue: [PullTarget] { activePlan?.namedTargets ?? [] }
    public var income: PatchIncomeCalculator.Plan
    /// The last game day the forecast counts income for; nil until the player moves the horizon.
    public var horizon: GameDay?
    public private(set) var plans: [SavedPullPlan]
    public private(set) var activePlanID: UUID?
    public var cashbackEnabled: Bool
    public var cashbackProfile: PullCashbackProfile

    public init(wallet: PullWallet? = nil, walletSetAt: Date? = nil, pity: [SignalChannel: ChannelPity] = [:],
                queue: [PullTarget] = [], income: PatchIncomeCalculator.Plan = .f2p, horizon: GameDay? = nil,
                plans: [SavedPullPlan]? = nil, activePlanID: UUID? = nil, cashbackEnabled: Bool = true,
                cashbackProfile: PullCashbackProfile = .mixed) {
        self.wallet = wallet
        self.walletSetAt = walletSetAt
        self.pity = pity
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
        } else if queue.isEmpty {
            self.plans = []
            self.activePlanID = nil
        } else {
            let goals = queue.enumerated().map { index, target in
                PullGoal.named(target, id: SavedPullPlan.legacyGoalID(planID: Self.defaultPlanID, index: index))
            }
            self.plans = [SavedPullPlan(id: Self.defaultPlanID, name: Self.defaultPlanName,
                                        goals: goals, updatedAt: Self.legacyEpoch)]
            self.activePlanID = Self.defaultPlanID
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
        activePlan?.goals ?? []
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
        let index = ensureActivePlanIndex(at: Self.legacyEpoch)
        plans[index].goals.append(.named(target))
    }

    public mutating func remove(_ target: PullTarget) {
        guard let index = activePlanIndex else { return }
        plans[index].goals.removeAll { $0.namedTarget == target }
    }

    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        guard let index = activePlanIndex else { return }
        let goals = plans[index].goals
        let named = goals.filter { $0.namedTarget != nil }
        let offsets = source.filter(named.indices.contains)
        guard !offsets.isEmpty else { return }

        let moving = offsets.map { named[$0] }
        var kept = named.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let boundedDestination = min(named.count, max(0, destination))
        let before = offsets.count { $0 < boundedDestination }
        kept.insert(contentsOf: moving, at: boundedDestination - before)
        var reordered = kept.makeIterator()
        plans[index].goals = goals.map { $0.namedTarget == nil ? $0 : reordered.next()! }
    }

    @discardableResult
    public mutating func selectPlan(_ id: UUID) -> Bool {
        guard plans.contains(where: { $0.id == id }) else { return false }
        activePlanID = id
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
        plans[targetIndex].goals = SavedPullPlan.uniqueGoals(goals)
        plans[targetIndex].updatedAt = now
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
        guard let planIndex = activePlanIndex,
              let goalIndex = plans[planIndex].goals.firstIndex(where: { $0.namedTarget == target })
        else { throw .targetNotQueued(target) }
        try markPulled(in: planIndex, goalIndex: goalIndex, pityAtPull: pityAtPull, at: now)
    }

    public mutating func markPulled(goalID: UUID, pityAtPull: Int, at now: Date) throws(PullPlanError) {
        guard let planIndex = activePlanIndex,
              let goalIndex = plans[planIndex].goals.firstIndex(where: { $0.id == goalID })
        else { throw .goalNotQueued(goalID) }
        try markPulled(in: planIndex, goalIndex: goalIndex, pityAtPull: pityAtPull, at: now)
    }

    private mutating func markPulled(in planIndex: Int, goalIndex: Int, pityAtPull: Int, at now: Date)
        throws(PullPlanError) {
        let channel = plans[planIndex].goals[goalIndex].channel
        let current = pity(on: channel)
        let range = Self.markablePity(from: current, on: channel)
        guard range.contains(pityAtPull), (0..<range.upperBound).contains(current.pulls) else {
            throw .pityOutOfRange(channel)
        }
        if let wallet {
            let spent = min(pityAtPull - current.pulls, wallet.limitedPulls)
            self.wallet = wallet.spending(limitedPulls: spent) ?? wallet
            walletSetAt = now
        }
        pity[channel] = ChannelPity(pity: .fresh, source: .manual, setAt: now)
        plans[planIndex].goals.remove(at: goalIndex)
        plans[planIndex].updatedAt = now
    }

    /// The pity values a pull for `channel` can land on from `current`: one past it, up to hard pity.
    public static func markablePity(from current: GachaPity, on channel: SignalChannel,
                                    engine: GachaProbabilityEngine = GachaProbabilityEngine()) -> ClosedRange<Int> {
        let hard = engine.model(for: channel).hardPity
        return (min(max(0, current.pulls), hard - 1) + 1)...hard
    }

    private var activePlanIndex: Int? {
        guard let activePlanID else { return nil }
        return plans.firstIndex { $0.id == activePlanID }
    }

    private mutating func ensureActivePlanIndex(at now: Date) -> Int {
        if let index = activePlanIndex { return index }
        let created = SavedPullPlan(id: Self.defaultPlanID, name: Self.defaultPlanName, updatedAt: now)
        plans.append(created)
        activePlanID = created.id
        return 0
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
            let legacy = try c.decodeIfPresent([SignalChannel: GachaPity].self, forKey: .pity) ?? [:]
            pity = legacy.mapValues { ChannelPity(pity: $0, source: .manual, setAt: nil) }
        }
        let decodedPlans = try c.decodeIfPresent([SavedPullPlan].self, forKey: .plans)
        let decodedQueue = decodedPlans == nil ? try c.decodeIfPresent([PullTarget].self, forKey: .queue) ?? [] : []
        let decodedActiveID = try c.decodeIfPresent(UUID.self, forKey: .activePlanID)
        self.init(wallet: try c.decodeIfPresent(PullWallet.self, forKey: .wallet),
                  walletSetAt: try c.decodeIfPresent(Date.self, forKey: .walletSetAt),
                  pity: pity,
                  queue: decodedQueue,
                  income: try c.decodeIfPresent(PatchIncomeCalculator.Plan.self, forKey: .income) ?? .f2p,
                  horizon: try c.decodeIfPresent(GameDay.self, forKey: .horizon),
                  plans: decodedPlans,
                  activePlanID: decodedActiveID,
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
