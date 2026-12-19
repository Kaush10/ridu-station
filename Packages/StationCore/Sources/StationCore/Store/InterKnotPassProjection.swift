import Foundation

public struct InterKnotPassProjection: Hashable, Sendable {
    public enum DayState: Hashable, Sendable {
        case claimed, missed, waiting, unobserved, toCome, outside
    }

    public struct Day: Hashable, Sendable {
        public let day: GameDay
        public let state: DayState
    }

    public struct Counts: Hashable, Sendable {
        public private(set) var claimed = 0
        public private(set) var missed = 0
        public private(set) var waiting = 0
        /// Includes today's waiting claim when its status is unknown.
        public private(set) var unverified = 0

        fileprivate mutating func add(_ claim: InterKnotMembershipHistory.Claim?, isToday: Bool) {
            switch claim {
            case .claimed: claimed += 1
            case .unclaimed: if !isToday { missed += 1 }
            case .unverified: unverified += 1
            case nil: if isToday { unverified += 1 }
            }
            if isToday, claim != .claimed { waiting += 1 }
        }
    }

    public static let blockLength = 30
    public static let polychromesPerBlock = blockLength * TodaySnapshot.InterKnotPass.dailyPolychromes

    public let today: GameDay
    public let firstObservedDay: GameDay?
    public let isLastDay: Bool
    public let claimToday: InterKnotMembershipHistory.Claim
    public var showsWaitingClock: Bool { claimToday == .unclaimed }
    public let polychromesToCome: Int
    public let lifetimeCounts: Counts
    public let blockCounts: Counts
    public let claimedPercent: Int?
    public var totalCollectedPolychromes: Int {
        let (product, overflow) = lifetimeCounts.claimed.multipliedReportingOverflow(
            by: TodaySnapshot.InterKnotPass.dailyPolychromes
        )
        return overflow ? Int.max : product
    }
    public var worthPulls: Int { totalCollectedPolychromes / 160 }
    public var blockCollectedPolychromes: Int {
        let (product, overflow) = blockCounts.claimed.multipliedReportingOverflow(
            by: TodaySnapshot.InterKnotPass.dailyPolychromes
        )
        return overflow ? Int.max : product
    }

    public let firstBlockDay: GameDay
    public let lastBlockDay: GameDay
    public var dayInBlock: Int { today.index - firstBlockDay.index + 1 }
    public let queuedDays: Int
    public let barStrip: [Day]
    public let calendarWeeks: [[Day]]

    init(today: GameDay, firstObservedDay: GameDay?, finalClaimDay: GameDay,
         claims: [GameDay: InterKnotMembershipHistory.Claim]) {
        let blockLength = Self.blockLength
        let remainingSpan: Int
        if finalClaimDay >= today {
            let (diff, overflow) = finalClaimDay.index.subtractingReportingOverflow(today.index)
            remainingSpan = overflow ? Int.max : diff
        } else {
            remainingSpan = 0
        }
        let queuedDays = (remainingSpan / blockLength) * blockLength
        let last = finalClaimDay.adding(days: -queuedDays)
        let first = last.adding(days: 1 - blockLength)
        self.today = today
        self.firstObservedDay = firstObservedDay
        isLastDay = finalClaimDay == today
        claimToday = claims[today] ?? .unverified
        let claimsLeft: Int
        if finalClaimDay >= today {
            let todayBonus = claims[today] == .claimed ? 0 : 1
            let (total, overflow) = remainingSpan.addingReportingOverflow(todayBonus)
            claimsLeft = overflow ? Int.max : total
        } else {
            claimsLeft = 0
        }
        let (polychromes, polyOverflow) = claimsLeft.multipliedReportingOverflow(
            by: TodaySnapshot.InterKnotPass.dailyPolychromes
        )
        polychromesToCome = polyOverflow ? Int.max : polychromes
        self.queuedDays = queuedDays
        firstBlockDay = first
        lastBlockDay = last

        var lifetime = Counts()
        var block = Counts()
        for (day, claim) in claims where day < today {
            lifetime.add(claim, isToday: false)
            if (first...last).contains(day) { block.add(claim, isToday: false) }
        }
        // A claimed today counts toward the rate; a waiting today is not a miss yet, so it stays out. Day one with
        // today claimed reads 100%, not a dash above "claimed · 0 missed".
        let claimedToday = claims[today] == .claimed ? 1 : 0
        let observed = lifetime.claimed + lifetime.missed + lifetime.unverified + claimedToday
        claimedPercent = observed == 0 ? nil
            : Int((100 * Double(lifetime.claimed + claimedToday) / Double(observed)).rounded())
        lifetime.add(claims[today], isToday: true)
        if (first...last).contains(today) {
            block.add(claims[today], isToday: true)
        }
        lifetimeCounts = lifetime
        blockCounts = block

        let strip = (0..<blockLength).map { offset in
            let day = first.adding(days: offset)
            let state: DayState
            if day > today {
                state = .toCome
            } else if day == today {
                state = claims[day] == .claimed ? .claimed : .waiting
            } else {
                switch claims[day] {
                case .claimed: state = .claimed
                case .unclaimed: state = .missed
                case .unverified, nil: state = .unobserved
                }
            }
            return Day(day: day, state: state)
        }
        barStrip = strip
        let firstMonday = GameWeek(containing: first).monday
        let lastMonday = GameWeek(containing: last).monday
        calendarWeeks = stride(from: firstMonday.index, through: lastMonday.index, by: 7).map { monday in
            (0..<7).map { weekday in
                let day = GameDay(index: monday + weekday)
                let offset = day.index - first.index
                return strip.indices.contains(offset) ? strip[offset] : Day(day: day, state: .outside)
            }
        }
    }
}
