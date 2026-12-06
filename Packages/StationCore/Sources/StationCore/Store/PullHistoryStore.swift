import Foundation

public struct PullHistoryStore: Hashable, Codable, Sendable {
    private var histories: [GameUID: PullHistory]
    private var syncDates: [GameUID: Date]?

    public init() {
        histories = [:]
    }

    public func history(of uid: GameUID) -> PullHistory {
        histories[uid] ?? PullHistory()
    }

    @discardableResult
    public mutating func merge(_ imported: [PullRecord], for uid: GameUID) -> Int {
        let before = history(of: uid)
        let after = before.merging(imported)
        histories[uid] = after
        return after.records.count - before.records.count
    }

    public func lastSyncedAt(for uid: GameUID) -> Date? { syncDates?[uid] }

    public mutating func recordSync(for uid: GameUID, at date: Date) {
        var dates = syncDates ?? [:]
        dates[uid] = max(dates[uid] ?? date, date)
        syncDates = dates
    }

    func merging(_ other: PullHistoryStore) -> PullHistoryStore {
        var merged = self
        merged.histories.merge(other.histories) { $0.merging($1.records) }
        for (uid, date) in other.syncDates ?? [:] { merged.recordSync(for: uid, at: date) }
        return merged
    }
}

public struct PullPlanStore: Hashable, Sendable {
    private var plans: [GameUID: PullPlanner]
    private var guest: PullPlanner?

    public init() {
        plans = [:]
        guest = nil
    }

    /// The UID's planner, or the local guest scratchpad when `uid` is nil.
    public func planner(of uid: GameUID?) -> PullPlanner {
        uid.map { plans[$0] ?? PullPlanner() } ?? (guest ?? PullPlanner())
    }

    public mutating func update<Failure: Error>(for uid: GameUID?, _ change: (inout PullPlanner) throws(Failure) -> Void)
        throws(Failure) {
        var planner = planner(of: uid)
        try change(&planner)
        if let uid {
            plans[uid] = planner
        } else {
            guest = planner == PullPlanner() ? nil : planner
        }
    }

    /// Hands the local guest planner off to `uid` without overwriting existing non-empty UID data.
    public mutating func absorbGuest(into uid: GameUID) {
        guard let guestPlan = guest else { return }
        if guestPlan != PullPlanner(), plans[uid] == nil || plans[uid] == PullPlanner() {
            plans[uid] = guestPlan
        }
        guest = nil
    }

    func merging(_ other: PullPlanStore) -> PullPlanStore {
        var merged = self
        merged.plans.merge(other.plans) { local, _ in local }
        merged.guest = guest ?? other.guest
        return merged
    }
}

extension PullPlanStore: Codable {
    private enum CodingKeys: String, CodingKey { case plans, guest }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        plans = try c.decode([GameUID: PullPlanner].self, forKey: .plans)
        guest = try c.decodeIfPresent(PullPlanner.self, forKey: .guest)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(plans, forKey: .plans)
        try c.encodeIfPresent(guest, forKey: .guest)
    }
}
