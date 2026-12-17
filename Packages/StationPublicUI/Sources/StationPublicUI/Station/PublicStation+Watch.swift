import Foundation
import StationCore

nonisolated struct WatchOffer: Sendable {
    let snapshot: WatchStationSnapshot
    let eventsKnown: Bool
    let isLinked: Bool
}

nonisolated enum WatchClaim: Hashable {
    case claimed
    case alreadyClaimed
    case accountMismatch
    case requiresPhone(String)
    case failed(String)

    init(_ error: HoYoLABError) {
        self = switch error {
        case .sessionExpired: .requiresPhone("Sign in again on iPhone")
        case .captchaRequired: .requiresPhone("Verify on iPhone")
        case .chroniclePrivate: .requiresPhone("Open on iPhone")
        case .offline, .rateLimited, .maintenance, .httpError: .requiresPhone("HoYoLAB isn't reachable")
        case .decodeError, .cancelled: .failed("Check-in didn't finish")
        }
    }
}

extension PublicStation {
    /// Nil until the archive is open and while HoYoLAB reads are in flight, so the Watch never gets half a refresh.
    var watchOffer: WatchOffer? {
        // Read `inputs` first: `store` is unobserved, so returning before this would never be re-evaluated.
        let inputs = inputs
        guard store != nil, !inputs.isReading else { return nil }
        return currentWatchOffer
    }

    var currentWatchOffer: WatchOffer {
        WatchOffer(snapshot: .build(from: inputs), eventsKnown: inputs.events != nil, isLinked: inputs.account.isLinked)
    }

    func claimDailyCheckInForWatch(uid: GameUID) async -> WatchClaim {
        await openArchiveIfNeeded()
        tick()
        guard inputs.account.isLinked else { return .requiresPhone("Sign in on iPhone") }
        guard inputs.uid == uid else { return .accountMismatch }
        if inputs.checkIn?.signedToday == true { return .alreadyClaimed }
        switch inputs.gate {
        case .paused(let error, _): return WatchClaim(error)
        case .retryLater(let error, _) where !inputs.gate.allowsBackgroundRead(at: services.now()):
            return WatchClaim(error)
        case .open, .retryLater: break
        }
        guard checkInAction != .signing else { return .failed("Check-in already running") }
        let outcome = await performCheckIn()
        guard inputs.uid == uid else { return .accountMismatch }
        switch outcome {
        case .signed: return .claimed
        case .alreadySigned: return .alreadyClaimed
        case nil:
            if case .failed(let error) = checkInAction { return WatchClaim(error) }
            return .failed("Check-in didn't finish")
        }
    }
}

extension WatchStationSnapshot {
    static func build(from inputs: PublicInputs) -> WatchStationSnapshot {
        let now = inputs.now
        let clock = inputs.clock
        let today = inputs.today
        let canClaim = inputs.account.isLinked && inputs.gate.allowsBackgroundRead(at: now)
            && inputs.checkIn?.signedToday != true
        var snapshot = WatchStationSnapshot(
            syncedAt: now,
            proxyName: inputs.account.role?.nickname,
            region: inputs.region,
            battery: today.map { Battery($0.battery, observedAt: $0.readAt) },
            dailies: today.map { today in
                Dailies(engagementCurrent: today.engagement.current, engagementMax: today.engagement.max,
                        scratchCard: today.scratchCard, videoStore: today.videoStore,
                        checkInSignedToday: inputs.checkIn?.signedToday, canClaimCheckIn: canClaim,
                        interKnotDaysLeft: today.interKnotPass.daysLeft(at: now),
                        interKnotClaimedToday: today.memberCard.claimedToday,
                        resetsAt: clock.nextDailyReset(after: today.readAt))
            },
            weeklies: Weeklies(
                riduWeekly: today?.riduWeekly, lostVoidBounty: today?.lostVoidBounty,
                notoriousHuntClears: inputs.uid.flatMap { try? inputs.archive.notoriousHunt(of: $0, at: now).clears },
                weeklyResetsAt: inputs.uid.map { _ in clock.nextWeeklyReset(after: now) }),
            timers: deadlines(from: inputs),
            uid: inputs.uid)
        snapshot.results = inputs.uid.flatMap { PublicWidgetSnapshot.results(of: $0, in: inputs.archive) }
        if case .paused = inputs.gate { snapshot.isEstimate = true }
        #if RIDU_PAID_PASS && os(iOS)
        snapshot.finishesUnlocked = StationIconStore.shared.craft.collections.contains(.finishes)
        #else
        snapshot.finishesUnlocked = false
        #endif
        return snapshot
    }

    private static func deadlines(from inputs: PublicInputs) -> [Deadline] {
        let open = inputs.openEndgame
        let shiyu = open.lazy.compactMap { cycle -> Deadline? in
            guard case .shiyuDefense(let outcome) = cycle.mode else { return nil }
            return Deadline(kind: .shiyuDefense(cycle.isTracked ? outcome : nil), title: "Shiyu Defense",
                            closesAt: cycle.closes)
        }.first
        let assault = open.lazy.compactMap { cycle -> Deadline? in
            guard case .deadlyAssault(let stars, _) = cycle.mode else { return nil }
            return Deadline(kind: .deadlyAssault(stars: cycle.isTracked ? stars : nil, maxStars: AssaultCycle.maxStars),
                            title: "Deadly Assault", closesAt: cycle.closes)
        }.first
        let drops = inputs.activeDoubleDrops.map(inputs.row).sorted { $0.ends < $1.ends }
            .map { Deadline(kind: .doubleDrop, title: $0.name, closesAt: $0.ends) }
        return [shiyu, assault].compactMap { $0 } + drops.prefix(eventLimit)
    }
}
