import Foundation

public enum WatchThemeAccent: String, Codable, Hashable, Sendable {
    case phosphorGreen

    /// A newer iPhone may send a tint this Watch build doesn't know; it keeps the default.
    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = WatchThemeAccent(rawValue: raw) ?? .phosphorGreen
    }
}

/// Everything the Apple Watch shows, sent by the iPhone as one small payload. The Watch reads it offline, so
/// anything that changes with time is a function of a date rather than a stored flag.
public struct WatchStationSnapshot: Hashable, Codable, Sendable {
    public static let schemaVersion = 1
    public static let timerLimit = 5
    public static let eventLimit = 3
    /// Longest proxy name or row title sent, so the payload stays inside its byte budget.
    public static let textLimit = 48

    public struct Battery: Hashable, Codable, Sendable {
        public static let bayCount = 4
        public static let pointsPerBay = 60

        public let current: Int
        public let max: Int
        /// Nil when the battery was already at cap when read.
        public let fullAt: Date?
        public let observedAt: Date

        public init(current: Int, max: Int, fullAt: Date?, observedAt: Date) {
            self.current = current
            self.max = max
            self.fullAt = fullAt
            self.observedAt = observedAt
        }

        public init(_ reading: BatteryReading, observedAt: Date) {
            self.init(current: reading.current, max: reading.max,
                      fullAt: reading.current < reading.max ? reading.fullAt : nil, observedAt: observedAt)
        }

        /// Keep the wire values intact, but never project negative charge or charge toward an invalid cap.
        public func projectedBattery(at date: Date) -> Int {
            let charge = Swift.max(0, current)
            guard max > 0, let fullAt else { return charge }
            return BatteryReading(current: charge, max: max, fullAt: fullAt, provenance: .live(readAt: observedAt))
                .estimated(at: date).current
        }

        public enum Level: Hashable, Sendable {
            case charging
            /// Full within the hour.
            case nearCap
            case full
            /// Points past cap. The battery doesn't charge again until they're spent.
            case overflow(Int)
        }

        public static let nearCapWindow: TimeInterval = 3600

        public func level(at date: Date) -> Level {
            let value = projectedBattery(at: date)
            let capacity = Swift.max(0, max)
            if value > capacity { return .overflow(value - capacity) }
            if value == capacity { return .full }
            guard let fullAt, fullAt.timeIntervalSince(date) <= Self.nearCapWindow else { return .charging }
            return .nearCap
        }

        /// Fill of each 60-point bay, 0...1, lowest bay first.
        public func bayFillFractions(at date: Date) -> [Double] {
            let value = projectedBattery(at: date)
            return (0..<Self.bayCount).map { bay in
                let points = Swift.min(Swift.max(value - bay * Self.pointsPerBay, 0), Self.pointsPerBay)
                return Double(points) / Double(Self.pointsPerBay)
            }
        }

        /// Maximum refill span scheduled for offline charge milestones (7 days), bounding skewed or corrupt timestamps.
        static let maxMilestoneHorizon: TimeInterval = 7 * 24 * 3600

        /// Up to `limit` charge moments after `date`, ascending and ending at cap. When more charges remain than
        /// `limit`, they are thinned evenly.
        public func nextMilestoneDates(from date: Date, limit: Int) -> [Date] {
            guard let fullAt, limit > 0, fullAt > date else { return [] }
            let secondsUntilFull = fullAt.timeIntervalSince(date)
            guard secondsUntilFull.isFinite, secondsUntilFull > 0,
                  secondsUntilFull <= Self.maxMilestoneHorizon else { return [] }
            let charge = Double(BatteryReading.secondsPerCharge)
            let ticks = (secondsUntilFull / charge).rounded(.up)
            guard let rawRemaining = Int(exactly: ticks), rawRemaining >= 0 else { return [] }
            let remaining = Swift.max(1, rawRemaining)
            let every = (remaining - 1) / limit + 1
            return stride(from: 0, to: remaining, by: every)
                .map { fullAt.addingTimeInterval(-Double($0) * charge) }
                .filter { $0 > date }
                .reversed()
        }

