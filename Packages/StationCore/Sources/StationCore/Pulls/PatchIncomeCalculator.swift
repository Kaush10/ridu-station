import Foundation

public struct PatchIncomeCalculator: Sendable {
    public enum Plan: String, Codable, CaseIterable, Sendable {
        case f2p
        case interKnotPass
        case passAndCityFund

        var sources: [Source] {
            let free: [Source] = [.dailies, .hollowZero, .shiyuDefense, .deadlyAssault, .checkIn, .scratchCard,
                                  .maintenance, .livestream, .events]
            switch self {
            case .f2p: return free
            case .interKnotPass: return free + [.membershipDaily, .membershipMonochrome]
            case .passAndCityFund: return free + [.membershipDaily, .membershipMonochrome, .cityFund]
            }
        }
    }

    public enum Source: String, Codable, CaseIterable, Sendable {
        case dailies, hollowZero, shiyuDefense, deadlyAssault, checkIn, scratchCard, maintenance, livestream, events
        case membershipDaily, membershipMonochrome, cityFund
    }

    public struct Rates: Hashable, Codable, Sendable {
        public var dailyPolychromes = 60
        public var hollowZeroPolychromesPerWeek = 160
        public var shiyuDefensePolychromesPerCycle = 720
        public var deadlyAssaultPolychromesPerCycle = 300
        public var endgameCycleDays = 14
        public var checkInPolychromesByDayOfMonth = [5: 20, 13: 20, 20: 20]
        public var scratchCardPolychromesPerDay = 5
        public var maintenancePolychromesPerPatch = 600
        public var livestreamPolychromesPerPatch = 300
        public var livestreamLeadDays = 12
        public var eventPolychromesPerPatch = 3000
        public var patchDays = 42
        public var membershipPolychromesPerDay = 90
        public var membershipMonochromePerPurchase = 300
        public var membershipDays = 30
        public var cityFundPolychromesPerSeason = 780
        public var cityFundEncryptedMasterTapesPerSeason = 4

        public init() {}
    }

    public struct Schedule: Hashable, Codable, Sendable {
        public let nextShiyuDefenseReset: Date
        public let nextDeadlyAssaultReset: Date
        public let nextPatchStart: Date
        public let nextMembershipPurchase: Date?

        public init(nextShiyuDefenseReset: Date, nextDeadlyAssaultReset: Date, nextPatchStart: Date,
                    nextMembershipPurchase: Date? = nil) {
            self.nextShiyuDefenseReset = nextShiyuDefenseReset
            self.nextDeadlyAssaultReset = nextDeadlyAssaultReset
            self.nextPatchStart = nextPatchStart
            self.nextMembershipPurchase = nextMembershipPurchase
        }
    }

    public struct Line: Hashable, Sendable {
        public let source: Source
        public let rule: String
        public let count: Int
        public let polychromes: Int
        public let encryptedMasterTapes: Int
    }

    public struct Projection: Hashable, Sendable {
        public let plan: Plan
        public let lines: [Line]

        public var polychromes: Int { lines.reduce(0) { $0 + $1.polychromes } }
        public var encryptedMasterTapes: Int { lines.reduce(0) { $0 + $1.encryptedMasterTapes } }

        public func limitedPulls(startingFrom wallet: PullWallet) -> Int {
            (wallet.adding(polychromes: polychromes, encryptedMasterTapes: encryptedMasterTapes) ?? wallet).limitedPulls
        }
    }

    public let region: ServerRegion
    public let rates: Rates

    public init(region: ServerRegion, rates: Rates = Rates()) {
        self.region = region
        self.rates = rates
    }

    public func project(_ plan: Plan, from now: Date, until target: Date, schedule: Schedule,
                        alreadyClaimed: Set<Source> = []) -> Projection {
        let window = PullIncomeWindow(clock: region.clock, now: now, target: target)
        let lines = plan.sources.map { source in
            line(for: source, in: window, schedule: schedule, claimed: alreadyClaimed.contains(source))
        }
        return Projection(plan: plan, lines: lines)
    }

