import Foundation
import StationCore
import StationDesignKit

struct TodayBatteryInstrument {
    let battery: TodayBoard.Battery
    let reading: BatteryChamberReading

    init(_ battery: TodayBoard.Battery, source: BatteryReading, now: Date) {
        self.battery = battery
        switch battery.state {
        case .charging(_, let fullAt):
            reading = BatteryChamberReading(charging: battery.current, secondsToFull: fullAt.timeIntervalSince(now))
        case .capped:
            let backup = source.observedFullAt.flatMap { fullAt in
                source.backupEstimate(at: now).map {
                    BatteryChamberReading.Backup(secondsSinceFull: now.timeIntervalSince(fullAt), gainedSinceCap: $0.gainedSinceCap)
                }
            }
            reading = BatteryChamberReading(cappedWith: backup)
        }
    }

    /// Nil without a signed-in account that has a battery read.
    init?(_ board: TodayBoard, in inputs: PublicInputs) {
        guard inputs.account.isLinked, let battery = board.battery, let source = inputs.today?.battery else { return nil }
        self.init(battery, source: source, now: inputs.now)
    }

    var quantity: String { "\(battery.isEstimate ? "≈" : "")\(reading.value)" }
}

struct TodayFormat {
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private static let weekdays = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    private let calendar: Calendar

