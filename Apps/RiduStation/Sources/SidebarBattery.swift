import Foundation
import StationCore

struct SidebarBattery: Equatable {
    enum State: Equatable {
        case green, amber, cobalt, crimson

        var usesBackupIcon: Bool { self == .cobalt || self == .crimson }
        var usesAccentTiming: Bool { self != .green }
    }

    enum Timing: Equatable {
        case forecast(Date)
        case countdown(TimeInterval)
        case full(TimeInterval?)

        func text(locale: Locale, timeZone: TimeZone) -> String {
            switch self {
            case .forecast(let date):
                let style = Date.FormatStyle(locale: locale, timeZone: timeZone).hour().minute()
                return "Full \(date.formatted(style))"
            case .countdown(let remaining):
                let minutes = max(1, Int((max(0, remaining) / 60).rounded(.up)))
                return "Full in \(Self.span(minutes: minutes, dropMinutesAt: .max))"
            case .full(.some(let elapsed)):
                let minutes = Int(max(0, elapsed) / 60)
                guard minutes > 0 else { return "Full" }
                return "Full \(Self.span(minutes: minutes, dropMinutesAt: 48 * 60))"
            case .full(.none):
                return "Full"
            }
        }

        private static func span(minutes: Int, dropMinutesAt: Int) -> String {
            let hours = minutes / 60, remainder = minutes % 60
            if hours == 0 { return "\(remainder)m" }
            if remainder == 0 || minutes >= dropMinutesAt { return "\(hours)h" }
            return "\(hours)h \(remainder)m"
        }
    }

    let state: State
    let current: Int
    let maximum: Int
    let estimate: Int?
    let timing: Timing

    init(_ reading: BatteryReading, now: Date) {
        let battery = reading.estimated(at: now)
        current = min(battery.max, battery.current)
        maximum = battery.max
        if current >= maximum {
            let elapsed = battery.observedFullAt.map { max(0, now.timeIntervalSince($0)) }
            state = elapsed.map { $0 > 48 * 3600 } == true ? .crimson : .cobalt
            estimate = battery.backupEstimate(at: now)?.gainedSinceCap
            timing = .full(elapsed)
        } else {
            let remaining = max(0, battery.fullAt.timeIntervalSince(now))
            state = current >= 200 || remaining < 4 * 3600 ? .amber : .green
            estimate = nil
            timing = state == .amber ? .countdown(remaining) : .forecast(battery.fullAt)
        }
    }

    var chambers: [Double] {
        let units = Double(current) * 4 / Double(max(1, maximum))
        return (0..<4).map { min(1, max(0, units - Double($0))) }
    }

    var estimateDetail: String? {
        guard let estimate, estimate > 0 else { return nil }
        return "+\(estimate) est."
    }

    var countDetail: String {
        if let estimateDetail { return " · \(estimateDetail)" }
        return state.usesBackupIcon ? "" : " / \(maximum)"
    }
}
