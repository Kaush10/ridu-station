import Foundation

public struct PullHistoryStore: Hashable, Codable, Sendable {
    private var histories: [GameUID: PullHistory]
    private var syncDates: [GameUID: Date]?
    private var pityEvidence: [GameUID: [SignalChannel: SignalSearchImporter.PityEvidence]]?

    public init() {
        histories = [:]
    }

    public func history(of uid: GameUID) -> PullHistory {
        histories[uid] ?? PullHistory()
    }

    var rawHistories: [GameUID: PullHistory] { histories }

    var totalRecordCount: Int {
        histories.values.reduce(0) { $0 &+ $1.records.count }
    }

    mutating func setDecodedHistories(_ decoded: [GameUID: PullHistory]) {
        histories = decoded
    }

    @discardableResult
    public mutating func merge(_ imported: [PullRecord], for uid: GameUID) -> Int {
        let merged = history(of: uid).merge(PullHistory(records: imported))
        histories[uid] = merged.history
        return merged.added.count
    }

    /// Whether a file disagrees with a saved pull, or adds one inside a streak HoYo sent without a break.
    /// That streak is complete, so the extra pull would overcount pity.
    public func conflicts(with imported: [PullRecord], for uid: GameUID) -> Bool {
        let merged = history(of: uid).merge(PullHistory(records: imported))
        if merged.contradictsSaved { return true }
        guard !merged.added.isEmpty else { return false }
        if merged.history.reversesTime(around: merged.added) { return true }
        let streaks = pityEvidence?[uid] ?? [:]
        return merged.added.contains { record in
            guard let streak = streaks[record.channel] else { return false }
            return streak.sRank < record.id && record.id < streak.newest
        }
    }

    public func lastSyncedAt(for uid: GameUID) -> Date? { syncDates?[uid] }

    public func pityEvidence(on channel: SignalChannel, for uid: GameUID) -> SignalSearchImporter.PityEvidence? {
        pityEvidence?[uid]?[channel]
    }

    public mutating func recordSync(for uid: GameUID, at date: Date, now: Date = .distantFuture) {
        var dates = syncDates ?? [:]
        guard dates[uid].map({ $0 < date || $0 > now }) != false else { return }
        dates[uid] = date
        syncDates = dates
        pityEvidence?[uid] = nil
    }

    public mutating func recordImport(for uid: GameUID, at date: Date,
                                      pityEvidence: [SignalChannel: SignalSearchImporter.PityEvidence],
                                      now: Date = .distantFuture) {
        let last = lastSyncedAt(for: uid)
        guard date.replacesRead(at: last, now: now) else { return }
        var evidence = pityEvidence
        // A quiet channel's last S-rank ages out of HoYo's log. The saved streak is still whole when this read reaches
        // back to the last one, because no pull can be missing between them.
        if let last, let region = uid.region,
           (SignalSearchImporter.keptSince(date, on: region)...date).contains(last) {
            evidence.merge(self.pityEvidence?[uid] ?? [:]) { served, _ in served }
        }
        recordSync(for: uid, at: date, now: now)
        setPityEvidence(evidence, for: uid)
    }

    private mutating func setPityEvidence(_ evidence: [SignalChannel: SignalSearchImporter.PityEvidence],
                                          for uid: GameUID) {
        var evidenceByUID = pityEvidence ?? [:]
        evidenceByUID[uid] = evidence
        pityEvidence = evidenceByUID
    }

    public func verifiedPity(on channel: SignalChannel, for uid: GameUID, standardPool: StandardPool) -> GachaPity? {
        guard let evidence = pityEvidence?[uid]?[channel],
              evidence.pullsSinceS < GachaProbabilityEngine().model(for: channel).hardPity else { return nil }
        let all = history(of: uid).records
        var lastMatch: PullRecord?
        var lastS: PullRecord?
        var pullsSinceS = 0
        for record in all.reversed() where record.channel == channel {
            if lastMatch == nil {
                guard record.id == evidence.newest else { return nil }
                lastMatch = record
            }
            if record.rarity == .s {
                lastS = record
                break
            }
            pullsSinceS &+= 1
        }
        guard let reset = lastS, reset.id == evidence.sRank, pullsSinceS == evidence.pullsSinceS,
              evidence.sRankItemID.map({ $0 == reset.itemID }) != false else { return nil }
        let guaranteed: Bool
        switch channel {
        case .exclusive:
            guard !standardPool.agents.isEmpty else { return nil }
            guaranteed = standardPool.itemIDs.contains(reset.itemID)
        case .wEngine:
            guard !standardPool.wEngines.isEmpty else { return nil }
            guaranteed = standardPool.itemIDs.contains(reset.itemID)
        case .stable, .bangboo:
            guaranteed = false
        }
        return GachaPity(pulls: evidence.pullsSinceS, guaranteed: guaranteed)
    }

    func merging(_ other: PullHistoryStore) -> PullHistoryStore {
        var merged = self
        merged.histories.merge(other.histories) { local, incoming in
            local == incoming ? local : local.merge(incoming).history
        }
        for (uid, date) in other.syncDates ?? [:] {
            let previous = merged.lastSyncedAt(for: uid)
            if previous.map({ date > $0 }) ?? true {
                merged.recordSync(for: uid, at: date)
                if let evidence = other.pityEvidence?[uid] { merged.setPityEvidence(evidence, for: uid) }
            } else if previous == date, let incoming = other.pityEvidence?[uid], !incoming.isEmpty {
                let local = merged.pityEvidence?[uid] ?? [:]
                merged.setPityEvidence(local.merging(incoming) { saved, _ in saved }, for: uid)
            }
        }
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

    /// Adds guest plans to the UID's planner, keeping the UID's active selection.
    public mutating func absorbGuest(into uid: GameUID) {
        guard let guestPlan = guest else { return }
        plans[uid] = planner(of: uid).merging(guestPlan)
        guest = nil
    }

    func merging(_ other: PullPlanStore) -> PullPlanStore {
        var merged = self
        merged.plans.merge(other.plans) { $0.merging($1) }
        if let incoming = other.guest {
            merged.guest = planner(of: nil).merging(incoming)
        }
        return merged
    }

    func containsSavedPlans(from other: PullPlanStore) -> Bool {
        other.plans.allSatisfy { uid, planner in self.planner(of: uid).containsSavedPlans(from: planner) }
            && (other.guest.map { planner(of: nil).containsSavedPlans(from: $0) } ?? true)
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
