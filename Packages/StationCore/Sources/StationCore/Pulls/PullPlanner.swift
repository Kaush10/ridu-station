import CryptoKit
import Foundation

public enum PlanAvatar: Hashable, Codable, Sendable {
    case none
    case agent(AgentID)
    case riduStroll(stickerID: String?, customLabel: String?)
}

public struct ArchivedPlanReceipt: Hashable, Codable, Sendable {
    public let completedAt: Date
    public let pullsSpent: Int
    public let landedPity: Int
    public let completedGoalsSummary: String
    public let finalCashbackProbability: Double

    public init(completedAt: Date, pullsSpent: Int, landedPity: Int, completedGoalsSummary: String,
                finalCashbackProbability: Double) {
        self.completedAt = completedAt
        self.pullsSpent = pullsSpent
        self.landedPity = landedPity
        self.completedGoalsSummary = completedGoalsSummary
        self.finalCashbackProbability = finalCashbackProbability
    }
}

public struct SavedPullPlan: Hashable, Codable, Sendable, Identifiable {
    fileprivate struct Progress: Hashable, Codable, Sendable {
        var completedGoals: [PullGoal] = []
        var pullsSpent = 0
        var landedPity: Int?
    }

    public fileprivate(set) var id: UUID
    public var name: String
    public fileprivate(set) var goals: [PullGoal]
    public var horizonOverride: GameDay?
    public var updatedAt: Date
    public fileprivate(set) var avatar: PlanAvatar
    public fileprivate(set) var archivedAt: Date?
    public fileprivate(set) var archiveReceipt: ArchivedPlanReceipt?
    fileprivate var progress: Progress?

    public init(id: UUID = UUID(), name: String, goals: [PullGoal] = [], horizonOverride: GameDay? = nil,
                updatedAt: Date = Date(), avatar: PlanAvatar = .none, archivedAt: Date? = nil,
                archiveReceipt: ArchivedPlanReceipt? = nil) {
        self.id = id
        self.name = name
        self.goals = Self.uniqueGoals(goals)
        self.horizonOverride = horizonOverride
        self.updatedAt = updatedAt
        self.avatar = avatar
        self.archivedAt = archivedAt
        self.archiveReceipt = archiveReceipt
    }

    public var namedTargets: [PullTarget] { goals.compactMap(\.namedTarget) }
    public var completedGoals: [PullGoal] { progress?.completedGoals ?? [] }

    fileprivate static func uniqueGoals(_ goals: [PullGoal]) -> [PullGoal] {
        var seenIDs = Set<UUID>()
        var seenTargets = Set<PullTarget>()
        return goals.enumerated().compactMap { index, goal in
            if let target = goal.namedTarget, !seenTargets.insert(target).inserted { return nil }
            return goal.withID(uniqueID(goal.id, at: index, seen: &seenIDs))
        }
    }

