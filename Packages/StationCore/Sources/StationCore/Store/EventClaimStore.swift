import Foundation

public struct EventClaimStore: Hashable, Codable, Sendable {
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

    public init() {
        byUID = [:]
    }

    public func claimedEventIDs(of uid: GameUID) -> Set<String> {
        byUID[uid]?.claimedEventIDs ?? []
    }

    public func isClaimed(_ event: GameEvent, by uid: GameUID) -> Bool {
        claimedEventIDs(of: uid).contains(event.id)
    }

    public mutating func setClaimed(_ claimed: Bool, eventID: String, for uid: GameUID) {
        if claimed {
            byUID[uid, default: Claims()].claimedEventIDs.insert(eventID)
        } else {
            byUID[uid]?.claimedEventIDs.remove(eventID)
        }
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
        return merged
    }
}