        /// Up to `limit` charge moments in `(date, horizonEnd]`, ascending.
        func nextMilestoneDates(from date: Date, through horizonEnd: Date, limit: Int) -> [Date] {
            guard let fullAt, limit > 0, fullAt > date, horizonEnd > date else { return [] }
            let secondsUntilFull = fullAt.timeIntervalSince(date)
            guard secondsUntilFull.isFinite, secondsUntilFull > 0,
                  secondsUntilFull <= Self.maxMilestoneHorizon else { return [] }
            if fullAt <= horizonEnd {
                return nextMilestoneDates(from: date, limit: limit)
            }
            let charge = Double(BatteryReading.secondsPerCharge)
            let hiddenSeconds = fullAt.timeIntervalSince(horizonEnd)
            guard hiddenSeconds.isFinite, hiddenSeconds >= 0 else { return [] }
            let firstTicks = (hiddenSeconds / charge).rounded(.up)
            let lastTicks = (secondsUntilFull / charge).rounded(.up)
            guard let firstOffset = Int(exactly: firstTicks),
                  let lastOffsetExclusive = Int(exactly: lastTicks),
                  firstOffset >= 0, lastOffsetExclusive > firstOffset else { return [] }
            let count = lastOffsetExclusive - firstOffset
            let every = (count - 1) / limit + 1
            return stride(from: firstOffset, to: lastOffsetExclusive, by: every)
                .map { fullAt.addingTimeInterval(-Double($0) * charge) }
                .filter { $0 > date && $0 <= horizonEnd }
                .reversed()
        }
    }

    public struct Dailies: Hashable, Codable, Sendable {
        public let engagementCurrent: Int
        public let engagementMax: Int
        public let scratchCard: TodaySnapshot.ScratchCard
        public let videoStore: TodaySnapshot.VideoStore?
        public var checkInSignedToday: Bool?
        public var canClaimCheckIn: Bool
        public let interKnotDaysLeft: Int?
        public let interKnotClaimedToday: Bool?
        /// The daily reset that ends the game day these were read on.
        public let resetsAt: Date

        public init(engagementCurrent: Int, engagementMax: Int, scratchCard: TodaySnapshot.ScratchCard,
                    videoStore: TodaySnapshot.VideoStore?, checkInSignedToday: Bool?, canClaimCheckIn: Bool,
                    interKnotDaysLeft: Int?, interKnotClaimedToday: Bool?, resetsAt: Date) {
            self.engagementCurrent = engagementCurrent
            self.engagementMax = engagementMax
            self.scratchCard = scratchCard
            self.videoStore = videoStore
            self.checkInSignedToday = checkInSignedToday
            self.canClaimCheckIn = canClaimCheckIn
            self.interKnotDaysLeft = interKnotDaysLeft
            self.interKnotClaimedToday = interKnotClaimedToday
            self.resetsAt = resetsAt
        }

        // Server days use fixed UTC offsets, even when the device changes time zones.
        var startsAt: Date { resetsAt.addingTimeInterval(-86_400) }

        public func isCurrent(at date: Date) -> Bool { startsAt <= date && date < resetsAt }

        public enum Ritual: CaseIterable, Hashable, Sendable {
            case engagement, scratchCard, videoStore, checkIn
        }

        public enum RitualState: Hashable, Sendable {
            case done
            case open
            /// Waiting on the player now: the Video Store's revenue is ready to collect.
            case ready
            case unknown
        }

        public func state(of ritual: Ritual) -> RitualState {
            switch ritual {
            case .engagement: engagementCurrent >= engagementMax ? .done : .open
            case .scratchCard: scratchCard == .scratched ? .done : .open
            case .videoStore:
                switch videoStore {
                case .running: .done
                case .revenueReady: .ready
                case .closed: .open
                case nil: .unknown
                }
            case .checkIn: checkInSignedToday.map { $0 ? .done : .open } ?? .unknown
            }
        }
    }

    public struct Weeklies: Hashable, Codable, Sendable {
        public let riduWeekly: TodaySnapshot.Weekly?
        public let lostVoidBounty: TodaySnapshot.Weekly?
        public let notoriousHuntClears: Int?
        public let notoriousHuntMax: Int
        public let weeklyResetsAt: Date?

        public init(riduWeekly: TodaySnapshot.Weekly?, lostVoidBounty: TodaySnapshot.Weekly?, notoriousHuntClears: Int?,
                    notoriousHuntMax: Int = NotoriousHuntWeek.weeklyRewardedClears, weeklyResetsAt: Date?) {
            self.riduWeekly = riduWeekly
            self.lostVoidBounty = lostVoidBounty
            self.notoriousHuntClears = notoriousHuntClears
            self.notoriousHuntMax = notoriousHuntMax
            self.weeklyResetsAt = weeklyResetsAt
        }
    }

    public struct Deadline: Hashable, Codable, Sendable {
        public enum Kind: Hashable, Codable, Sendable {
            /// Nil when no linked account has read the cycle.
            case shiyuDefense(ShiyuCycle.Outcome?)
            case deadlyAssault(stars: Int?, maxStars: Int)
            case doubleDrop
            case event

