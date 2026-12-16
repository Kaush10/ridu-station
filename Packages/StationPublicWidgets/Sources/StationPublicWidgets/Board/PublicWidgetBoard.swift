import Foundation
import StationCore
import StationDesignKit
import StationPublicUI
import WidgetKit

nonisolated public struct PublicWidgetSource: Sendable {
    public let snapshot: PublicWidgetSnapshot?
    public let feed: [GameEvent]
    public let endgame: CatalogEndgame
    public let fallbackRegion: ServerRegion

    public init(snapshot: PublicWidgetSnapshot?, feed: [GameEvent] = PublicEventsFeedClient.bundled.events,
                endgame: CatalogEndgame = PublicCatalog.bundled.endgame, fallbackRegion: ServerRegion? = nil) {
        self.snapshot = snapshot
        self.feed = feed
        self.endgame = endgame
        self.fallbackRegion = fallbackRegion ?? .nearest(to: NSTimeZone.default)
    }

    public static func live(bundle: Bundle = .main) -> PublicWidgetSource {
        let location = StationPublicStore.location(in: bundle)
        let snapshot = location.widgetsCanRead ? PublicWidgetSnapshot.read(from: location.folder) : nil
        let region = snapshot?.selected == nil ? PublicServices.savedFallbackRegion(in: bundle) : nil
        return PublicWidgetSource(snapshot: snapshot, fallbackRegion: region)
    }
}

nonisolated public struct PublicWidgetFace: Hashable, Sendable {
    public struct Proxy: Hashable, Sendable {
        public let uid: GameUID
        public let nickname: String
        public let region: ServerRegion
    }

    public struct Battery: Hashable, Sendable {
        public enum Reading: Hashable, Sendable {
            case unlinked
            case live
            case estimate
        }

        public static let nearCapWindow: TimeInterval = 3600

        public let reading: Reading
        public let current: Int?
        public let max: Int
        public let fullAt: Date?
        public let nextChargeAt: Date?
        public let cappedSince: Date?
        public let meter: CellMeterReading

        public var isCapped: Bool { cappedSince != nil }
        public var isEstimate: Bool { reading == .estimate }

        func isNearCap(at date: Date) -> Bool {
            guard let fullAt, !isCapped else { return false }
            return fullAt.timeIntervalSince(date) <= Self.nearCapWindow
        }
    }

    public struct Bulb: Hashable, Sendable {
        public let name: String
        public let done: Bool
    }

    public struct Dailies: Hashable, Sendable {
        public let bulbs: [Bulb]
        public let isKnown: Bool
        public let resetsAt: Date

        public var done: Int { bulbs.count { $0.done } }

        var spokenCount: String {
            isKnown ? "\(done) of \(bulbs.count) dailies done" : "Dailies status unavailable"
        }

        var spokenDetails: String {
            guard isKnown else { return spokenCount }
            return bulbs.map { "\($0.name), \($0.done ? "done" : "not done")" }.joined(separator: ". ")
        }
    }

    public struct WeeklyRow: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            case notoriousHunt, ridu, lostVoid
        }

        public let kind: Kind
        public let current: Int
        public let max: Int

        public var done: Bool { current >= max }
    }

    public struct Weekly: Hashable, Sendable {
        public let rows: [WeeklyRow]
        public let resetsAt: Date

        public var isKnown: Bool { !rows.isEmpty }
        public var done: Int { rows.count(where: \.done) }
    }

    public struct EndgameClock: Hashable, Sendable {
        public enum Mode: Hashable, Sendable {
            case deadlyAssault(stars: Int?, maxStars: Int, score: Int?)
            case shiyuDefense(rating: String?)
        }

        public let mode: Mode
        public let closes: Date
        public let isComplete: Bool

        public var isAssault: Bool { if case .deadlyAssault = mode { true } else { false } }

        func isClosingSoon(at date: Date) -> Bool {
            !isComplete && closes.timeIntervalSince(date) <= PublicWidgetBoard.urgentWindow
        }
    }

    public struct Endgame: Hashable, Sendable {
        public let assault: EndgameClock?
        public let shiyu: EndgameClock?

        public var closingFirst: EndgameClock? { [assault, shiyu].compactMap { $0 }.min { $0.closes < $1.closes } }
        public var other: EndgameClock? { [assault, shiyu].compactMap { $0 }.first { $0 != closingFirst } }
    }

    public struct Events: Hashable, Sendable {
        /// Still to claim, when the app shared claims; nil under free provisioning, where only `running` is known.
        public let toClaim: Int?
        public let running: Int
        public let nextEnds: Date?
    }

    public struct DoubleDrop: Hashable, Sendable {
        public let kind: EventKind.DoubleDrop
        public let starts: Date
        public let ends: Date
        /// Whole game days the window spans, and how many have passed before today.
        public let days: Int
        public let elapsedDays: Int

        public var name: String { PublicWidgetFormat.name(of: kind) }
    }

    public struct Activity: Hashable, Sendable {
        /// 26 week columns, Monday to Sunday; nil is a day after today.
        public let columns: [[ActivityLampState?]]
        public let months: [String]
        public let activeDays: Int
        public let days: Int
        public let since: GameDay
    }

    public let date: Date
    public let proxy: Proxy?
    public let battery: Battery
    public let dailies: Dailies
    public let weekly: Weekly
    public let endgame: Endgame
    public let events: Events
    public let doubleDrop: DoubleDrop?
    public let activity: Activity?
}

