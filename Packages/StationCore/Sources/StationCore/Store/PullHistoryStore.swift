import Foundation

public struct PullHistoryStore: Hashable, Codable, Sendable {
    private var histories: [GameUID: PullHistory]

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

    func merging(_ other: PullHistoryStore) -> PullHistoryStore {
        var merged = self
        merged.histories.merge(other.histories) { $0.merging($1.records) }
        return merged
    }
}

public struct PullPlanStore: Hashable, Codable, Sendable {
    private var plans: [GameUID: PullPlanner]

    public init() {
        plans = [:]
    }

    /// The UID's planner, empty until the player sets something.
    public func planner(of uid: GameUID) -> PullPlanner {
        plans[uid] ?? PullPlanner()
    }

    public mutating func update<Failure: Error>(for uid: GameUID, _ change: (inout PullPlanner) throws(Failure) -> Void)
        throws(Failure) {
        var planner = planner(of: uid)
        try change(&planner)
        plans[uid] = planner
    }

    func merging(_ other: PullPlanStore) -> PullPlanStore {
        var merged = self
        merged.plans.merge(other.plans) { local, _ in local }
        return merged
    }
}
