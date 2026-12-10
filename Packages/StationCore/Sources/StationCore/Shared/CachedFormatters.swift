import Foundation
import Synchronization

public final class CachedFormatters: Sendable {
    public static let shared = CachedFormatters()

    private struct DateKey: Hashable {
        let format: String
        let locale: Locale
        let timeZone: TimeZone
    }

    private struct NumberKey: Hashable {
        let style: NumberFormatter.Style
        let locale: Locale
    }

    private struct Storage {
        var dates: [DateKey: DateFormatter] = [:]
        var numbers: [NumberKey: NumberFormatter] = [:]
    }

    private let storage = Mutex(Storage())

    public init() {}

    public func date(_ date: Date, format: String, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let key = DateKey(format: format, locale: locale, timeZone: timeZone)
        return storage.withLock { cache in
            if let formatter = cache.dates[key] {
                return formatter.string(from: date)
            }
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.timeZone = timeZone
            formatter.dateFormat = format
            cache.dates[key] = formatter
            return formatter.string(from: date)
        }
    }

    public func savedReference(_ date: Date, timeZone: TimeZone = .current) -> String {
        "Saved reference · \(referenceDate(date, format: "MMM d · HH:mm", timeZone: timeZone))"
    }

    public func codexOfflineReadout(catalogSavedAt: Date, cycleSavedAt: Date?, timeZone: TimeZone) -> String {
        let savedAt = min(catalogSavedAt, cycleSavedAt ?? catalogSavedAt)
        return "OFFLINE · SAVED \(referenceDate(savedAt, format: "EEE HH:mm", timeZone: timeZone).uppercased())"
    }

    public func agentsSavedReadout(readAt: Date, timeZone: TimeZone) -> String {
        "SAVED · READ \(referenceDate(readAt, format: "HH:mm", timeZone: timeZone))"
    }

    func referenceDate(_ date: Date, format: String, timeZone: TimeZone) -> String {
        self.date(date, format: format, locale: Locale(identifier: "en_US_POSIX"), timeZone: timeZone)
    }

    public func number(_ number: NSNumber, style: NumberFormatter.Style, locale: Locale = .current) -> String? {
        let key = NumberKey(style: style, locale: locale)
        return storage.withLock { cache in
            if let formatter = cache.numbers[key] {
                return formatter.string(from: number)
            }
            let formatter = NumberFormatter()
            formatter.locale = locale
            formatter.numberStyle = style
            cache.numbers[key] = formatter
            return formatter.string(from: number)
        }
    }

    var cacheCounts: (dates: Int, numbers: Int) {
        storage.withLock { ($0.dates.count, $0.numbers.count) }
    }
}
