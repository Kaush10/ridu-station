import Foundation

public struct BackupStatus: Hashable, Sendable {
    public let destinations: [BackupDestination]
    public let lastBackup: BackupRecord?

    public init(destinations: [BackupDestination], lastBackup: BackupRecord?) {
        self.destinations = destinations
        self.lastBackup = lastBackup
    }

    public static func gather(from adapters: [any BackupSyncAdapter]) async -> BackupStatus {
        var destinations: [BackupDestination] = []
        var latest: BackupRecord?
        for adapter in adapters where adapter.availability == .available {
            destinations.append(adapter.destination)
            if let record = try? await adapter.lastBackup(), latest.map({ record.at > $0.at }) ?? true {
                latest = record
            }
        }
        return BackupStatus(destinations: destinations, lastBackup: latest)
    }

    public func displayText(now: Date, timeZone: TimeZone) -> String {
        let places = destinations.isEmpty ? "No backup" : destinations.map(\.label).joined(separator: " + ") + " JSON"
        guard let lastBackup else { return places + " · never exported" }
        return places + " · last export " + Self.when(lastBackup.at, now: now, timeZone: timeZone)
    }

    private static func when(_ date: Date, now: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "en_US_POSIX")
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let hour = parts.hour ?? 0
        if calendar.isDate(date, inSameDayAs: now) {
            let minute = String(format: "%02d", parts.minute ?? 0)
            return "\(hour % 12 == 0 ? 12 : hour % 12):\(minute) \(hour < 12 ? "AM" : "PM")"
        }
        let month = calendar.shortMonthSymbols[(parts.month ?? 1) - 1]
        let day = "\(month) \(parts.day ?? 1)"
        return calendar.component(.year, from: now) == parts.year ? day : "\(day), \(parts.year ?? 0)"
    }
}
