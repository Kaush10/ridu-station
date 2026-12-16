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
        merged.latest.merge(other.latest) { local, incoming in
            incoming.readAt > local.readAt ? incoming.retainingBatteryForecast(from: local)
                : local.retainingBatteryForecast(from: incoming)
        }
        return merged
    }
}
