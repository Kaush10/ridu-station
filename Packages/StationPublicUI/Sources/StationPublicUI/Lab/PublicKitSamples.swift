#if DEBUG
import Foundation
import StationDesignKit
import SwiftUI

nonisolated enum PublicKitSamples {
    static func paperAsset(_ name: String) -> URL? {
        URL(string: "https://app.paper.design/file-assets/01M8WJABSXCWC01XBFCRCTKE9V/\(name)")
    }

    static let tileArt = paperAsset("4ADC0E2XQ7VGPG4RVRZ4Q3ZD05.png")
    static let tileAttribute = paperAsset("0ZDVTT96RTP4R6FNGXNK1M46DR.png")
    static let bannerArt = paperAsset("3JZF43KSGZHKESMGWG4676FX25.jpg")
    static let heroArt = paperAsset("6RPQ7APX51F8VK1VD6GD61K4KF.png")
    static let heroBadge = paperAsset("60AE9DA31F9SRJGPXTBNABFNMS.png")
    static let heroTags = [AgentHeroTag(icon: paperAsset("548C90J02ZQR2NRYVAM7WFFDMX.png"), title: "Auric Ink"),
                           AgentHeroTag(icon: paperAsset("7F5BWTRRRY3M8DFCH16G5MC1CR.png"), title: "Rupture")]

    static let bulbs = [PublicBulb("Engagement", lit: true), PublicBulb("Scratch", lit: true),
                        PublicBulb("Video Store", lit: false), PublicBulb("Check-in", lit: true)]

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        calendar.firstWeekday = 2
        return calendar
    }()

    static func date(_ month: Int, _ day: Int, _ hour: Int = 4, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? .distantPast
    }

    static func activity(weeks: Int, style: ActivityGrid.Style) -> [ActivityMonth] {
        let today = date(12, 4, 0)
        let thisMonday = calendar.date(byAdding: .day, value: -((calendar.component(.weekday, from: today) + 5) % 7), to: today) ?? today
        let firstMonday = calendar.date(byAdding: .weekOfYear, value: -(weeks - 1), to: thisMonday) ?? thisMonday
        let names = ["", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        var months: [ActivityMonth] = []
        func file(_ column: [ActivityDay?], under month: Int) {
            if months.last?.name == names[month] {
                months[months.count - 1].columns.append(column)
            } else {
                months.append(ActivityMonth(name: names[month], columns: [column]))
            }
        }
        for week in 0..<weeks {
            let monday = calendar.date(byAdding: .weekOfYear, value: week, to: firstMonday) ?? firstMonday
            let dates = (0..<7).map { calendar.date(byAdding: .day, value: $0, to: monday) ?? monday }
            let days = dates.map { day($0, today: today) }
            let monthOf = dates.map { calendar.component(.month, from: $0) }
            switch style {
            case .strip:
                file(days, under: monthOf[6])
            case .calendar:
                let split = monthOf.reduce(into: [Int]()) { if $0.last != $1 { $0.append($1) } }
                for month in split {
                    file(days.indices.map { monthOf[$0] == month ? days[$0] : nil }, under: month)
                }
            }
        }
        return months
    }

    private static func day(_ date: Date, today: Date) -> ActivityDay? {
        guard date <= today else { return nil }
        let ordinal = Int(date.timeIntervalSince1970 / 86_400)
        let level: ActivityDay.Level = switch (ordinal * 37 + 11) % 10 {
        case 0, 1: .unobserved
        case 2, 3, 4: .partial
        default: .full
        }
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let id = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        return ActivityDay(id: id, level: level, milestone: level == .full && ordinal % 23 == 5, isToday: date == today)
    }

    static let timelineDomain = date(12, 2, 0)...date(1, 8, 0, year: 2027)
    static let timelineNow = date(12, 4, 8)
    static let timelineTicks = [PlayheadTick(date(12, 7), "Dec 7"), PlayheadTick(date(12, 14), "14"), PlayheadTick(date(12, 21), "21"),
                                PlayheadTick(date(12, 28), "28"), PlayheadTick(date(1, 4, year: 2027), "Jan 4")]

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

struct PublicKitSampleDrawer: View {
    var body: some View {
        StationDrawer(.fitted) {
            StationDrawerHeader("Tuesday, Dec 1")
            CellMeter(value: 182, capacity: 240)
            Text("Seen from 9:12 AM. Nothing was watched before then, so those hours stay dark.")
                .publicText(PublicType.detail)
        }
    }
}
#endif