    private func line(for source: Source, in window: PullIncomeWindow, schedule: Schedule, claimed: Bool) -> Line {
        let rates = rates
        let current = claimed || window.isEmpty ? 0 : 1
        let cycle = Double(rates.endgameCycleDays * 86_400)
        let patch = Double(rates.patchDays * 86_400)
        switch source {
        case .dailies:
            return polychromeLine(source, "\(rates.dailyPolychromes) per game day",
                                  window.dayCount(claimingToday: !claimed), rates.dailyPolychromes)
        case .hollowZero:
            return polychromeLine(source, "\(rates.hollowZeroPolychromesPerWeek) per game week",
                                  window.weeks - 1 + current, rates.hollowZeroPolychromesPerWeek)
        case .shiyuDefense:
            return polychromeLine(source, "\(rates.shiyuDefensePolychromesPerCycle) per \(rates.endgameCycleDays)-day cycle",
                                  window.occurrences(from: schedule.nextShiyuDefenseReset, every: cycle) + current,
                                  rates.shiyuDefensePolychromesPerCycle)
        case .deadlyAssault:
            return polychromeLine(source, "\(rates.deadlyAssaultPolychromesPerCycle) per \(rates.endgameCycleDays)-day cycle",
                                  window.occurrences(from: schedule.nextDeadlyAssaultReset, every: cycle) + current,
                                  rates.deadlyAssaultPolychromesPerCycle)
        case .checkIn:
            let table = rates.checkInPolychromesByDayOfMonth
            var count = 0
            var total = 0
            if let range = window.dayIndexRange(claimingToday: !claimed), !table.isEmpty {
                let firstDay = GameDay(index: range.lowerBound)
                let lastDay = GameDay(index: range.upperBound)
                var year = firstDay.year, month = firstDay.month
                let endYear = lastDay.year, endMonth = lastDay.month
                let startD = firstDay.day, endD = lastDay.day
                while year < endYear || (year == endYear && month <= endMonth) {
                    let monthMax = Self.daysInMonth(month, year: year)
                    let minD = (year == firstDay.year && month == firstDay.month) ? startD : 1
                    let maxD = (year == endYear && month == endMonth) ? endD : monthMax
                    for (dayOfMonth, reward) in table where dayOfMonth >= minD && dayOfMonth <= maxD {
                        count &+= 1
                        total &+= reward
                    }
                    month &+= 1
                    if month > 12 { month = 1; year &+= 1 }
                }
            }
            let days = table == Self.defaultCheckInDays
                ? Self.defaultCheckInDaysLabel
                : table.keys.sorted().map(String.init).joined(separator: ", ")
            return Line(source: source, rule: "HoYoLAB check-in rewards on days \(days) of each month",
                        count: count, polychromes: total, encryptedMasterTapes: 0)
        case .scratchCard:
            return polychromeLine(source, "\(rates.scratchCardPolychromesPerDay) per game day, expected",
                                  window.dayCount(claimingToday: !claimed), rates.scratchCardPolychromesPerDay)
        case .maintenance:
            return polychromeLine(source, "\(rates.maintenancePolychromesPerPatch) per patch update (maintenance + fix compensation)",
                                  window.occurrences(from: schedule.nextPatchStart, every: patch),
                                  rates.maintenancePolychromesPerPatch)
        case .livestream:
            let livestream = schedule.nextPatchStart.addingTimeInterval(-Double(rates.livestreamLeadDays * 86_400))
            return polychromeLine(source,
                                  "\(rates.livestreamPolychromesPerPatch) per livestream, \(rates.livestreamLeadDays) days before a patch",
                                  window.occurrences(from: livestream, every: patch), rates.livestreamPolychromesPerPatch)
        case .events:
            let days = window.dayCount(claimingToday: true)
            return Line(source: source,
                        rule: "\(rates.eventPolychromesPerPatch) per \(rates.patchDays)-day patch, spread by game day",
                        count: days, polychromes: spread(rates.eventPolychromesPerPatch, over: days),
                        encryptedMasterTapes: 0)
        case .membershipDaily:
            return polychromeLine(source, "\(rates.membershipPolychromesPerDay) per game day while the membership runs",
                                  window.dayCount(claimingToday: !claimed), rates.membershipPolychromesPerDay)
        case .membershipMonochrome:
            let purchase = schedule.nextMembershipPurchase ?? window.now
            return polychromeLine(source,
                                  "\(rates.membershipMonochromePerPurchase) Monochrome per \(rates.membershipDays)-day purchase, 1:1 to Polychrome",
                                  window.occurrences(from: purchase, every: Double(rates.membershipDays * 86_400),
                                                     includingNow: !claimed),
                                  rates.membershipMonochromePerPurchase)
        case .cityFund:
            let days = window.dayCount(claimingToday: true)
            return Line(source: source,
                        rule: "\(rates.cityFundPolychromesPerSeason) Polychromes and \(rates.cityFundEncryptedMasterTapesPerSeason) Encrypted Master Tapes per \(rates.patchDays)-day season, spread by game day",
                        count: days, polychromes: spread(rates.cityFundPolychromesPerSeason, over: days),
                        encryptedMasterTapes: spread(rates.cityFundEncryptedMasterTapesPerSeason, over: days))
        }
    }

