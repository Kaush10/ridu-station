import Foundation

/// The moments a Watch complication's face changes, so WidgetKit redraws it offline between syncs.
public enum WatchTimeline {
    public struct Plan: Hashable, Sendable {
        /// Ascending, starting now.
        public let dates: [Date]
        /// Nil waits for the Watch app to reload after its next sync.
        public let reloadAt: Date?

        public init(dates: [Date], reloadAt: Date?) {
            self.dates = dates
            self.reloadAt = reloadAt
        }
    }

    /// One entry per charge across a full refill: 240 points at one every six minutes.
    public static let chargeLimit = 240
    public static let smartStackHorizon: TimeInterval = 24 * 3600

    private static func awaitingSnapshot(from now: Date) -> Plan {
        Plan(dates: [now], reloadAt: now.addingTimeInterval(3600))
    }

    public static func battery(_ snapshot: WatchStationSnapshot?, from now: Date) -> Plan {
        guard let snapshot else { return awaitingSnapshot(from: now) }
        let charges = snapshot.battery?.nextMilestoneDates(from: now, limit: chargeLimit) ?? []
        return Plan(dates: [now] + charges, reloadAt: charges.last)
    }

    /// Charges, the daily reset, and each deadline's countdown, urgency and close, for the next day.
    public static func smartStack(_ snapshot: WatchStationSnapshot?, from now: Date) -> Plan {
        guard let snapshot else { return awaitingSnapshot(from: now) }
        let end = now.addingTimeInterval(smartStackHorizon)
        var marks = snapshot.battery?.nextMilestoneDates(from: now, limit: chargeLimit) ?? []
        if let dailies = snapshot.dailies { marks.append(dailies.resetsAt) }
        for timer in snapshot.openTimers(at: now) {
            marks += countdown(to: timer.closesAt, from: now)
            if timer.canTurnUrgent {
                marks.append(timer.closesAt.addingTimeInterval(-WatchStationSnapshot.Deadline.urgentWindow))
            }
        }
        return Plan(dates: [now] + Set(marks.filter { $0 > now && $0 <= end }).sorted(), reloadAt: end)
    }

    /// Where `WatchCountdown.coarse` changes: each whole hour left, then each minute of the last hour.
    static func countdown(to close: Date, from now: Date) -> [Date] {
        let remaining = close.timeIntervalSince(now)
        guard remaining > 0, remaining.isFinite else { return [] }
        let end = min(remaining, smartStackHorizon)
        let offset = remaining.truncatingRemainder(dividingBy: 3600)
        let hourly = stride(from: offset == 0 ? 3600 : offset, through: min(end, remaining - 3600), by: 3600)
            .map { now.addingTimeInterval($0) }
        guard remaining - 3600 < end else { return hourly }
        let minutes = (0..<60).map { remaining - Double($0) * 60 }.filter { $0 > 0 && $0 <= end }
        return hourly + minutes.map { now.addingTimeInterval($0) }
    }
}

/// Time left, rounded up to the unit shown, so a face drawn at a timeline entry stays true until the next one.
public enum WatchCountdown {
    /// "1d 4h", "2h 18m" or "12m", for faces redrawn each minute or each charge.
    public static func precise(_ interval: TimeInterval) -> String {
        let minutes = Int((max(0, interval) / 60).rounded(.up))
        if minutes >= 24 * 60 { return days(interval) }
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    /// "1d 4h", "5h" or "12m", which change only where `WatchTimeline` places an entry.
    public static func coarse(_ interval: TimeInterval) -> String {
        let minutes = Int((max(0, interval) / 60).rounded(.up))
        if minutes < 60 { return "\(minutes)m" }
        let hours = Int((interval / 3600).rounded(.up))
        return hours < 24 ? "\(hours)h" : days(interval)
    }

    private static func days(_ interval: TimeInterval) -> String {
        let hours = Int((interval / 3600).rounded(.up))
        return "\(hours / 24)d \(hours % 24)h"
    }
}

extension WatchStationSnapshot {
    public func weeklies(at date: Date) -> Weeklies {
        Weeklies(
            riduWeekly: weeklies.riduWeekly.flatMap { date < $0.resetsAt ? $0 : nil },
            lostVoidBounty: weeklies.lostVoidBounty.flatMap { date < $0.resetsAt ? $0 : nil },
            notoriousHuntClears: weeklies.weeklyResetsAt.flatMap { date < $0 ? weeklies.notoriousHuntClears : nil },
            notoriousHuntMax: weeklies.notoriousHuntMax,
            weeklyResetsAt: weeklies.weeklyResetsAt.map { _ in region.clock.nextWeeklyReset(after: date) })
    }

    /// What a glance leads with: an urgent Shiyu Defense, otherwise the soonest open deadline.
    public func leadTimer(at date: Date) -> Deadline? {
        let open = openTimers(at: date)
        return open.first { $0.isUrgent(at: date) } ?? open.first
    }
}

extension WatchStationSnapshot.Deadline {
    var canTurnUrgent: Bool {
        guard case .shiyuDefense(let outcome?) = kind else { return false }
        if case .cleared = outcome { return false }
        return true
    }
}
