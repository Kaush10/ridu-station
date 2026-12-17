import Foundation
import StationCore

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

        public let reading: Reading
        public let current: Int?
        public let max: Int
        public let fullAt: Date?
        public let nextChargeAt: Date?
        public let cappedSince: Date?

        public var isCapped: Bool { cappedSince != nil }
        public var isEstimate: Bool { reading == .estimate }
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

        public var spokenCount: String {
            isKnown ? "\(done) of \(bulbs.count) dailies done" : "Dailies status unavailable"
        }

        public var spokenDetails: String {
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

        public init(mode: Mode, closes: Date, isComplete: Bool) {
            self.mode = mode
            self.closes = closes
            self.isComplete = isComplete
        }

        public var isAssault: Bool { if case .deadlyAssault = mode { true } else { false } }

        public func isClosingSoon(at date: Date) -> Bool {
            !isComplete && closes.timeIntervalSince(date) < PublicWidgetBoard.urgentWindow
        }
    }

    public struct Endgame: Hashable, Sendable {
        public let assault: EndgameClock?
        public let shiyu: EndgameClock?

        public var closingFirst: EndgameClock? { [assault, shiyu].compactMap { $0 }.min { $0.closes < $1.closes } }
    }

    public struct DoubleDrop: Hashable, Sendable {
        public let kind: EventKind.DoubleDrop
        public let ends: Date

        public var name: String {
            switch kind {
            case .areaPatrol: "Area Patrol"
            case .combatSimulation: "Combat Simulation"
            case .routineCleanup: "Routine Cleanup"
            }
        }
    }

    public let date: Date
    public let proxy: Proxy?
    public let battery: Battery
    public let dailies: Dailies
    public let weekly: Weekly
    public let endgame: Endgame
    public let doubleDrop: DoubleDrop?
    public let readAt: Date?
    public let results: PublicWidgetSnapshot.Endgame?
    public let passDays: Int?
    public let engagement: TodaySnapshot.Meter?
    public let reserve: Int?
}

nonisolated public enum PublicWidgetBoard {
    static let urgentWindow: TimeInterval = 24 * 3600
    static let dailyNames = ["Engagement", "Scratch", "Video Store", "Check-in"]

    public static func face(_ source: PublicWidgetSource, uid: GameUID? = nil, at date: Date) -> PublicWidgetFace {
        let snapshot = source.snapshot
        let profile = snapshot?.profile(uid)
        let region = profile?.account.region ?? source.fallbackRegion
        let clock = region.clock
        return PublicWidgetFace(
            date: date,
            proxy: profile.map { .init(uid: $0.id, nickname: $0.account.nickname, region: $0.account.region) },
            battery: battery(snapshot, profile, at: date),
            dailies: dailies(snapshot, profile, clock: clock, at: date),
            weekly: weekly(profile, clock: clock, at: date),
            endgame: endgame(snapshot, profile, catalog: source.endgame, region: region, at: date),
            doubleDrop: doubleDrop(snapshot, feed: source.feed, region: region, at: date),
            readAt: profile?.readAt, results: profile?.endgame,
            passDays: profile?.pass?.daysLeft(at: date),
            engagement: profile?.dailies.flatMap { $0.resetsAt > date ? $0.engagement : nil },
            reserve: profile?.battery?.backupEstimate(at: date)?.gainedSinceCap)
    }

    static func battery(_ snapshot: PublicWidgetSnapshot?, _ profile: PublicWidgetSnapshot.Profile?,
                        at date: Date) -> PublicWidgetFace.Battery {
        guard let snapshot, let profile, let reading = profile.battery else {
            return .init(reading: .unlinked, current: nil, max: 240, fullAt: nil, nextChargeAt: nil, cappedSince: nil)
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
                     cappedSince: capped ? min(reading.fullAt, date) : nil)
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
            dailies.videoStore.map { $0 == .running } ?? false,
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
        } else if profile?.id == snapshot?.selectedUID, let window = snapshot?.assaultWindow, window.opens <= date, date < window.closes {
            .init(mode: .deadlyAssault(stars: nil, maxStars: AssaultCycle.maxStars, score: nil),
                  closes: window.closes, isComplete: false)
        } else {
            catalog.assaultLineup(at: date).map {
                .init(mode: .deadlyAssault(stars: nil, maxStars: AssaultCycle.maxStars, score: nil), closes: $0.closes,
                      isComplete: false)
            }
        }
        let shiyu: PublicWidgetFace.EndgameClock? = if let cycle = read?.shiyu, date < cycle.closes {
            .init(mode: .shiyuDefense(rating: cycle.rating?.rawValue), closes: cycle.closes,
                  isComplete: cycle.rating == .sPlus)
        } else {
            .init(mode: .shiyuDefense(rating: nil), closes: catalog.shiyuWindow(at: date, on: region).closes,
                  isComplete: false)
        }
        return .init(assault: assault, shiyu: shiyu)
    }

    static func doubleDrop(_ snapshot: PublicWidgetSnapshot?, feed: [GameEvent], region: ServerRegion,
                           at date: Date) -> PublicWidgetFace.DoubleDrop? {
        if let snapshot, snapshot.doubleDrops != nil {
            return snapshot.activeDoubleDrop(at: date, on: region).map {
                .init(kind: $0.kind, ends: $0.window.interval(on: region).end)
            }
        }
        return feed.compactMap { event -> PublicWidgetFace.DoubleDrop? in
            guard case .doubleDrop(let kind) = event.kind, event.window.status(at: date, on: region) == .active else { return nil }
            return .init(kind: kind, ends: event.window.interval(on: region).end)
        }.min { $0.ends < $1.ends }
    }
}
