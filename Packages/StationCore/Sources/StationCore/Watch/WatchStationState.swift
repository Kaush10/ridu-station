import Foundation

/// What the Watch app shows, and where its one action, the daily check-in, stands.
public struct WatchStationState: Hashable, Sendable {
    public enum Claim: Hashable, Sendable {
        case ready
        case sending
        case claimed
        /// The reason to show, such as "Open on iPhone".
        case failed(String)
    }

    /// What the app does after a change.
    public enum Effect: Hashable, Sendable {
        /// Save to the App Group and reload the complications.
        case persist(WatchStationSnapshot)
        case haptic(success: Bool)
    }

    public static let unreachable = "Open on iPhone"

    public private(set) var snapshot: WatchStationSnapshot?
    public private(set) var claim = Claim.ready
    private var pendingClaimID: UUID?

    public init(snapshot: WatchStationSnapshot?) {
        self.snapshot = snapshot
    }

    /// Today's check-in is open and unsigned. Yesterday's dailies say nothing about today.
    public func offersClaim(at date: Date) -> Bool {
        guard let snapshot, snapshot.uid != nil, let dailies = snapshot.dailies, dailies.isCurrent(at: date) else {
            return false
        }
        return dailies.canClaimCheckIn && dailies.checkInSignedToday != true
    }

    /// Orders snapshots by phone revision, using sync time only before either side has sent a revision.
    public mutating func receive(_ next: WatchStationSnapshot) -> [Effect] {
        if let snapshot {
            switch (snapshot.revision, next.revision) {
            case (let current?, let incoming?) where current >= incoming: return []
            case (_?, nil): return []
            case (nil, nil) where snapshot.syncedAt >= next.syncedAt: return []
            default: break
            }
        }
        if snapshot?.uid != next.uid { pendingClaimID = nil }
        snapshot = next
        if pendingClaimID == nil { claim = .ready }
        return [.persist(next)]
    }

    public mutating func startClaim(for uid: GameUID, at date: Date, requestID: UUID) -> Bool {
        guard snapshot?.uid == uid, claim != .sending, offersClaim(at: date) else { return false }
        pendingClaimID = requestID
        claim = .sending
        return true
    }

    /// The iPhone's answer, or nil when it couldn't be reached.
    public mutating func finishClaim(_ result: WatchCommandResult?, requestID: UUID) -> [Effect] {
        guard pendingClaimID == requestID else { return [] }
        pendingClaimID = nil
        let reply: WatchCommandResult?
        if let signed = result?.snapshot, signed.uid != snapshot?.uid {
            reply = .accountMismatch
        } else {
            reply = result
        }
        switch reply {
        case .claimed(let signed), .alreadyClaimed(let signed):
            let effects = receive(signed)
            claim = snapshot?.dailies?.checkInSignedToday == true ? .claimed : .ready
            return effects + [.haptic(success: true)]
        case .accountMismatch: claim = .failed("Account changed. Sync with iPhone")
        case .requiresPhone(let reason): claim = .failed(reason)
        case .failed(let message): claim = .failed(message)
        case nil: claim = .failed(Self.unreachable)
        }
        return [.haptic(success: false)]
    }
}