            var isEvent: Bool {
                switch self {
                case .doubleDrop, .event: true
                case .shiyuDefense, .deadlyAssault: false
                }
            }
        }

        public static let urgentWindow: TimeInterval = 48 * 3600

        public let kind: Kind
        public let title: String
        public let closesAt: Date

        public init(kind: Kind, title: String, closesAt: Date) {
            self.kind = kind
            self.title = WatchStationSnapshot.limitedText(title)
            self.closesAt = closesAt
        }

        /// Shiyu Defense not yet cleared with less than 48 hours left.
        public func isUrgent(at date: Date) -> Bool {
            guard case .shiyuDefense(let outcome?) = kind else { return false }
            if case .cleared = outcome { return false }
            let left = closesAt.timeIntervalSince(date)
            return left > 0 && left < Self.urgentWindow
        }
    }

    public var results: PublicWidgetSnapshot.Endgame?
    public var finishesUnlocked: Bool?
    public var checkedInArt: Data?
    public var isEstimate: Bool?
    public let schemaVersion: Int
    public var revision: UInt64?
    public var syncedAt: Date
    public let uid: GameUID?
    public let proxyName: String?
    public let region: ServerRegion
    public let themeAccent: WatchThemeAccent
    public let battery: Battery?
    public var dailies: Dailies?
    public let weeklies: Weeklies
    /// Soonest first, at most `timerLimit`.
    public private(set) var timers: [Deadline]

    public init(syncedAt: Date, proxyName: String?, region: ServerRegion, themeAccent: WatchThemeAccent = .phosphorGreen,
                battery: Battery?, dailies: Dailies?, weeklies: Weeklies, timers: [Deadline],
                uid: GameUID? = nil, revision: UInt64? = nil) {
        schemaVersion = Self.schemaVersion
        self.revision = revision
        self.syncedAt = syncedAt
        self.uid = uid
        self.proxyName = proxyName.map(Self.limitedText)
        self.region = region
        self.themeAccent = themeAccent
        self.battery = battery
        self.dailies = dailies
        self.weeklies = weeklies
        self.timers = Self.soonest(timers)
    }

    public func openTimers(at date: Date) -> [Deadline] {
        timers.filter { $0.closesAt > date }
    }

    /// Strips checked-in artwork bytes for Watch complications that never render images across timeline entries.
    public var withoutArtwork: Self {
        var copy = self
        copy.checkedInArt = nil
        return copy
    }

    /// Whether the Watch would show anything different, regardless of sync time or revision.
    public func hasSameContent(as other: WatchStationSnapshot) -> Bool {
        var other = other
        other.revision = revision
        other.syncedAt = syncedAt
        return self == other
    }

    /// Fills what this launch hasn't read yet from the snapshot sent before: event rows until the events feed
    /// answers, and a confirmed check-in for the same UID and game day.
    public func keepingUnread(from previous: WatchStationSnapshot?, eventsKnown: Bool,
                              preserveCheckIn: Bool = true) -> WatchStationSnapshot {
        guard let previous else { return self }
        var kept = self
        let sameEventProfile = previous.uid == uid && (uid != nil || previous.proxyName == proxyName)
        if !eventsKnown, previous.region == region, sameEventProfile {
            let events = previous.openTimers(at: syncedAt).filter(\.kind.isEvent)
            kept.timers = Self.soonest(timers.filter { !$0.kind.isEvent } + events)
        }
        if preserveCheckIn, let uid, uid == previous.uid, let today = dailies,
           let before = previous.dailies, before.resetsAt == today.resetsAt, before.checkInSignedToday == true {
            kept.dailies?.checkInSignedToday = true
            kept.dailies?.canClaimCheckIn = false
        }
        return kept
    }

    private static func limitedText(_ text: String) -> String {
        var bytesLeft = 4 * textLimit
        return String(text.prefix(textLimit).prefix { character in
            bytesLeft -= character.utf8.count
            return bytesLeft >= 0
        })
    }

    var hasValidTimers: Bool {
        guard timers.count <= Self.timerLimit else { return false }
        var i = 1
        while i < timers.count {
            let prev = timers[i &- 1]
            let cur = timers[i]
            if (prev.closesAt, prev.title) > (cur.closesAt, cur.title) { return false }
            i &+= 1
        }
        return true
    }

    private static func soonest(_ timers: [Deadline]) -> [Deadline] {
        Array(timers.sorted { ($0.closesAt, $0.title) < ($1.closesAt, $1.title) }.prefix(timerLimit))
    }
}
