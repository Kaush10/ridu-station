import Foundation
import Testing
@testable import StationCore

struct PatchIncomeScheduleTests {
    static func at(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    let now = CatalogSample.fixtureNow
    let banners = SignalBannerSchedule(BannerFixtures.version34, region: .america, at: CatalogSample.fixtureNow)

    let endgame = CatalogEndgame(
        bosses: [],
        assaultLineups: [
            .init(opens: at("2026-11-21T04:00:00-05:00"), closes: at("2026-12-05T04:00:00-05:00"), bosses: []),
            .init(opens: at("2026-12-07T04:00:00-05:00"), closes: at("2026-12-19T04:00:00-05:00"), bosses: []),
        ],
        shiyuWindows: [
            .init(opens: at("2026-11-27T04:00:00-05:00"), closes: at("2026-12-11T03:59:59-05:00")),
            .init(opens: at("2026-12-11T04:00:00-05:00"), closes: at("2026-12-25T03:59:59-05:00")),
        ])

    @Test func readsTheNextResetsFromTheCatalogAndThePatchFromTheBanners() throws {
        let schedule = try #require(PatchIncomeCalculator.Schedule(at: now, endgame: endgame, lastShiyuOpens: nil,
                                                                   lastAssaultOpens: nil, banners: banners))
        #expect(schedule.nextShiyuDefenseReset == Self.at("2026-12-11T04:00:00-05:00"))
        #expect(schedule.nextDeadlyAssaultReset == Self.at("2026-12-07T04:00:00-05:00"))
        #expect(schedule.nextPatchStart == Self.at("2027-01-08T02:59:59-05:00"))
        #expect(schedule.nextMembershipPurchase == nil)
    }

    @Test func stepsTheLastCycleHoYoLABReadWhenTheCatalogHasNoneAhead() throws {
        let schedule = try #require(PatchIncomeCalculator.Schedule(
            at: now, endgame: .none, lastShiyuOpens: Self.at("2026-11-27T04:00:00-05:00"),
            lastAssaultOpens: Self.at("2026-11-21T04:00:00-05:00"), banners: banners))
        #expect(schedule.nextShiyuDefenseReset == Self.at("2026-12-11T04:00:00-05:00"))
        #expect(schedule.nextDeadlyAssaultReset == Self.at("2026-12-05T04:00:00-05:00"))
    }

    @Test func isUnknownWhileAnyResetIsUnknown() {
        #expect(PatchIncomeCalculator.Schedule(at: now, endgame: .none, lastShiyuOpens: nil,
                                               lastAssaultOpens: Self.at("2026-11-21T04:00:00-05:00"),
                                               banners: banners) == nil)
        #expect(PatchIncomeCalculator.Schedule(at: now, endgame: endgame, lastShiyuOpens: nil, lastAssaultOpens: nil,
                                               banners: SignalBannerSchedule([], region: .america, at: now)) == nil)
    }

    @Test func theDerivedScheduleProjectsThePaperForecast() throws {
        let schedule = try #require(PatchIncomeCalculator.Schedule(at: now, endgame: endgame, lastShiyuOpens: nil,
                                                                   lastAssaultOpens: nil, banners: banners))
        let wallet = PullWallet(polychromes: 12_480, encryptedMasterTapes: 6, masterTapes: 14, boopons: 28)!
        let projection = PatchIncomeCalculator(region: .america)
            .project(.f2p, from: now, until: Self.at("2026-12-31T23:59:59-05:00"), schedule: schedule)
        #expect(projection.polychromes == 8040)
        #expect(projection.limitedPulls(startingFrom: wallet) == 134)
    }
}
