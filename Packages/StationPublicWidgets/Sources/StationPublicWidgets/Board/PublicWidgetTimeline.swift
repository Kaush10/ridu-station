import Foundation
import StationCore
import WidgetKit

nonisolated public enum PublicWidgetKind: String, CaseIterable, Sendable {
    case battery = "StationPublic.Battery"
    case dailyWeekly = "StationPublic.DailyWeekly"
    case endgameEvents = "StationPublic.EndgameEvents"
    case doubleDrop = "StationPublic.DoubleDrop"
}

nonisolated public enum PublicWidgetTimeline {
    /// How far ahead a timeline reaches before WidgetKit asks again.
    public static let horizon: TimeInterval = 24 * 3600
    static let entryLimit = 400

    static func faces(_ kind: PublicWidgetKind, _ source: PublicWidgetSource, uid: GameUID? = nil,
                      family: WidgetFamily, from now: Date) -> [PublicWidgetFace] {
        var activityByDay: [GameDay: PublicWidgetFace.Activity] = [:]
        return dates(kind, source, uid: uid, from: now).map { date in
            PublicWidgetBoard.face(source, uid: uid, at: date, kind: kind, family: family) { reading, clock, date in
                let day = clock.day(containing: date)
                if let activity = activityByDay[day] { return activity }
                let activity = PublicWidgetBoard.activity(reading, clock: clock, at: date)
                activityByDay[day] = activity
                return activity
            }
        }
    }

    /// The moments a kind's face changes, from `now`.
    public static func dates(_ kind: PublicWidgetKind, _ source: PublicWidgetSource, uid: GameUID? = nil,
                             from now: Date) -> [Date] {
        let end = now.addingTimeInterval(horizon)
        let face = PublicWidgetBoard.face(source, uid: uid, at: now)
        let region = face.proxy?.region ?? source.fallbackRegion
        let clock = region.clock
        var marks: [Date] = [now, clock.nextDailyReset(after: now)]
        switch kind {
        case .battery:
            marks += charges(face.battery, until: end)
            marks += dropEdges(source, region: region)
        case .dailyWeekly:
            marks.append(clock.nextWeeklyReset(after: now))
            marks += countdown(to: face.weekly.resetsAt, from: now, until: end)
            marks += countdown(to: face.dailies.resetsAt, from: now, until: end)
        case .endgameEvents:
            for close in [face.endgame.assault?.closes, face.endgame.shiyu?.closes].compactMap({ $0 }) {
                marks += countdown(to: close, from: now, until: end)
            }
            marks += eventEdges(source, region: region)
        case .doubleDrop:
            marks += dropEdges(source, region: region)
            if let drop = face.doubleDrop { marks += countdown(to: drop.ends, from: now, until: end) }
        }
        let dates = Set(marks.filter { $0 >= now && $0 <= end }).sorted()
        return Array(dates.prefix(entryLimit))
    }

    static func charges(_ battery: PublicWidgetFace.Battery, until end: Date) -> [Date] {
        guard let next = battery.nextChargeAt, let fullAt = battery.fullAt, next <= fullAt else { return [] }
        return Array(stride(from: next.timeIntervalSinceReferenceDate, through: fullAt.timeIntervalSinceReferenceDate,
                            by: Double(BatteryReading.secondsPerCharge))
            .map { Date(timeIntervalSinceReferenceDate: $0) }
            .prefix { $0 <= end })
    }

    static func countdown(to target: Date, from now: Date, until end: Date) -> [Date] {
        guard target > now else { return [] }
        let nearest = max(1, Int((target.timeIntervalSince(end) / 3600).rounded(.up)))
        let farthest = Int(target.timeIntervalSince(now) / 3600)
        let hourly = nearest <= farthest ? (nearest...farthest).map { target.addingTimeInterval(-Double($0) * 3600) } : []
        let minutes = (1...59).map { target.addingTimeInterval(-Double($0) * 60) }
        return (hourly + minutes + [target]).filter { $0 > now && $0 <= end }
    }

    static func eventEdges(_ source: PublicWidgetSource, region: ServerRegion) -> [Date] {
        let windows = source.snapshot?.events.map { $0.map(\.window) }
            ?? source.feed.filter { if case .doubleDrop = $0.kind { false } else { true } }.map(\.window)
        return windows.flatMap { [$0.interval(on: region).start, $0.interval(on: region).end] }
    }

    static func dropEdges(_ source: PublicWidgetSource, region: ServerRegion) -> [Date] {
        let windows = source.snapshot?.doubleDrops.map { $0.map(\.window) }
            ?? source.feed.filter { if case .doubleDrop = $0.kind { true } else { false } }.map(\.window)
        return windows.flatMap { [$0.interval(on: region).start, $0.interval(on: region).end] }
    }
}
