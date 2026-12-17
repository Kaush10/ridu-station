import Foundation

public struct InterKnotMembershipHistory: Codable, Hashable, Sendable {
    public enum Claim: Int, Codable, Hashable, Sendable {
        case unverified
        case unclaimed
        case claimed

        static func strongest(_ first: Self, _ second: Self) -> Self {
            first.rawValue >= second.rawValue ? first : second
        }
    }

    public struct Renewal: Hashable, Sendable {
        public let observedOn: GameDay
        public let lastClaimDay: GameDay
        public let addedDays: Int
    }

    /// A membership adds 30 days. A 25-day minimum tolerates up to five days of delayed
    /// observation after the previous pass expired, or a shortened apparent extension.
    public static let minimumRenewalJumpDays = 25

    private struct Account: Codable, Hashable, Sendable {
        var firstReadAt: Date
        var claims: [GameDay: Claim] = [:]
        // First sighting of each distinct expiry, independent of when its snapshot arrived locally.
        var expiryReads: [GameDay: Date] = [:]

        init(firstReadAt: Date, claims: [GameDay: Claim] = [:], expiryReads: [GameDay: Date] = [:]) {
            self.firstReadAt = firstReadAt
            self.claims = claims
            self.expiryReads = expiryReads
        }

        private enum CodingKeys: String, CodingKey { case firstReadAt, claims, expiryReads }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            firstReadAt = try c.decode(Date.self, forKey: .firstReadAt)
            claims = try c.decodeIfPresent([GameDay: Claim].self, forKey: .claims) ?? [:]
            expiryReads = try c.decodeIfPresent([GameDay: Date].self, forKey: .expiryReads) ?? [:]
        }

        mutating func record(_ snapshot: TodaySnapshot, clock: GameClock) {
            firstReadAt = min(firstReadAt, snapshot.readAt)
            let card = snapshot.memberCard
            guard let expiresAt = card.expiresAt else { return }
            let day = clock.day(containing: snapshot.readAt)
            let claim = InterKnotMembershipHistory.claim(from: card.claimedToday)
            claims[day] = claims[day].map { Claim.strongest($0, claim) } ?? claim

            let expiry = InterKnotMembershipHistory.firstInactiveDay(expiresAt: expiresAt, clock: clock)
            expiryReads[expiry] = min(expiryReads[expiry] ?? snapshot.readAt, snapshot.readAt)
        }
    }

    private var accounts: [GameUID: Account] = [:]

    public init() {}

    public func firstObservedDay(for uid: GameUID, clock: GameClock) -> GameDay? {
        accounts[uid].map { clock.day(containing: $0.firstReadAt) }
    }

    public func claim(for uid: GameUID, on day: GameDay) -> Claim? {
        accounts[uid]?.claims[day]
    }

    public func renewals(for uid: GameUID, clock: GameClock) -> [Renewal] {
        guard let account = accounts[uid] else { return [] }
        let reads = account.expiryReads.sorted { first, second in
            if first.value == second.value { return first.key > second.key }
            return first.value < second.value
        }
        var furthestExpiry: GameDay?
        var result: [Renewal] = []
        for (expiry, readAt) in reads {
            let observedOn = clock.day(containing: readAt)
            if let furthestExpiry, expiry <= furthestExpiry { continue }
            let baseline = max(furthestExpiry ?? observedOn, observedOn)
            let addedDays = expiry.index - baseline.index
            if (furthestExpiry != nil || readAt > account.firstReadAt), addedDays >= Self.minimumRenewalJumpDays {
                result.append(Renewal(observedOn: observedOn, lastClaimDay: expiry.adding(days: -1),
                                      addedDays: addedDays))
            }
            furthestExpiry = expiry
        }
        return result
    }

    mutating func record(_ snapshot: TodaySnapshot, clock: GameClock) {
        accounts[snapshot.uid, default: Account(firstReadAt: snapshot.readAt)].record(snapshot, clock: clock)
    }

    func merging(_ other: Self) -> Self {
        var merged = self
        merged.accounts.merge(other.accounts) { local, incoming in
            var account = local
            account.firstReadAt = min(local.firstReadAt, incoming.firstReadAt)
            account.claims.merge(incoming.claims, uniquingKeysWith: Claim.strongest)
            account.expiryReads.merge(incoming.expiryReads, uniquingKeysWith: min)
            return account
        }
        return merged
    }

    func projection(for snapshot: TodaySnapshot, clock: GameClock, at now: Date) -> InterKnotPassProjection? {
        guard snapshot.readAt <= now, snapshot.interKnotPass.isActive(at: now),
              let expiresAt = snapshot.memberCard.expiresAt else { return nil }
        let today = clock.day(containing: now)
        var claims = accounts[snapshot.uid]?.claims ?? [:]
        if clock.day(containing: snapshot.readAt) == today {
            let observed = Self.claim(from: snapshot.memberCard.claimedToday)
            if claims[today].map({ Claim.strongest($0, observed) != $0 }) ?? true {
                claims[today] = observed
            }
        }
        let finalClaimDay = Self.firstInactiveDay(expiresAt: expiresAt, clock: clock).adding(days: -1)
        return InterKnotPassProjection(today: today, firstObservedDay: firstObservedDay(for: snapshot.uid, clock: clock),
                                       finalClaimDay: max(finalClaimDay, today), claims: claims)
    }

    private static func claim(from value: Bool?) -> Claim {
        switch value {
        case true?: .claimed
        case false?: .unclaimed
        case nil: .unverified
        }
    }

    /// The expiry game day still offers a claim when expiry falls after its reset. An expiry within a minute of the
    /// reset is the reset: HoYoLAB sends whole seconds left, and the read is stamped once the answer arrives.
    private static func firstInactiveDay(expiresAt: Date, clock: GameClock) -> GameDay {
        let day = clock.day(containing: expiresAt.addingTimeInterval(-60)).adding(days: 1)
        // This day is saved, and the archive can't read back one past the last it supports.
        return min(day, GameClock.supportedDays.upperBound)
    }
}
