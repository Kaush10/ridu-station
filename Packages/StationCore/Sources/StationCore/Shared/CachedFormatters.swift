import Foundation
import Synchronization

public final class CachedFormatters: Sendable {
    public static let shared = CachedFormatters()
    static let defaultMaxEntries = 128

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
        var tick: UInt64 = 0
        var dates: [DateKey: (formatter: DateFormatter, lastUsed: UInt64)] = [:]
        var numbers: [NumberKey: (formatter: NumberFormatter, lastUsed: UInt64)] = [:]
    }

    private let maxEntries: Int
    private let storage = Mutex(Storage())

    public init() {
        maxEntries = Self.defaultMaxEntries
    }

    init(maxEntries: Int) {
        self.maxEntries = max(1, maxEntries)
    }

    public func date(_ date: Date, format: String, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let key = DateKey(format: format, locale: locale, timeZone: timeZone)
        return storage.withLock { cache in
            cache.tick &+= 1
            if let formatter = cache.dates[key]?.formatter {
                cache.dates[key] = (formatter, cache.tick)
                return formatter.string(from: date)
            }
            if cache.dates.count >= maxEntries,
               let oldestKey = cache.dates.min(by: { $0.value.lastUsed < $1.value.lastUsed })?.key {
                cache.dates.removeValue(forKey: oldestKey)
            }
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.timeZone = timeZone
            formatter.dateFormat = format
            cache.dates[key] = (formatter, cache.tick)
            return formatter.string(from: date)
        }
    }

    func referenceDate(_ date: Date, format: String, timeZone: TimeZone) -> String {
        self.date(date, format: format, locale: Locale(identifier: "en_US_POSIX"), timeZone: timeZone)
    }

    public func number(_ number: NSNumber, style: NumberFormatter.Style, locale: Locale = .current) -> String? {
        let key = NumberKey(style: style, locale: locale)
        return storage.withLock { cache in
            cache.tick &+= 1
            if let formatter = cache.numbers[key]?.formatter {
                cache.numbers[key] = (formatter, cache.tick)
                return formatter.string(from: number)
            }
            if cache.numbers.count >= maxEntries,
               let oldestKey = cache.numbers.min(by: { $0.value.lastUsed < $1.value.lastUsed })?.key {
                cache.numbers.removeValue(forKey: oldestKey)
            }
            let formatter = NumberFormatter()
            formatter.locale = locale
            formatter.numberStyle = style
            cache.numbers[key] = (formatter, cache.tick)
            return formatter.string(from: number)
        }
    }

    var cacheCounts: (dates: Int, numbers: Int) {
        storage.withLock { ($0.dates.count, $0.numbers.count) }
    }
}