    private static let defaultCheckInDays = Rates().checkInPolychromesByDayOfMonth
    private static let defaultCheckInDaysLabel = defaultCheckInDays.keys.sorted().map(String.init).joined(separator: ", ")

    private static func daysInMonth(_ month: Int, year: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: 31
        case 4, 6, 9, 11: 30
        case 2: (year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)) ? 29 : 28
        default: 30
        }
    }

    private func spread(_ perPatch: Int, over days: Int) -> Int {
        rates.patchDays > 0 ? perPatch * days / rates.patchDays : 0
    }

    private func polychromeLine(_ source: Source, _ rule: String, _ count: Int, _ each: Int) -> Line {
        Line(source: source, rule: rule, count: max(0, count), polychromes: max(0, count) * each,
             encryptedMasterTapes: 0)
    }
}

struct PullIncomeWindow {
    let clock: GameClock
    let now: Date
    let target: Date
    let today: GameDay
    let lastDay: GameDay

    init(clock: GameClock, now: Date, target: Date) {
        self.clock = clock
        self.now = now
        self.target = target
        self.today = clock.day(containing: now)
        self.lastDay = clock.day(containing: target)
    }

    var isEmpty: Bool { target < now }

    func dayIndexRange(claimingToday: Bool) -> ClosedRange<Int>? {
        guard !isEmpty else { return nil }
        let first = claimingToday ? today.index : today.index + 1
        guard first <= lastDay.index else { return nil }
        return first...lastDay.index
    }

    func dayCount(claimingToday: Bool) -> Int {
        guard let range = dayIndexRange(claimingToday: claimingToday) else { return 0 }
        return range.count
    }

    func days(claimingToday: Bool) -> [GameDay] {
        guard let range = dayIndexRange(claimingToday: claimingToday) else { return [] }
        return range.map(GameDay.init(index:))
    }

    var weeks: Int {
        guard !isEmpty else { return 0 }
        return (GameWeek(containing: lastDay).monday.index - GameWeek(containing: today).monday.index) / 7 + 1
    }

    func occurrences(from first: Date, every interval: TimeInterval, includingNow: Bool = false) -> Int {
        guard interval > 0, first <= target else { return 0 }
        let tFirst = first.timeIntervalSinceReferenceDate
        let tNow = now.timeIntervalSinceReferenceDate
        let tTarget = target.timeIntervalSinceReferenceDate
        guard tFirst.isFinite, tNow.isFinite, tTarget.isFinite else { return 0 }

        var kStart: Int
        if tFirst > tNow || (includingNow && tFirst == tNow) {
            kStart = 0
        } else {
            let approx = ((tNow - tFirst) / interval).rounded(.down)
            guard approx < Double(Int.max - 2) else { return 0 }
            kStart = max(0, Int(approx))
            while true {
                let t = tFirst + Double(kStart) * interval
                if t > tNow || (includingNow && t == tNow) { break }
                kStart &+= 1
            }
        }

        let approxEnd = ((tTarget - tFirst) / interval).rounded(.down)
        guard approxEnd >= 0, approxEnd < Double(Int.max - 2) else {
            var count = 0
            var instant = first
            while instant <= target {
                if instant > now || (includingNow && instant == now) { count += 1 }
                instant.addTimeInterval(interval)
            }
            return count
        }
        var kEnd = Int(approxEnd)
        while tFirst + Double(kEnd &+ 1) * interval <= tTarget { kEnd &+= 1 }
        while kEnd >= 0 && tFirst + Double(kEnd) * interval > tTarget { kEnd &-= 1 }
        return max(0, kEnd - kStart + 1)
    }
}
