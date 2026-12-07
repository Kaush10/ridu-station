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

    public init(snapshot: WatchStationSnapshot?) {
        self.snapshot = snapshot
    }

    /// Today's check-in is open and unsigned. Yesterday's dailies say nothing about today.
    public func offersClaim(at date: Date) -> Bool {
        guard let dailies = snapshot?.dailies, dailies.isCurrent(at: date) else { return false }
        return dailies.canClaimCheckIn && dailies.checkInSignedToday != true
    }

    /// Keeps whichever snapshot the iPhone read last, so a delayed context can't roll the Watch back.
    public mutating func receive(_ next: WatchStationSnapshot) -> [Effect] {
        if let snapshot, snapshot.syncedAt >= next.syncedAt { return [] }
        snapshot = next
        if claim != .sending { claim = .ready }
        return [.persist(next)]
    }

    /// False when there's nothing to claim or a claim is already on its way.
    public mutating func startClaim(at date: Date) -> Bool {
        guard claim != .sending, offersClaim(at: date) else { return false }
        claim = .sending
        return true
    }

    /// The iPhone's answer, or nil when it couldn't be reached.
    public mutating func finishClaim(_ result: WatchCommandResult?) -> [Effect] {
        guard claim == .sending else { return [] }
        switch result {
        case .claimed(let signed), .alreadyClaimed(let signed):
            snapshot = signed
            claim = .claimed
            return [.persist(signed), .haptic(success: true)]
        case .requiresPhone(let reason): claim = .failed(reason)
        case .failed(let message): claim = .failed(message)
        case nil: claim = .failed(Self.unreachable)
        }
        return [.haptic(success: false)]
    }
}