    // Reimporting the same damaged plan must produce the same identities.
    fileprivate static func uniqueID(_ id: UUID, at index: Int, seen: inout Set<UUID>) -> UUID {
        var candidate = id
        var attempt = 0
        while !seen.insert(candidate).inserted {
            candidate = stableID("Duplicate:\(id.uuidString):\(index):\(attempt)")
            attempt += 1
        }
        return candidate
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, goals, horizonOverride, updatedAt, avatar, archivedAt, archiveReceipt, progress
    }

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
                  updatedAt: try c.decode(Date.self, forKey: .updatedAt),
                  avatar: try c.decodeIfPresent(PlanAvatar.self, forKey: .avatar) ?? .none,
                  archivedAt: try c.decodeIfPresent(Date.self, forKey: .archivedAt),
                  archiveReceipt: try c.decodeIfPresent(ArchivedPlanReceipt.self, forKey: .archiveReceipt))
        progress = try c.decodeIfPresent(Progress.self, forKey: .progress)
        if let progress, progress.pullsSpent < 0 {
            throw DecodingError.dataCorruptedError(forKey: .progress, in: c, debugDescription: "Negative pull count")
        }
    }

    fileprivate static func legacyGoalID(planID: UUID, index: Int) -> UUID {
        stableID("PullGoal:\(planID.uuidString):\(index)")
    }

    fileprivate static func stableID(_ name: String) -> UUID {
        let digest = Array(SHA256.hash(data: Data(name.utf8)))
        return UUID(uuid: (digest[0], digest[1], digest[2], digest[3], digest[4], digest[5],
                           (digest[6] & 0x0F) | 0x80, digest[7], (digest[8] & 0x3F) | 0x80, digest[9],
                           digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]))
    }

    fileprivate func hasSameContent(as other: Self) -> Bool {
        var copy = self
        copy.id = other.id
        copy.updatedAt = other.updatedAt
        return copy == other
    }

    /// Whether `other` is this plan before its last edit. Only a random (version 4) ID names one plan: every phone uses
    /// the same default plan ID, and a merge derives the same new ID for different plans.
    fileprivate func isLaterEdit(of other: Self) -> Bool {
        id == other.id && id.uuid.6 >> 4 == 4 && updatedAt > other.updatedAt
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
            self.activePlanID = plans.first { $0.archivedAt == nil && $0.id == activePlanID }?.id
                ?? plans.first { $0.archivedAt == nil }?.id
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
        activePlanIndex.map { plans[$0] }
    }

    public var activePlans: [SavedPullPlan] { plans.filter { $0.archivedAt == nil } }

    public var archivedPlans: [SavedPullPlan] {
        plans.compactMap { plan in plan.archivedAt.map { (date: $0, plan: plan) } }
            .sorted { $0.date > $1.date }
            .map(\.plan)
    }

    /// Keeps this planner's balances and adds the plans, wallet, channel pity and horizon it never set.
    func merging(_ other: Self) -> Self {
        if self == PullPlanner() { return other }

        var merged = self
        if wallet == nil {
            merged.wallet = other.wallet
            merged.walletSetAt = other.walletSetAt
        }
        merged.pity.merge(other.pity) { saved, _ in saved }
        merged.horizon = horizon ?? other.horizon
        var indexByID: [UUID: Int] = [:]
        for (index, plan) in plans.enumerated() { indexByID[plan.id] = index }
        let incomingIDs = Set(other.plans.map(\.id))
        // A prior merge on either device may have renamed this plan. Match each local
        // copy once, reserving exact identities before looking for collision IDs.
        let exactIDs = Set(other.plans.compactMap { incoming -> UUID? in
            guard let index = indexByID[incoming.id], plans[index].hasSameContent(as: incoming) else { return nil }
            return incoming.id
        })
        var unmatched = plans.filter { !exactIDs.contains($0.id) }
        for incoming in other.plans where !exactIDs.contains(incoming.id) {
            if let index = indexByID[incoming.id], merged.plans[index].isLaterEdit(of: incoming) { continue }
            var plan = incoming
            if let match = unmatched.firstIndex(where: {
                ($0.id.uuid.6 >> 4 == 8 || incoming.id.uuid.6 >> 4 == 8) && $0.hasSameContent(as: incoming)
            }) {
                plan.id = unmatched.remove(at: match).id
            } else {
                var collision = 0
                while indexByID[plan.id] != nil {
                    repeat {
                        collision += 1
                        plan.id = SavedPullPlan.stableID("SavedPullPlan:\(incoming.id.uuidString):\(collision)")
                    } while incomingIDs.contains(plan.id)
                }
                indexByID[plan.id] = merged.plans.count
                merged.plans.append(plan)
            }
            if merged.activePlanID == nil, other.activePlanID == incoming.id {
                merged.activePlanID = plan.id
            }
        }
        if merged.activePlanID == nil { merged.selectFirstActivePlan() }
        return merged
    }

    func containsSavedPlans(from other: Self) -> Bool {
        var unmatched = plans
        for incoming in other.plans where !plans.contains(where: { $0.isLaterEdit(of: incoming) }) {
            guard let index = unmatched.firstIndex(where: { $0.hasSameContent(as: incoming) }) else { return false }
            unmatched.remove(at: index)
        }
        return true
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

    /// Takes each channel's verified pity and guarantee from an imported history; the wallet stays as the player set it.
    /// Channels with unverified or gapped streaks (e.g. open streak at or past hard pity) are skipped so simulation stays valid.
    public mutating func adoptImported(_ history: PullHistory, standardPool: Set<Int>, at now: Date,
                                       engine: GachaProbabilityEngine = GachaProbabilityEngine()) {
        guard !history.isEmpty else { return }
        let byChannel = history.summaries(standardPool: standardPool, engine: engine)
        for channel in SignalChannel.importOrder {
            guard let summary = byChannel[channel], summary.totalPulls > 0 else { continue }
            let hardPity = engine.model(for: channel).hardPity
            guard let verified = summary.verifiedGachaPity, (0..<hardPity).contains(verified.pulls) else { continue }
            setImportedPity(verified, on: channel, at: now)
        }
    }

    public mutating func setImportedPity(_ value: GachaPity, on channel: SignalChannel, at now: Date) {
        pity[channel] = ChannelPity(pity: value, source: .signalSearch, setAt: now)
    }

    /// Queues `target` once; a copy already queued stays where it is.
    public mutating func add(_ target: PullTarget, at now: Date = Date()) {
        guard !queue.contains(target) else { return }
        let index = ensureActivePlanIndex(at: now)
        plans[index].goals.append(.named(target))
        plans[index].updatedAt = now
    }

    public mutating func remove(_ target: PullTarget, at now: Date = Date()) {
        guard queue.contains(target), let index = activePlanIndex else { return }
        plans[index].goals.removeAll { $0.namedTarget == target }
        plans[index].updatedAt = now
    }

    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int, at now: Date = Date()) {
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
        plans[index].updatedAt = now
    }

    @discardableResult
    public mutating func selectPlan(_ id: UUID) -> Bool {
        guard activePlanIndex(for: id) != nil else { return false }
        activePlanID = id
        return true
    }

    @discardableResult
    public mutating func createPlan(name: String, goals: [PullGoal] = [], horizonOverride: GameDay? = nil,
                                    avatar: PlanAvatar = .none, select: Bool = true, at now: Date = Date())
        -> SavedPullPlan {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmed.isEmpty ? "Plan \(plans.count + 1)" : trimmed
        let created = SavedPullPlan(id: UUID(), name: resolvedName, goals: goals, horizonOverride: horizonOverride,
                                    updatedAt: now, avatar: avatar)
        plans.append(created)
        if select || activePlanID == nil {
            activePlanID = created.id
        }
        return created
    }

    @discardableResult
    public mutating func renamePlan(_ id: UUID, to name: String, at now: Date = Date()) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = activePlanIndex(for: id) else { return false }
        plans[index].name = trimmed
        plans[index].updatedAt = now
        return true
    }

    /// Identity edits never replace the plan or retarget outstanding or completed pulls.
    @discardableResult
    public mutating func updatePlanIdentity(_ id: UUID, name: String, avatar: PlanAvatar, at now: Date = Date()) -> Bool {
        guard renamePlan(id, to: name, at: now) else { return false }
        return setAvatar(avatar, for: id, at: now)
    }

    @discardableResult
    public mutating func setAvatar(_ avatar: PlanAvatar, for id: UUID, at now: Date = Date()) -> Bool {
        guard let index = activePlanIndex(for: id) else { return false }
        plans[index].avatar = avatar
        plans[index].updatedAt = now
        return true
    }

    @discardableResult
    public mutating func archivePlan(id: UUID, at now: Date, receipt: ArchivedPlanReceipt) -> Bool {
        guard let index = activePlanIndex(for: id) else { return false }
        plans[index].archivedAt = now
        plans[index].archiveReceipt = receipt
        plans[index].updatedAt = now
        if activePlanID == id { selectFirstActivePlan() }
        return true
    }

    @discardableResult
    public mutating func archivePlan(id: UUID, at now: Date, catalog: PublicCatalog = .bundled) -> Bool {
        guard let index = activePlanIndex(for: id) else { return false }
        let plan = plans[index]
        let progress = plan.progress ?? SavedPullPlan.Progress()
        let report = try? PullSimulationEngine().solve(
            goals: plan.goals, pity: pity.mapValues(\.pity), budget: wallet?.limitedPulls ?? 0,
            startingResidualSignal: wallet?.residualSignal ?? 0, cashbackProfile: cashbackProfile)
        let completed = PullGoalSummary.compact(progress.completedGoals) { agent in
            catalog.agent(agent)?.name ?? "Agent \(agent)"
        }
        return archivePlan(id: id, at: now, receipt: ArchivedPlanReceipt(
            completedAt: now, pullsSpent: progress.pullsSpent, landedPity: progress.landedPity ?? 0,
            completedGoalsSummary: completed, finalCashbackProbability: report?.summary.cashbackProbability ?? 0))
    }

    @discardableResult
    public mutating func deletePlan(_ id: UUID) -> Bool {
        guard let index = plans.firstIndex(where: { $0.id == id }) else { return false }
        plans.remove(at: index)
        if activePlanID == id { selectFirstActivePlan() }
        return true
    }

    public mutating func updateGoals(_ goals: [PullGoal], for planID: UUID? = nil, at now: Date = Date()) {
        let targetIndex: Int
        if let planID {
            guard let found = activePlanIndex(for: planID) else { return }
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
            guard let found = activePlanIndex(for: planID) else { return }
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
    /// the wallet (tapes, then Polychromes, then Residual Signal if cashback is enabled). The channel starts fresh
    /// and the target leaves the queue.
    public mutating func markPulled(_ target: PullTarget, pityAtPull: Int, at now: Date) throws(PullPlanError) {
        guard let planIndex = activePlanIndex,
              let goalIndex = plans[planIndex].goals.firstIndex(where: { $0.namedTarget == target })
        else { throw .targetNotQueued(target) }
        try markPulled(in: planIndex, goalIndex: goalIndex, pityAtPull: pityAtPull, at: now)
    }

    public mutating func markPulled(goalID: UUID, pityAtPull: Int, at now: Date) throws(PullPlanError) {
        let (planIndex, goalIndex) = try activeIndices(of: goalID)
        try markPulled(in: planIndex, goalIndex: goalIndex, pityAtPull: pityAtPull, at: now)
    }

    /// The S-rank at `pityAtPull` was off-banner: the pulls since the last one are spent as in `markPulled`, and the
    /// channel starts fresh with the next S-rank guaranteed. The goal stays. To preview, mark a copy of the planner.
    public mutating func markLost(goalID: UUID, pityAtPull: Int, at now: Date) throws(PullPlanError) {
        let (planIndex, goalIndex) = try activeIndices(of: goalID)
        let channel = plans[planIndex].goals[goalIndex].channel
        guard Self.canLose(from: pity(on: channel), on: channel) else { throw .lossNotPossible(channel) }
        let pullsSpent = try pullsToLand(at: pityAtPull, on: channel)
        land(pullsSpent, on: channel, leaving: GachaPity(pulls: 0, guaranteed: true), in: planIndex, at: now)
    }

    private mutating func markPulled(in planIndex: Int, goalIndex: Int, pityAtPull: Int, at now: Date)
        throws(PullPlanError) {
        let goal = plans[planIndex].goals[goalIndex]
        let pullsSpent = try pullsToLand(at: pityAtPull, on: goal.channel)
        let finalCashbackProbability = plans[planIndex].goals.count == 1
            ? try simulate().summary.cashbackProbability : nil
        var progress = land(pullsSpent, on: goal.channel, leaving: .fresh, in: planIndex, at: now)
        progress.completedGoals.append(goal)
        progress.landedPity = pityAtPull
        plans[planIndex].progress = progress
        plans[planIndex].goals.remove(at: goalIndex)
        if let finalCashbackProbability {
            let summary = PullGoalSummary.compact(progress.completedGoals) { agent in
                PublicCatalog.bundled.agent(agent)?.name ?? "Agent \(agent)"
            }
            archivePlan(id: plans[planIndex].id, at: now,
                        receipt: ArchivedPlanReceipt(completedAt: now, pullsSpent: progress.pullsSpent,
                                                     landedPity: pityAtPull, completedGoalsSummary: summary,
                                                     finalCashbackProbability: finalCashbackProbability))
        }
    }

    private func pullsToLand(at pityAtPull: Int, on channel: SignalChannel) throws(PullPlanError) -> Int {
        let current = pity(on: channel)
        let range = Self.markablePity(from: current, on: channel)
        guard range.contains(pityAtPull), (0..<range.upperBound).contains(current.pulls) else {
            throw .pityOutOfRange(channel)
        }
        return pityAtPull - current.pulls
    }

    /// What every S-rank does, won or lost: spends the pulls, resets the channel and counts the pulls to the plan.
    @discardableResult
    private mutating func land(_ pullsSpent: Int, on channel: SignalChannel, leaving next: GachaPity,
                               in planIndex: Int, at now: Date) -> SavedPullPlan.Progress {
        if let wallet {
            let available = cashbackEnabled ? wallet.totalLimitedPullsWithResidualSignal : wallet.limitedPulls
            let spent = min(pullsSpent, available)
            self.wallet = wallet.spending(limitedPulls: spent) ?? wallet
            walletSetAt = now
        }
        setPity(next, on: channel, at: now)
        var progress = plans[planIndex].progress ?? SavedPullPlan.Progress()
        progress.pullsSpent = min(progress.pullsSpent, Int.max - pullsSpent) + pullsSpent
        plans[planIndex].progress = progress
        plans[planIndex].updatedAt = now
        return progress
    }

    /// Whether the next S-rank on `channel` can be off-banner: the channel has a featured roll and no guarantee.
    public static func canLose(from current: GachaPity, on channel: SignalChannel,
                               engine: GachaProbabilityEngine = GachaProbabilityEngine()) -> Bool {
        !current.guaranteed && engine.model(for: channel).featuredRate < 1
    }

    /// The pity values a pull for `channel` can land on from `current`: one past it, up to hard pity.
    public static func markablePity(from current: GachaPity, on channel: SignalChannel,
                                    engine: GachaProbabilityEngine = GachaProbabilityEngine()) -> ClosedRange<Int> {
        let hard = engine.model(for: channel).hardPity
        return (min(max(0, current.pulls), hard - 1) + 1)...hard
    }

    private var activePlanIndex: Int? {
        guard let activePlanID else { return nil }
        return activePlanIndex(for: activePlanID)
    }

    private func activeIndices(of goalID: UUID) throws(PullPlanError) -> (plan: Int, goal: Int) {
        guard let planIndex = activePlanIndex,
              let goalIndex = plans[planIndex].goals.firstIndex(where: { $0.id == goalID })
        else { throw .goalNotQueued(goalID) }
        return (planIndex, goalIndex)
    }

    private func activePlanIndex(for id: UUID) -> Int? {
        plans.firstIndex { $0.id == id && $0.archivedAt == nil }
    }

    private mutating func selectFirstActivePlan() {
        activePlanID = plans.first { $0.archivedAt == nil }?.id
    }

    private mutating func ensureActivePlanIndex(at now: Date) -> Int {
        if let index = activePlanIndex { return index }
        let id = plans.contains { $0.id == Self.defaultPlanID } ? UUID() : Self.defaultPlanID
        let created = SavedPullPlan(id: id, name: Self.defaultPlanName, updatedAt: now)
        plans.append(created)
        activePlanID = created.id
        return plans.count - 1
    }
}

extension SavedPullPlan {
    public var isCompleted: Bool {
        archivedAt != nil && goals.isEmpty && (archiveReceipt?.landedPity ?? 0) > 0
    }
}

extension PullPlanner {
    /// Restore outstanding goals in place without changing the current wallet or pity.
    @discardableResult
    public mutating func restorePlan(_ id: UUID, at now: Date = Date()) -> Bool {
        guard let index = plans.firstIndex(where: { $0.id == id && $0.archivedAt != nil && !$0.goals.isEmpty })
        else { return false }
        plans[index].archivedAt = nil
        plans[index].archiveReceipt = nil
        plans[index].updatedAt = now
        return selectPlan(id)
    }

    @discardableResult
    public mutating func duplicatePlan(_ id: UUID, at now: Date = Date()) -> SavedPullPlan? {
        guard let plan = plans.first(where: { $0.id == id }) else { return nil }
        let goals = plan.isCompleted ? plan.completedGoals : plan.goals
        guard !plan.isCompleted || !goals.isEmpty else { return nil }
        return createPlan(name: "\(plan.name) Copy", goals: goals.map { $0.withID(UUID()) },
                          avatar: plan.isCompleted ? plan.avatar : .none, at: now)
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
        let engine = GachaProbabilityEngine()
        for (channel, entry) in pity where !(0..<engine.model(for: channel).hardPity).contains(entry.pity.pulls) {
            throw DecodingError.dataCorruptedError(forKey: .pity, in: c, debugDescription: "Pity outside channel range")
        }
        var seenIDs = Set<UUID>()
        let decodedPlans = try c.decodeIfPresent([SavedPullPlan].self, forKey: .plans)?.enumerated().map { index, plan in
            var plan = plan
            plan.id = SavedPullPlan.uniqueID(plan.id, at: index, seen: &seenIDs)
            return plan
        }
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