nonisolated public enum PublicWidgetBoard {
    static let urgentWindow: TimeInterval = 24 * 3600
    static let dailyNames = ["Engagement", "Scratch", "Video Store", "Check-in"]

    public static func face(_ source: PublicWidgetSource, uid: GameUID? = nil, at date: Date,
                            kind: PublicWidgetKind? = nil, family: WidgetFamily? = nil) -> PublicWidgetFace {
        face(source, uid: uid, at: date, kind: kind, family: family, makeActivity: activity)
    }

    static func face(_ source: PublicWidgetSource, uid: GameUID?, at date: Date,
                     kind: PublicWidgetKind?, family: WidgetFamily?,
                     makeActivity: (PublicWidgetSnapshot.Activity, GameClock, Date) -> PublicWidgetFace.Activity)
        -> PublicWidgetFace {
        let snapshot = source.snapshot
        let profile = snapshot?.profile(uid)
        let region = profile?.account.region ?? source.fallbackRegion
        let clock = region.clock
        let history: PublicWidgetFace.Activity? = if kind == .battery, family == .systemLarge, let reading = profile?.activity {
            makeActivity(reading, clock, date)
        } else {
            nil
        }
        return PublicWidgetFace(
            date: date,
            proxy: profile.map { .init(uid: $0.id, nickname: $0.account.nickname, region: $0.account.region) },
            battery: battery(snapshot, profile, at: date),
            dailies: dailies(snapshot, profile, clock: clock, at: date),
            weekly: weekly(profile, clock: clock, at: date),
            endgame: endgame(snapshot, profile, catalog: source.endgame, region: region, at: date),
            events: events(snapshot, profile, feed: source.feed, region: region, at: date),
            doubleDrop: doubleDrop(snapshot, feed: source.feed, region: region, at: date),
            activity: history)
    }

    static func battery(_ snapshot: PublicWidgetSnapshot?, _ profile: PublicWidgetSnapshot.Profile?,
                        at date: Date) -> PublicWidgetFace.Battery {
        guard let snapshot, let profile, let reading = profile.battery else {
            return .init(reading: .unlinked, current: nil, max: 240, fullAt: nil, nextChargeAt: nil, cappedSince: nil,
                         meter: CellMeterReading(value: 0, capacity: 240))
        }
        let status: PublicWidgetFace.Battery.Reading = switch snapshot.readStatus(of: profile) {
        case .estimate: .estimate
        case .live, .unread: .live
        }
        let estimate = reading.estimated(at: date)
        let capped = estimate.current >= estimate.max
        let missing = estimate.max - estimate.current
        let next = reading.fullAt.addingTimeInterval(-Double((missing - 1) * BatteryReading.secondsPerCharge))
        return .init(reading: status, current: estimate.current, max: estimate.max, fullAt: reading.fullAt,
                     nextChargeAt: capped || next <= date ? nil : next,
                     cappedSince: capped ? min(reading.fullAt, date) : nil,
                     meter: CellMeterReading(value: estimate.current, capacity: estimate.max))
    }

    static func dailies(_ snapshot: PublicWidgetSnapshot?, _ profile: PublicWidgetSnapshot.Profile?, clock: GameClock,
                        at date: Date) -> PublicWidgetFace.Dailies {
        let today = clock.day(containing: date)
        let resetsAt = clock.start(of: today.adding(days: 1))
        guard let snapshot, let profile, let dailies = profile.dailies, dailies.gameDay == today else {
            return .init(bulbs: dailyNames.map { .init(name: $0, done: false) }, isKnown: false, resetsAt: resetsAt)
        }
        let done = [
            dailies.engagement.current >= dailies.engagement.max,
            dailies.scratchCard == .scratched,
            dailies.videoStore.map { $0 == .running } ?? true,
            snapshot.checkedIn(profile, at: date) == true,
        ]
        return .init(bulbs: zip(dailyNames, done).map { .init(name: $0, done: $1) }, isKnown: true, resetsAt: resetsAt)
    }

    static func weekly(_ profile: PublicWidgetSnapshot.Profile?, clock: GameClock, at date: Date) -> PublicWidgetFace.Weekly {
        let resetsAt = clock.nextWeeklyReset(after: date)
        guard let weekly = profile?.weekly else { return .init(rows: [], resetsAt: resetsAt) }
        func row(_ kind: PublicWidgetFace.WeeklyRow.Kind, _ weekly: TodaySnapshot.Weekly?) -> PublicWidgetFace.WeeklyRow? {
            weekly.map { .init(kind: kind, current: $0.resetsAt <= date ? 0 : $0.meter.current, max: $0.meter.max) }
        }
        let hunt = (weekly.notoriousHunt ?? .fresh(at: date, clock: clock)).rolled(to: date, clock: clock)
        return .init(rows: [.init(kind: .notoriousHunt, current: hunt.clears, max: NotoriousHuntWeek.weeklyRewardedClears),
                            row(.ridu, weekly.ridu), row(.lostVoid, weekly.lostVoidBounty)].compactMap(\.self),
                     resetsAt: resetsAt)
    }

    static func endgame(_ snapshot: PublicWidgetSnapshot?, _ profile: PublicWidgetSnapshot.Profile?,
                        catalog: CatalogEndgame, region: ServerRegion, at date: Date) -> PublicWidgetFace.Endgame {
        let read = profile?.endgame
        let assault: PublicWidgetFace.EndgameClock? = if let cycle = read?.assault, date < cycle.closes {
            .init(mode: .deadlyAssault(stars: cycle.stars, maxStars: cycle.maxStars, score: cycle.score),
                  closes: cycle.closes, isComplete: cycle.stars >= cycle.maxStars)
        } else if let window = snapshot?.assaultWindow, window.opens <= date, date < window.closes {
            .init(mode: .deadlyAssault(stars: nil, maxStars: AssaultCycle.maxStars, score: nil),
                  closes: window.closes, isComplete: false)
        } else {
            catalog.assaultLineup(at: date).map {
                .init(mode: .deadlyAssault(stars: nil, maxStars: AssaultCycle.maxStars, score: nil), closes: $0.closes,
                      isComplete: false)
            }
        }
        let shiyu: PublicWidgetFace.EndgameClock? = if let cycle = read?.shiyu, date < cycle.closes {
            .init(mode: .shiyuDefense(rating: cycle.outcome.rating?.rawValue), closes: cycle.closes,
                  isComplete: cycle.outcome.rating == .sPlus)
        } else {
            .init(mode: .shiyuDefense(rating: nil), closes: catalog.shiyuWindow(at: date, on: region).closes,
                  isComplete: false)
        }
        return .init(assault: assault, shiyu: shiyu)
    }

    static func events(_ snapshot: PublicWidgetSnapshot?, _ profile: PublicWidgetSnapshot.Profile?, feed: [GameEvent],
                       region: ServerRegion, at date: Date) -> PublicWidgetFace.Events {
        if let snapshot, let profile, snapshot.events != nil {
            let toClaim = snapshot.eventsToClaim(by: profile, at: date)
            let running = (snapshot.events ?? []).count { $0.window.status(at: date, on: region) == .active }
            return .init(toClaim: toClaim.count, running: running,
                         nextEnds: toClaim.first.map { $0.window.interval(on: region).end })
        }
        let windows = snapshot?.events?.map(\.window)
            ?? feed.filter { if case .doubleDrop = $0.kind { false } else { true } }.map(\.window)
        let running = windows.filter { $0.status(at: date, on: region) == .active }
        return .init(toClaim: nil, running: running.count, nextEnds: running.map { $0.interval(on: region).end }.min())
    }

    static func doubleDrop(_ snapshot: PublicWidgetSnapshot?, feed: [GameEvent], region: ServerRegion,
                           at date: Date) -> PublicWidgetFace.DoubleDrop? {
        typealias Drop = (kind: EventKind.DoubleDrop, window: EventWindow)
        let shared: [Drop]? = snapshot?.doubleDrops?.map { ($0.kind, $0.window) }
        let drops: [Drop] = shared ?? feed.compactMap { event -> Drop? in
            guard case .doubleDrop(let kind) = event.kind else { return nil }
            return (kind, event.window)
        }
        let running = drops.filter { $0.window.status(at: date, on: region) == .active }
        guard let drop = running.min(by: { $0.window.interval(on: region).end < $1.window.interval(on: region).end })
        else { return nil }
        let window = drop.window.interval(on: region)
        let clock = region.clock
        let first = clock.day(containing: window.start)
        let last = clock.day(containing: window.end.addingTimeInterval(-1))
        return .init(kind: drop.kind, starts: window.start, ends: window.end, days: last.index - first.index + 1,
                     elapsedDays: clock.day(containing: date).index - first.index)
    }

    static func activity(_ activity: PublicWidgetSnapshot.Activity, clock: GameClock,
                         at date: Date) -> PublicWidgetFace.Activity {
        let today = clock.day(containing: date)
        let first = GameWeek(containing: today).monday.adding(days: -7 * (PublicWidgetSnapshot.activityWeeks - 1))
        let columns = (0..<PublicWidgetSnapshot.activityWeeks).map { week in
            (0..<7).map { weekday -> ActivityLampState? in
                let day = first.adding(days: week * 7 + weekday)
                guard day <= today else { return nil }
                let offset = day.index - activity.first.index
                guard activity.days.indices.contains(offset) else { return .off }
                return switch activity.days[offset] {
                case .dailiesComplete: .done
                case .active: .coreDone
                case .noEngagement, .unobserved: .off
                }
            }
        }
        var months: [String] = []
        for index in first.index...today.index {
            let month = PublicWidgetFormat.month(of: GameDay(index: index))
            if months.last != month { months.append(month) }
        }
        return .init(columns: columns, months: months, activeDays: activity.activeDays,
                     days: max(0, today.index - activity.since.index + 1), since: activity.since)
    }
}

nonisolated extension ServerRegion {
    static func nearest(to zone: TimeZone) -> ServerRegion {
        let offset = zone.secondsFromGMT()
        return allCases.min { abs($0.utcOffsetSeconds - offset) < abs($1.utcOffsetSeconds - offset) } ?? .america
    }
}

nonisolated extension ShiyuCycle.Outcome {
    var rating: ShiyuCycle.Rating? {
        if case .cleared(let rating, _, _) = self { rating } else { nil }
    }
}
