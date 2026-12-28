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
    /// Maximum forward span for a battery complication timeline before WidgetKit asks for a fresh one.
    public static let batteryHorizon: TimeInterval = TimeInterval(chargeLimit * BatteryReading.secondsPerCharge)
    public static let smartStackHorizon: TimeInterval = 24 * 3600

    private static func awaitingSnapshot(from now: Date) -> Plan {
        Plan(dates: [now], reloadAt: now.addingTimeInterval(3600))
    }

    public static func battery(_ snapshot: WatchStationSnapshot?, from now: Date) -> Plan {
        guard let snapshot else { return awaitingSnapshot(from: now) }
        guard let battery = snapshot.battery, let fullAt = battery.fullAt, fullAt > now else {
            return Plan(dates: [now], reloadAt: nil)
        }
        let end = now.addingTimeInterval(batteryHorizon)
        let charges = battery.nextMilestoneDates(from: now, through: end, limit: chargeLimit)
        let reloadAt = fullAt <= end ? (charges.last ?? fullAt) : end
        return Plan(dates: [now] + charges, reloadAt: reloadAt)
    }

    /// Charges, the daily reset, and each deadline's countdown, urgency and close, for the next day.
    public static func smartStack(_ snapshot: WatchStationSnapshot?, from now: Date) -> Plan {
        guard let snapshot else { return awaitingSnapshot(from: now) }
        let nowRef = now.timeIntervalSinceReferenceDate
        let endRef = nowRef + smartStackHorizon
        let end = Date(timeIntervalSinceReferenceDate: endRef)

        var rawMarks: [Double] = []
        rawMarks.reserveCapacity(192)

        if let battery = snapshot.battery {
            for d in battery.nextMilestoneDates(from: now, through: end, limit: chargeLimit) {
                let t = d.timeIntervalSinceReferenceDate
                if t > nowRef && t <= endRef { rawMarks.append(t) }
            }
        }
        if let dailies = snapshot.dailies {
            let t = (now < dailies.startsAt ? dailies.startsAt : dailies.resetsAt).timeIntervalSinceReferenceDate
            if t > nowRef && t <= endRef { rawMarks.append(t) }
        }
        for timer in snapshot.timers where timer.closesAt.timeIntervalSinceReferenceDate > nowRef {
            let closeRef = timer.closesAt.timeIntervalSinceReferenceDate
            let remaining = closeRef - nowRef
            if remaining > 0, remaining.isFinite {
                let spanEnd = min(remaining, smartStackHorizon)
                let offset = remaining.truncatingRemainder(dividingBy: 3600)
                let hourlyLimit = min(spanEnd, remaining - 3600)
                var h = offset == 0 ? 3600.0 : offset
                while h <= hourlyLimit {
                    let t = nowRef + h
                    if t > nowRef && t <= endRef { rawMarks.append(t) }
                    h += 3600.0
                }
                if remaining - 3600 < spanEnd {
                    for m in 0..<60 {
                        let rel = remaining - Double(m) * 60
                        if rel > 0 && rel <= spanEnd {
                            let t = nowRef + rel
                            if t > nowRef && t <= endRef { rawMarks.append(t) }
                        }
                    }
                }
            }
            if timer.canTurnUrgent {
                // The countdown redraw at exactly 48 hours still shows a non-urgent deadline.
                let t = closeRef + (1 - WatchStationSnapshot.Deadline.urgentWindow)
                if t > nowRef && t <= endRef { rawMarks.append(t) }
            }
        }

        rawMarks.sort()
        var dates: [Date] = []
        dates.reserveCapacity(rawMarks.count + 1)
        dates.append(now)
        var lastRef = -Double.infinity
        for t in rawMarks {
            if t != lastRef {
                dates.append(Date(timeIntervalSinceReferenceDate: t))
                lastRef = t
            }
        }
        return Plan(dates: dates, reloadAt: end)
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
    /// Largest day count shown before switching to a bounded `"999d+"` label.
    static let maxDisplayDays = 999
    private static let maxWholeHours = (maxDisplayDays + 1) * 24 - 1
    private static let overflowLabel = "\(maxDisplayDays)d+"

    /// "1d 4h", "2h 18m" or "12m", for faces redrawn each minute or each charge.
    public static func precise(_ interval: TimeInterval) -> String {
        guard !interval.isNaN, interval > 0 else { return "0m" }
        guard interval.isFinite else { return overflowLabel }
        let rawMinutes = (interval / 60).rounded(.up)
        if rawMinutes >= 24 * 60 { return days(interval) }
        let minutes = Int(rawMinutes)
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    /// "1d 4h", "5h" or "12m", which change only where `WatchTimeline` places an entry.
    public static func coarse(_ interval: TimeInterval) -> String {
        guard !interval.isNaN, interval > 0 else { return "0m" }
        guard interval.isFinite else { return overflowLabel }
        let rawMinutes = (interval / 60).rounded(.up)
        if rawMinutes < 60 { return "\(Int(rawMinutes))m" }
        let rawHours = (interval / 3600).rounded(.up)
        if rawHours >= 24 { return days(interval) }
        return "\(Int(rawHours))h"
    }

    private static func days(_ interval: TimeInterval) -> String {
        guard !interval.isNaN, interval > 0 else { return "0m" }
        let rawHours = (interval / 3600).rounded(.up)
        guard rawHours.isFinite, rawHours <= Double(maxWholeHours),
              let hours = Int(exactly: rawHours) else {
            return overflowLabel
        }
        return "\(hours / 24)d \(hours % 24)h"
    }
}

extension WatchStationSnapshot {
    public func weeklies(at date: Date) -> Weeklies {
        func current(until reset: Date) -> Bool {
            reset.addingTimeInterval(-7 * 86_400) <= date && date < reset
        }
        return Weeklies(
            riduWeekly: weeklies.riduWeekly.flatMap { current(until: $0.resetsAt) ? $0 : nil },
            lostVoidBounty: weeklies.lostVoidBounty.flatMap { current(until: $0.resetsAt) ? $0 : nil },
            notoriousHuntClears: weeklies.weeklyResetsAt.flatMap { current(until: $0) ? weeklies.notoriousHuntClears : nil },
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
