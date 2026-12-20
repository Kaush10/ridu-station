#if DEBUG
import Foundation
import StationDesignKit
import SwiftUI

nonisolated enum PublicKitSamples {
    static func paperAsset(_ name: String) -> URL? {
        URL(string: "https://app.paper.design/file-assets/01M8WJABSXCWC01XBFCRCTKE9V/\(name)")
    }

    static let tileArt = paperAsset("4ADC0E2XQ7VGPG4RVRZ4Q3ZD05.png")
    static let bannerArt = paperAsset("3JZF43KSGZHKESMGWG4676FX25.jpg")
    static let heroArt = paperAsset("6RPQ7APX51F8VK1VD6GD61K4KF.png")

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        calendar.firstWeekday = 2
        return calendar
    }()

    static func date(_ month: Int, _ day: Int, _ hour: Int = 4, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? .distantPast
    }

    static let timelineDomain = date(12, 2, 0)...date(1, 8, 0, year: 2027)
    static let timelineNow = date(12, 4, 8)

    static var timelineLanes: [PlayheadLane] {
        let jan = { (day: Int) in date(1, day, year: 2027) }
        let endgame = PlayheadLane(id: "endgame", kicker: "Endgame", rows: [
            [PlayheadItem(id: "da-1", start: date(11, 21), end: date(12, 5), kind: .bar(.urgent),
                          caption: PlayheadCaption("Deadly Assault", detail: "closes Sat 4:00 AM", urgent: true)),
             PlayheadItem(id: "da-2", start: date(12, 5), end: date(12, 19), kind: .bar(.upcoming)),
             PlayheadItem(id: "da-3", start: date(12, 19), end: jan(2), kind: .bar(.upcoming)),
             PlayheadItem(id: "da-4", start: jan(2), end: jan(16), kind: .bar(.upcoming))],
            [PlayheadItem(id: "shiyu-1", start: date(11, 27), end: date(12, 11), kind: .bar(.current),
                          caption: PlayheadCaption("Shiyu Defense", detail: "resets Fri Dec 11")),
             PlayheadItem(id: "shiyu-2", start: date(12, 11), end: date(12, 25), kind: .bar(.upcoming)),
             PlayheadItem(id: "shiyu-3", start: date(12, 25), end: jan(8), kind: .bar(.upcoming))],
        ])
        let weekly = PlayheadLane(id: "weekly", kicker: "Weekly", rows: [
            [PlayheadItem(id: "week-0", start: date(11, 30), end: date(12, 7), kind: .week(.current),
                          caption: PlayheadCaption("Reset Mon 4:00 AM", detail: "in 2d 18h"))]
                + [7, 14, 21, 28].map { day in
                    PlayheadItem(id: "week-\(day)", start: date(12, day), end: day == 28 ? jan(4) : date(12, day + 7), kind: .week(.upcoming))
                }
                + [PlayheadItem(id: "week-jan-4", start: jan(4), end: jan(11), kind: .week(.upcoming))],
        ])
        let drops = PlayheadLane(id: "drops", kicker: "2× drops", rows: [
            [PlayheadItem(id: "patrol", start: date(12, 1), end: date(12, 8), kind: .boost(text: "2×", active: true),
                          caption: PlayheadCaption("Area Patrol")),
             PlayheadItem(id: "combat", start: date(12, 14), end: date(12, 21), kind: .boost(text: "2×", active: false),
                          caption: PlayheadCaption("Combat Simulation", upcoming: true))],
        ])
        let banners = PlayheadLane(id: "banners", kicker: "Banners", rows: [
            [PlayheadItem(id: "miyabi", start: date(11, 20), end: date(12, 12, 0), kind: .banner(name: "Miyabi", art: bannerArt, focus: .center, rarity: .s)),
             PlayheadItem(id: "sunbringer", start: date(12, 12, 8), end: jan(8), kind: .banner(name: "Sunbringer", art: bannerArt, focus: .center, rarity: .s))],
            [PlayheadItem(id: "lighter", start: date(11, 20), end: date(12, 12, 0), kind: .banner(name: "Lighter", art: tileArt, focus: .top, rarity: .s)),
             PlayheadItem(id: "robin", start: date(12, 12, 8), end: jan(8), kind: .banner(name: "Robin", art: heroArt, focus: .top, rarity: .s))],
        ])
        let events = PlayheadLane(id: "events", kicker: "Events", rows: [
            [PlayheadItem(id: "all-version", start: date(11, 1), end: jan(20),
                          kind: .event(text: "Theatrical Dream · Opening Act · Auction Tycoon", toClaim: true))],
            [PlayheadItem(id: "all-new", start: date(11, 25), end: date(12, 9), kind: .event(text: "All-New", toClaim: true)),
             PlayheadItem(id: "heart", start: date(12, 16), end: date(12, 30), kind: .event(text: "Unbelievable Heart!", toClaim: false)),
             PlayheadItem(id: "surprises", start: jan(1), end: jan(15), kind: .event(text: "Surprises", toClaim: false))],
            [PlayheadItem(id: "tea", start: date(12, 9), end: date(12, 22), kind: .event(text: "Tea Party!", toClaim: false)),
             PlayheadItem(id: "decibels", start: date(12, 23), end: jan(6), kind: .event(text: "Maximum Decibels", toClaim: false))],
        ])
        return [endgame, weekly, drops, banners, events]
    }
}
#endif
