import Foundation

extension PatchIncomeCalculator.Schedule {
    /// The next Shiyu and Assault resets from the catalog's calendar, else stepped on by whole cycles from the last
    /// cycle HoYoLAB read; the next patch from the banners. Nil while any of the three is unknown.
    public init?(at now: Date, endgame: CatalogEndgame, lastShiyuOpens: Date?, lastAssaultOpens: Date?,
                 banners: SignalBannerSchedule, nextMembershipPurchase: Date? = nil,
                 cycleDays: Int = PatchIncomeCalculator.Rates().endgameCycleDays) {
        let cycle = TimeInterval(cycleDays * 86_400)
        func next(_ calendar: [Date], anchor: Date?) -> Date? {
            if let opens = calendar.filter({ $0 > now }).min() { return opens }
            guard let anchor, cycle > 0 else { return nil }
            var instant = anchor
            while instant <= now { instant.addTimeInterval(cycle) }
            return instant
        }
        guard let shiyu = next(endgame.shiyuWindows.map(\.opens), anchor: lastShiyuOpens),
              let assault = next(endgame.assaultLineups.map(\.opens), anchor: lastAssaultOpens),
              let patch = banners.versionEnds
        else { return nil }
        self.init(nextShiyuDefenseReset: shiyu, nextDeadlyAssaultReset: assault, nextPatchStart: patch,
                  nextMembershipPurchase: nextMembershipPurchase)
    }
}
