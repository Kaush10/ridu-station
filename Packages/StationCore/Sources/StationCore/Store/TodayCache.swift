import Foundation

extension Date {
    /// Whether a read stamped at this date replaces the one stamped `kept`. A read that finishes late never replaces a
    /// newer one. A stamp after `now` came from a clock that ran ahead and was set back, so any read replaces it.
    func replacesRead(at kept: Date?, now: Date) -> Bool {
        guard let kept, kept <= now else { return true }
        return self >= kept
    }
}

public struct TodayCache: Hashable, Codable, Sendable {
    private var latest: [GameUID: TodaySnapshot]

    public init() {
        latest = [:]
    }

    private enum CodingKeys: String, CodingKey { case latest }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        latest = try c.decode([GameUID: TodaySnapshot].self, forKey: .latest)
        guard latest.allSatisfy({ $0.key == $0.value.uid }) else {
            throw DecodingError.dataCorruptedError(forKey: .latest, in: c, debugDescription: "Misfiled Today snapshot")
        }
    }

    public subscript(uid: GameUID) -> TodaySnapshot? { latest[uid] }

    mutating func record(_ snapshot: TodaySnapshot, now: Date) {
        guard let previous = latest[snapshot.uid], previous.readAt <= now else {
            latest[snapshot.uid] = snapshot
            return
        }
        guard snapshot.readAt >= previous.readAt else { return }
        latest[snapshot.uid] = snapshot.retainingBatteryForecast(from: previous)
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
