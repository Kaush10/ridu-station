import Foundation

public struct EventClaimStore: Hashable, Sendable {
    public struct RedeemedCode: Hashable, Codable, Sendable {
        public enum Outcome: String, Hashable, Codable, Sendable {
            case redeemed
            case alreadyRedeemed
            case expired
            case invalid
            case ineligible

            public init?(_ answer: CodeRedemption.Answer) {
                switch answer {
                case .redeemed: self = .redeemed
                case .alreadyRedeemed: self = .alreadyRedeemed
                case .expired: self = .expired
                case .invalid: self = .invalid
                case .ineligible: self = .ineligible
                case .rateLimited, .captchaRequired, .sessionExpired, .failed: return nil
                }
            }
        }

        public let code: CodeRedemption.Code
        public let at: Date
        public let outcome: Outcome
    }

    struct Claims: Hashable, Codable, Sendable {
        var claimedEventIDs: Set<String> = []
        var notoriousHunt: NotoriousHuntWeek?
        var redeemedCodes: Set<RedeemedCode> = []

        init(claimedEventIDs: Set<String> = [], notoriousHunt: NotoriousHuntWeek? = nil,
             redeemedCodes: Set<RedeemedCode> = []) {
            self.claimedEventIDs = claimedEventIDs
            self.notoriousHunt = notoriousHunt
            self.redeemedCodes = redeemedCodes
        }

        private enum CodingKeys: String, CodingKey {
            case claimedEventIDs, notoriousHunt, redeemedCodes
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            claimedEventIDs = try c.decodeIfPresent(Set<String>.self, forKey: .claimedEventIDs) ?? []
            notoriousHunt = try c.decodeIfPresent(NotoriousHuntWeek.self, forKey: .notoriousHunt)
            redeemedCodes = try c.decodeIfPresent(Set<RedeemedCode>.self, forKey: .redeemedCodes) ?? []
        }

        func merging(_ other: Claims) -> Claims {
            var merged = self
            merged.claimedEventIDs.formUnion(other.claimedEventIDs)
            merged.redeemedCodes.formUnion(other.redeemedCodes)
            merged.notoriousHunt = switch (notoriousHunt, other.notoriousHunt) {
            case let (local?, incoming?) where incoming.week > local.week: incoming
            case let (local?, incoming?) where incoming.week == local.week && incoming.clears > local.clears: incoming
            case let (local, incoming): local ?? incoming
            }
            return merged
        }
    }

    private var byUID: [GameUID: Claims]
    private var guestClaimedEventIDs: Set<String>

    public init() {
        byUID = [:]
        guestClaimedEventIDs = []
    }

    public func claimedEventIDs(of uid: GameUID?) -> Set<String> {
        uid.map { byUID[$0]?.claimedEventIDs ?? [] } ?? guestClaimedEventIDs
    }

    public func isClaimed(_ event: GameEvent, by uid: GameUID?) -> Bool {
        claimedEventIDs(of: uid).contains(event.id)
    }

    public mutating func setClaimed(_ claimed: Bool, eventID: String, for uid: GameUID?) {
        if let uid {
            if claimed {
                byUID[uid, default: Claims()].claimedEventIDs.insert(eventID)
            } else {
                byUID[uid]?.claimedEventIDs.remove(eventID)
            }
        } else if claimed {
            guestClaimedEventIDs.insert(eventID)
        } else {
            guestClaimedEventIDs.remove(eventID)
        }
    }

    /// Merges local guest event claims into `uid` without discarding existing UID claims.
    public mutating func absorbGuest(into uid: GameUID) {
        guard !guestClaimedEventIDs.isEmpty else { return }
        byUID[uid, default: Claims()].claimedEventIDs.formUnion(guestClaimedEventIDs)
        guestClaimedEventIDs.removeAll()
    }

    func notoriousHunt(of uid: GameUID, at now: Date, clock: GameClock) -> NotoriousHuntWeek {
        byUID[uid]?.notoriousHunt?.rolled(to: now, clock: clock) ?? .fresh(at: now, clock: clock)
    }

    mutating func setNotoriousHuntClears(_ clears: Int, for uid: GameUID, at now: Date,
                                         clock: GameClock) throws(PublicArchiveError) {
        guard let hunt = NotoriousHuntWeek(week: clock.week(containing: now), clears: clears) else {
            throw .huntClearsOutOfRange(clears)
        }
        byUID[uid, default: Claims()].notoriousHunt = hunt
    }

    func storedNotoriousHunt(of uid: GameUID) -> NotoriousHuntWeek? {
        byUID[uid]?.notoriousHunt
    }

    @discardableResult
    public mutating func logRedemption(of code: CodeRedemption.Code, answer: CodeRedemption.Answer, at time: Date,
                                       for uid: GameUID) -> Bool {
        guard let outcome = RedeemedCode.Outcome(answer) else { return false }
        byUID[uid, default: Claims()].redeemedCodes.insert(RedeemedCode(code: code, at: time, outcome: outcome))
        return true
    }

    public func redemptions(of uid: GameUID) -> [RedeemedCode] {
        (byUID[uid]?.redeemedCodes ?? []).sorted { ($0.at, $0.code.rawValue) < ($1.at, $1.code.rawValue) }
    }

    public func settledCodes(of uid: GameUID) -> Set<CodeRedemption.Code> {
        Set((byUID[uid]?.redeemedCodes ?? []).map(\.code))
    }

    func merging(_ other: EventClaimStore) -> EventClaimStore {
        var merged = self
        merged.byUID.merge(other.byUID) { $0.merging($1) }
        merged.guestClaimedEventIDs.formUnion(other.guestClaimedEventIDs)
        return merged
    }
}

extension EventClaimStore: Codable {
    private enum CodingKeys: String, CodingKey { case byUID, guestClaimedEventIDs }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        byUID = try c.decode([GameUID: Claims].self, forKey: .byUID)
        guestClaimedEventIDs = try c.decodeIfPresent(Set<String>.self, forKey: .guestClaimedEventIDs) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(byUID, forKey: .byUID)
        if !guestClaimedEventIDs.isEmpty {
            try c.encode(guestClaimedEventIDs, forKey: .guestClaimedEventIDs)
        }
    }
}