    init(zone: TimeZone = NSTimeZone.default) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        self.calendar = calendar
    }

    func time(_ date: Date) -> String {
        let (hour, minute) = clock(date)
        return "\(hour12(hour)):\(minute < 10 ? "0" : "")\(minute) \(meridiem(hour))"
    }

    func hour(_ date: Date) -> String {
        let (hour, minute) = clock(date)
        return minute == 0 ? "\(hour12(hour)) \(meridiem(hour))" : time(date)
    }

    func weekdayTime(_ date: Date) -> String {
        "\(weekday(date).prefix(3)) \(time(date))"
    }

    func monthDay(_ date: Date) -> String {
        let parts = calendar.dateComponents([.month, .day], from: date)
        return "\(Self.months[(parts.month ?? 1) - 1]) \(parts.day ?? 1)"
    }

    func weekdayMonthDay(_ date: Date) -> String {
        "\(weekday(date).prefix(3)) \(monthDay(date))"
    }

    static func title(of day: GameDay) -> String {
        "\(weekdays[day.weekdayFromMonday]), \(monthDay(of: day))"
    }

    static func monthDay(of day: GameDay) -> String {
        "\(months[day.month - 1]) \(day.day)"
    }

    private func clock(_ date: Date) -> (hour: Int, minute: Int) {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0, parts.minute ?? 0)
    }

    private func weekday(_ date: Date) -> String {
        Self.weekdays[(calendar.component(.weekday, from: date) + 5) % 7]
    }

    private func hour12(_ hour: Int) -> Int { hour % 12 == 0 ? 12 : hour % 12 }

    private func meridiem(_ hour: Int) -> String { hour < 12 ? "AM" : "PM" }

    static func ticker(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval.rounded(.up)))
        let minutes = seconds / 60 % 60, hours = seconds / 3600
        let tail = "\(seconds % 60 < 10 ? "0" : "")\(seconds % 60)"
        return hours > 0 ? "\(hours):\(minutes < 10 ? "0" : "")\(minutes):\(tail)" : "\(minutes):\(tail)"
    }

    static func span(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int(interval) / 60)
        let days = minutes / 1440, hours = minutes / 60 % 24
        if days > 0 { return "\(days)d \(hours)h" }
        return hours > 0 ? "\(hours)h \(minutes % 60)m" : "\(minutes)m"
    }

    static func left(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int(interval) / 60)
        if minutes >= 1440 { return "\(minutes / 1440)d" }
        return minutes >= 60 ? "\(minutes / 60)h" : "\(minutes)m"
    }

    static func closesIn(_ interval: TimeInterval) -> (value: String, unit: String) {
        let minutes = max(0, Int((interval / 60).rounded(.up)))
        if minutes < 60 { return ("\(minutes)", " m") }
        let hours = Int((interval / 3600).rounded(.up))
        return hours <= 24 ? ("\(hours)", " h") : ("\(Int(interval) / 86_400)", " d")
    }

    static func hoursMinutes(_ interval: TimeInterval) -> (hours: String, minutes: String) {
        let minutes = max(0, Int(interval) / 60)
        return ("\(minutes / 60)", "\(minutes % 60)")
    }

    func headReadout(_ board: TodayBoard, mode: PublicHeadTodayStatus.Mode, in inputs: PublicInputs) -> PublicHeadReadout {
        let instrument = TodayBatteryInstrument(board, in: inputs)
        let lip = LipVerdict.resolve(battery: instrument?.reading.state, closingSoon: Self.closingSoon(in: inputs))
        guard let instrument else {
            return .battery(PublicHeadBatteryStatus(reading: nil, quantity: nil, detail: "BATTERY UNAVAILABLE", lip: lip))
        }
        return .today(PublicHeadTodayStatus(mode: mode, reading: instrument.reading,
                                            fact: headFact(instrument, now: inputs.now),
                                            history: Self.headHistory(board.activity),
                                            dailiesDone: board.bulbs.count(where: \.isDone), lip: lip))
    }

    /// The head's fact line holds 15 characters, so a four-digit gain drops "EST".
    private func headFact(_ instrument: TodayBatteryInstrument, now: Date) -> String {
        switch instrument.battery.state {
        case .charging(_, let fullAt):
            return instrument.reading.state == .amber
                ? "FULL IN \(Self.lcdCountdown(fullAt.timeIntervalSince(now)))" : "FULL \(time(fullAt))"
        case .capped:
            guard let backup = instrument.reading.backup else { return "FULL" }
            let gain = "BACKUP +\(Self.number(backup.gainedSinceCap))"
            return backup.gainedSinceCap < 1000 ? "\(gain) EST" : gain
        }
    }

    /// The last ten game days. Today stays open until the ledger records a full day.
    private static func headHistory(_ activity: PublicActivity?) -> [PublicHeadTodayStatus.Day] {
        activity?.recent(PublicHeadTodayStatus.historyLength).map { day in
            if day.isToday, day.state != .full { return .inProgress }
            if !day.milestones.isEmpty { return .milestone }
            return switch day.state {
            case .full: .full
            case .partial: .partial
            case .unobserved, .noEngagement: .unobserved
            }
        } ?? []
    }

    static func cappedDuration(_ instrument: TodayBatteryInstrument) -> String {
        guard let backup = instrument.reading.backup else { return "Full" }
        let minutes = Int(backup.secondsSinceFull / 60)
        if instrument.reading.state == .crimson { return "Full \(minutes / 60)h" }
        if minutes < 60 { return "Full \(minutes)m" }
        return "Full \(minutes / 60)h \(minutes % 60)m"
    }

    /// The drawer slab's lines under its live ticker: when the battery fills, or what the backup holds.
    func batteryDetail(_ instrument: TodayBatteryInstrument) -> (line: String, note: String?)? {
        switch instrument.battery.state {
        case .charging(_, let fullAt):
            instrument.reading.state == .amber ? (time(fullAt), "then 3× slower") : ("Full at \(time(fullAt))", nil)
        case .capped:
            instrument.reading.backup.map { ("Backup +\(Self.number($0.gainedSinceCap)) est.", nil) }
        }
    }

    static func nextCharge(next: Date, full: Date, now: Date) -> String {
        guard now < full else { return "Full" }
        let left = next.timeIntervalSince(now)
        let interval = Double(BatteryReading.secondsPerCharge)
        let seconds = left >= 0 ? left : interval + left.truncatingRemainder(dividingBy: interval)
        return "+1 in \(ticker(seconds))"
    }

    static func memberCard(_ snapshot: TodaySnapshot, in inputs: PublicInputs) -> (days: String, claim: String?)? {
        let card = snapshot.memberCard
        guard let expiresAt = card.expiresAt, expiresAt > inputs.now,
              let daysLeft = snapshot.interKnotPass.daysLeft(at: inputs.now) else { return nil }
        let claim = memberCardClaim(snapshot, in: inputs).map { $0 ? "Claimed today" : "Unclaimed today" }
        return ("\(daysLeft) \(daysLeft == 1 ? "day" : "days") left", claim)
    }

    static func memberCardClaim(_ snapshot: TodaySnapshot, in inputs: PublicInputs) -> Bool? {
        let sameGameDay = inputs.clock.day(containing: snapshot.readAt) == inputs.clock.day(containing: inputs.now)
        return sameGameDay ? snapshot.memberCard.claimedToday : nil
    }

    private static func lcdCountdown(_ interval: TimeInterval) -> String {
        let minutes = max(0, Int((interval / 60).rounded(.up)))
        guard minutes >= 60 else { return "\(minutes)M" }
        let remainder = minutes % 60
        return "\(minutes / 60)H\(remainder < 10 ? "0" : "")\(remainder)"
    }

    private static func closingSoon(in inputs: PublicInputs) -> Bool {
        if !inputs.endgameClosingSoon.isEmpty || inputs.activeClaimable.contains(where: \.isUrgent) { return true }
        let edge = inputs.now.addingTimeInterval(urgentWindow)
        return inputs.activeDoubleDrops.contains { $0.window.interval(on: inputs.region).end <= edge }
    }

    static func readout(_ readout: TodayBoard.Readout) -> String {
        switch readout {
        case .battery(let current, let max, let isEstimate, _, _):
            return "BAT \(isEstimate ? "≈" : "")\(current)/\(max)"
        case .catalog:
            return "BATTERY UNAVAILABLE"
        }
    }

    static func pips(_ readout: TodayBoard.Readout) -> PublicReadoutPips? {
        guard case .battery(_, _, false, let dailies, let weeklies) = readout, !dailies.isEmpty else { return nil }
        return PublicReadoutPips(dailies: dailies, weeklies: weeklies)
    }

    static func name(of daily: TodayBoard.Daily) -> String {
        switch daily {
        case .engagement: "Engagement"
        case .scratchCard: "Scratch"
        case .videoStore: "Video Store"
        case .checkIn: "Check-in"
        }
    }

    static func cardDetail(_ event: PublicEventRow, now: Date) -> String {
        let left = "\(left(event.ends.timeIntervalSince(now))) left"
        if event.isClaimed { return "\(left) · Claimed" }
        if let lead = event.leadReward, lead.first?.isNumber == true { return "\(left) · \(lead)" }
        guard !event.rewards.isEmpty else { return left }
        return "\(left) · \(event.rewards.count) \(event.rewards.count == 1 ? "reward" : "rewards")"
    }

    static func doubleDropName(_ drop: EventKind.DoubleDrop) -> String {
        switch drop {
        case .areaPatrol: "Area Patrol"
        case .combatSimulation: "Combat Simulation"
        case .routineCleanup: "Routine Cleanup"
        }
    }

    static func endgameDetail(_ deadline: PublicEndgameDeadline) -> String {
        switch deadline.mode {
        case .deadlyAssault(let stars, let score):
            return "\(stars) of \(AssaultCycle.maxStars) stars · \(score.formatted(.number.locale(Locale(identifier: "en_US"))))"
        case .shiyuDefense(let outcome):
            if let rating = outcome.rating { return "Best \(rating.rawValue)" }
            return "Not cleared yet"
        }
    }

    static func endgameName(_ deadline: PublicEndgameDeadline) -> String {
        switch deadline.mode {
        case .deadlyAssault: "Deadly Assault"
        case .shiyuDefense: "Shiyu Defense"
        }
    }

    static func number(_ value: Int) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_US")))
    }

    static func months(_ days: [PublicActivity.Day], style: ActivityGrid.Style) -> [ActivityMonth] {
        guard let first = days.first?.day else { return [] }
        let byDay = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last })
        let monday = first.adding(days: -first.weekdayFromMonday)
        let weeks = (days.count + first.weekdayFromMonday + 6) / 7
        var months: [ActivityMonth] = []
        func file(_ column: [ActivityDay?], under month: Int) {
            let name = Self.months[month - 1]
            if months.last?.name == name {
                months[months.count - 1].columns.append(column)
            } else {
                months.append(ActivityMonth(name: name, columns: [column]))
            }
        }
        for week in 0..<weeks {
            let dates = (0..<7).map { monday.adding(days: week * 7 + $0) }
            let cells = dates.map { byDay[$0].map(cell) }
            switch style {
            case .strip:
                file(cells, under: dates[6].month)
            case .calendar:
                for month in dates.map(\.month).reduce(into: [Int](), { if $0.last != $1 { $0.append($1) } }) {
                    file(cells.indices.map { dates[$0].month == month ? cells[$0] : nil }, under: month)
                }
            }
        }
        return months
    }

    private static func cell(_ day: PublicActivity.Day) -> ActivityDay {
        let level: ActivityDay.Level = switch day.state {
        case .full: .full
        case .partial: .partial
        case .unobserved, .noEngagement: .unobserved
        }
        return ActivityDay(id: day.day.description, level: level, milestone: !day.milestones.isEmpty, isToday: day.isToday)
    }
}
