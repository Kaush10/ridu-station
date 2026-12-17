import Foundation
import StationCore

/// What a cold launch draws Today from before the network answers: the feeds' last live bytes and the linked
/// account's last check-in read, kept beside the companion cache. With these and an archive from an earlier session,
/// the first screen is complete at once, and later reads update it in place.
nonisolated struct PublicLaunchCache: Sendable {
    static let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]

    let folder: URL

    var events: URL { folder.appending(path: "events-feed.json") }
    var banners: URL { folder.appending(path: "banners-feed.json") }
    private var checkInFile: URL { folder.appending(path: "check-in.json") }

    /// The last check-in read for `account`, as it stands on `today`: a read from an earlier day of the same month
    /// keeps the streak with today unsigned, and one from another month starts the month over.
    func checkIn(for account: HoYoLABAccountID, on today: GameDay) -> CheckIn? {
        guard let data = try? Data(contentsOf: checkInFile),
              let kept = try? JSONDecoder().decode(KeptCheckIn.self, from: data), kept.account == account else { return nil }
        let day = GameDay(index: kept.day)
        if day == today {
            return CheckIn(signedToday: kept.signedToday, totalDays: kept.totalDays, rewards: kept.rewards,
                           lastReachableDay: kept.lastReachableDay)
        }
        guard day < today else { return nil }
        let sameMonth = day.year == today.year && day.month == today.month
        return CheckIn(signedToday: false, totalDays: sameMonth ? kept.totalDays : 0, rewards: sameMonth ? kept.rewards : [])
    }

    func keep(_ checkIn: CheckIn, for account: HoYoLABAccountID, on day: GameDay) {
        let kept = KeptCheckIn(account: account, day: day.index, signedToday: checkIn.signedToday,
                               totalDays: checkIn.totalDays, rewards: checkIn.rewards,
                               lastReachableDay: checkIn.lastReachableDay)
        guard let data = try? JSONEncoder().encode(kept) else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            Self.excludeFromBackup(folder)
            try data.write(to: checkInFile, options: Self.writeOptions)
            Self.excludeFromBackup(checkInFile)
        } catch {
            StationLog.record(.store(.fileWriteFailed))
        }
    }

    private static func excludeFromBackup(_ url: URL) {
        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? target.setResourceValues(values)
    }

    private struct KeptCheckIn: Codable {
        let account: HoYoLABAccountID
        let day: Int
        let signedToday: Bool
        let totalDays: Int
        let rewards: [CheckIn.Reward]
        let lastReachableDay: Int?
    }
}
