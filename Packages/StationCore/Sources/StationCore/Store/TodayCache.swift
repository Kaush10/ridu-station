import Foundation

public struct TodayCache: Hashable, Codable, Sendable {
    private var latest: [GameUID: TodaySnapshot]

    public init() {
        latest = [:]
    }

    public subscript(uid: GameUID) -> TodaySnapshot? { latest[uid] }

    mutating func record(_ snapshot: TodaySnapshot) {
        if let previous = latest[snapshot.uid] {
            guard snapshot.readAt >= previous.readAt else { return }
            latest[snapshot.uid] = snapshot.retainingBatteryForecast(from: previous)
        } else {
            latest[snapshot.uid] = snapshot
        }
    }

    func merging(_ other: TodayCache) -> TodayCache {
        var merged = self
        for snapshot in other.latest.values where merged.latest[snapshot.uid].map({ snapshot.readAt > $0.readAt }) ?? true {
            merged.latest[snapshot.uid] = snapshot
        }
        return merged
    }
}
