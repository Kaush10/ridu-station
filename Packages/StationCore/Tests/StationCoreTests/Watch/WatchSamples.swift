import Foundation
import StationCore

/// Snapshots the Watch tests share, all read at `WatchSamples.readAt`.
enum WatchSamples {
    typealias Snapshot = WatchStationSnapshot

    static let readAt = Date(timeIntervalSince1970: 1_800_000_000)
    static let uid = GameUID(rawValue: "1000000001")!

    static func after(minutes: Double) -> Date { readAt.addingTimeInterval(minutes * 60) }

    /// 237/240: three charges left, full 18 minutes after the read.
    static let nearlyFull = Snapshot.Battery(current: 237, max: 240, fullAt: after(minutes: 18), observedAt: readAt)

    static func dailies(signed: Bool?, canClaim: Bool, resetsAt: Date = after(minutes: 600)) -> Snapshot.Dailies {
        .init(engagementCurrent: 320, engagementMax: 400, scratchCard: .available, videoStore: .running,
              checkInSignedToday: signed, canClaimCheckIn: canClaim, interKnotDaysLeft: 12,
              interKnotClaimedToday: false, resetsAt: resetsAt)
    }

    static func snapshot(syncedAt: Date = readAt, battery: Snapshot.Battery? = nearlyFull,
                         dailies: Snapshot.Dailies? = dailies(signed: false, canClaim: true),
                         timers: [Snapshot.Deadline] = [], revision: UInt64? = nil) -> Snapshot {
        .init(syncedAt: syncedAt, proxyName: "Proxy", region: .america, battery: battery, dailies: dailies,
              weeklies: .init(riduWeekly: nil, lostVoidBounty: nil, notoriousHuntClears: 1, weeklyResetsAt: nil),
              timers: timers, uid: uid, revision: revision)
    }
}
