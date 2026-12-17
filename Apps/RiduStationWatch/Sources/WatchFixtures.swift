#if DEBUG
import Foundation
import StationCore

/// Launch states for Simulator QA without a paired iPhone: `RIDU_WATCH_FIXTURE=unclaimed|offline|claimed|capped|empty`,
/// optionally opened on `RIDU_WATCH_PAGE=today|weeklies|endgame`.
enum WatchFixture: String {
    case unclaimed, offline, claimed, capped, empty

    static var requested: WatchFixture? {
        ProcessInfo.processInfo.environment["RIDU_WATCH_FIXTURE"].flatMap(WatchFixture.init(rawValue:))
    }

    typealias Snapshot = WatchStationSnapshot
    private static let uid = GameUID(rawValue: "1000000001")!

    func snapshot(at now: Date, signed: Bool = false) -> Snapshot? {
        let readAt = now.addingTimeInterval(-4 * 60)
        let charge = TimeInterval(BatteryReading.secondsPerCharge)
        let day: TimeInterval = 86_400
        switch self {
        case .empty:
            return nil
        case .unclaimed, .offline:
            return Snapshot(
                syncedAt: signed ? now : readAt, proxyName: "Proxy", region: .america,
                battery: .init(current: 184, max: 240, fullAt: readAt.addingTimeInterval(56 * charge), observedAt: readAt),
                dailies: .init(engagementCurrent: 320, engagementMax: 400, scratchCard: .available,
                               videoStore: .revenueReady, checkInSignedToday: signed, canClaimCheckIn: !signed,
                               interKnotDaysLeft: 12, interKnotClaimedToday: false,
                               resetsAt: now.addingTimeInterval(9 * 3600)),
                weeklies: weeklies(ridu: 700, bounty: 2, hunt: 1, resetsAt: now.addingTimeInterval(2 * day + 4 * 3600)),
                timers: [
                    .init(kind: .shiyuDefense(.reached(frontier: 4)), title: "Shiyu Defense",
                          closesAt: now.addingTimeInterval(28 * 3600 + 20 * 60)),
                    .init(kind: .deadlyAssault(stars: 6, maxStars: 9), title: "Deadly Assault",
                          closesAt: now.addingTimeInterval(3 * day + 5 * 3600)),
                    .init(kind: .doubleDrop, title: "Rally Commission Drops", closesAt: now.addingTimeInterval(2 * day + 6 * 3600)),
                    .init(kind: .event, title: "Riverside Market Fair", closesAt: now.addingTimeInterval(6 * day)),
                ], uid: Self.uid, revision: signed ? 2 : 1)
        case .claimed:
            return Snapshot(
                syncedAt: readAt, proxyName: "Proxy", region: .america,
                battery: .init(current: 232, max: 240, fullAt: readAt.addingTimeInterval(8 * charge), observedAt: readAt),
                dailies: .init(engagementCurrent: 400, engagementMax: 400, scratchCard: .scratched, videoStore: .running,
                               checkInSignedToday: true, canClaimCheckIn: false, interKnotDaysLeft: 0,
                               interKnotClaimedToday: true, resetsAt: now.addingTimeInterval(5 * 3600)),
                weeklies: weeklies(ridu: 1300, bounty: 4, hunt: 3, resetsAt: now.addingTimeInterval(5 * 3600)),
                timers: [
                    .init(kind: .shiyuDefense(.notAttempted), title: "Shiyu Defense",
                          closesAt: now.addingTimeInterval(17 * 3600 + 40 * 60)),
                    .init(kind: .deadlyAssault(stars: 9, maxStars: 9), title: "Deadly Assault",
                          closesAt: now.addingTimeInterval(day + 2 * 3600)),
                ], uid: Self.uid, revision: 1)
        case .capped:
            return Snapshot(
                syncedAt: readAt.addingTimeInterval(-3 * 3600), proxyName: "Proxy", region: .america,
                battery: .init(current: 252, max: 240, fullAt: nil, observedAt: readAt),
                dailies: .init(engagementCurrent: 260, engagementMax: 400, scratchCard: .available, videoStore: .closed,
                               checkInSignedToday: true, canClaimCheckIn: false, interKnotDaysLeft: 3,
                               interKnotClaimedToday: false, resetsAt: now.addingTimeInterval(14 * 3600)),
                weeklies: weeklies(ridu: 200, bounty: 0, hunt: 0, resetsAt: now.addingTimeInterval(6 * day)),
                timers: [
                    .init(kind: .shiyuDefense(.cleared(rating: .sPlus, frontier: 7, score: 412)), title: "Shiyu Defense",
                          closesAt: now.addingTimeInterval(9 * day)),
                ], uid: Self.uid, revision: 1)
        }
    }

    /// What the iPhone answers a claim with.
    func reply(at now: Date) -> WatchCommandResult? {
        switch self {
        case .offline: nil
        case .unclaimed: snapshot(at: now, signed: true).map(WatchCommandResult.claimed)
        case .claimed, .capped, .empty: .requiresPhone(reason: "Open on iPhone")
        }
    }

    private func weeklies(ridu: Int, bounty: Int, hunt: Int, resetsAt: Date) -> Snapshot.Weeklies {
        .init(riduWeekly: .init(meter: .init(current: ridu, max: 1300), resetsAt: resetsAt),
              lostVoidBounty: .init(meter: .init(current: bounty, max: 4), resetsAt: resetsAt),
              notoriousHuntClears: hunt, weeklyResetsAt: resetsAt)
    }
}

final class FixtureLink: PhoneLink {
    private let fixture: WatchFixture

    init(_ fixture: WatchFixture) {
        self.fixture = fixture
    }

    func start(onSnapshot: @escaping @MainActor (WatchStationSnapshot) -> Void) {
        if let snapshot = fixture.snapshot(at: Date()) { onSnapshot(snapshot) }
    }

    func send(_ command: WatchCommand) async -> WatchCommandResult? {
        try? await Task.sleep(for: .seconds(1.2))
        return fixture.reply(at: Date())
    }
}

extension WatchPage {
    static var requested: WatchPage? {
        ProcessInfo.processInfo.environment["RIDU_WATCH_PAGE"].flatMap(WatchPage.init(rawValue:))
    }
}
#endif
