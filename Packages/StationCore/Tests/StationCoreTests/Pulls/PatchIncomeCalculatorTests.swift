import Foundation
import Testing
@testable import StationCore

struct PatchIncomeCalculatorTests {
    static func at(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    let calculator = PatchIncomeCalculator(region: .america)
    let now = at("2026-12-04T09:41:00-05:00")
    let december31 = at("2026-12-31T23:59:59-05:00")
    let schedule = PatchIncomeCalculator.Schedule(nextShiyuDefenseReset: at("2026-12-11T04:00:00-05:00"),
                                                  nextDeadlyAssaultReset: at("2026-12-05T04:00:00-05:00"),
                                                  nextPatchStart: at("2027-01-08T04:00:00-05:00"))
    let wallet = PullWallet(polychromes: 12_480, encryptedMasterTapes: 6, masterTapes: 14, boopons: 28)!

    func amounts(_ projection: PatchIncomeCalculator.Projection) -> [PatchIncomeCalculator.Source: [Int]] {
        Dictionary(uniqueKeysWithValues: projection.lines.map {
            ($0.source, [$0.count, $0.polychromes, $0.encryptedMasterTapes])
        })
    }

    @Test func freeToPlayLinesUntilDecember31() {
        let projection = calculator.project(.f2p, from: now, until: december31, schedule: schedule)
        #expect(amounts(projection) == [
            .dailies: [28, 1680, 0], .hollowZero: [5, 800, 0], .shiyuDefense: [3, 2160, 0], .deadlyAssault: [3, 900, 0],
            .checkIn: [3, 60, 0], .scratchCard: [28, 140, 0], .maintenance: [0, 0, 0], .livestream: [1, 300, 0],
            .events: [28, 2000, 0],
        ])
        #expect(projection.polychromes == 8040)
        #expect(projection.limitedPulls(startingFrom: wallet) == 134)
        #expect(projection.lines.first?.rule == "60 per game day")
    }

    @Test func interKnotPassAddsDailyPolychromesAndTheMonochromePurchase() {
        let projection = calculator.project(.interKnotPass, from: now, until: december31, schedule: schedule)
        #expect(amounts(projection)[.membershipDaily] == [28, 2520, 0])
        #expect(amounts(projection)[.membershipMonochrome] == [1, 300, 0])
        #expect(projection.polychromes == 10_860)
        #expect(projection.limitedPulls(startingFrom: wallet) == 151)
    }

    @Test func cityFundAddsSpreadPolychromesAndTapes() {
        let projection = calculator.project(.passAndCityFund, from: now, until: december31, schedule: schedule)
        #expect(amounts(projection)[.cityFund] == [28, 520, 2])
        #expect(projection.polychromes == 11_380)
        #expect(projection.encryptedMasterTapes == 2)
        #expect(projection.limitedPulls(startingFrom: wallet) == 157)
    }

    @Test func claimedPeriodsDropTheCurrentDayWeekAndCycle() {
        let claimed: Set<PatchIncomeCalculator.Source> = [.dailies, .hollowZero, .shiyuDefense, .deadlyAssault,
                                                          .checkIn, .scratchCard]
        let projection = calculator.project(.f2p, from: now, until: december31, schedule: schedule,
                                            alreadyClaimed: claimed)
        let lines = amounts(projection)
        #expect(lines[.dailies] == [27, 1620, 0])
        #expect(lines[.hollowZero] == [4, 640, 0])
        #expect(lines[.shiyuDefense] == [2, 1440, 0])
        #expect(lines[.deadlyAssault] == [2, 600, 0])
        #expect(lines[.scratchCard] == [27, 135, 0])
        #expect(lines[.events] == [28, 2000, 0])
    }

    @Test func gameDaysTurnAtFourAndWeeksOnMonday() {
        let sundayNight = Self.at("2026-12-06T03:59:00-05:00")
        let mondayReset = Self.at("2026-12-07T04:00:00-05:00")
        let lines = amounts(calculator.project(.f2p, from: Self.at("2026-12-05T03:59:00-05:00"), until: sundayNight,
                                               schedule: schedule))
        #expect(lines[.dailies] == [2, 120, 0])
        #expect(lines[.checkIn] == [1, 20, 0])
        #expect(lines[.hollowZero] == [1, 160, 0])
        let acrossMonday = amounts(calculator.project(.f2p, from: sundayNight, until: mondayReset, schedule: schedule))
        #expect(acrossMonday[.hollowZero] == [2, 320, 0])
        #expect(acrossMonday[.dailies] == [3, 180, 0])
    }

    @Test func patchesAndLivestreamsCountInsideTheWindowOnly() {
        let lines = amounts(calculator.project(.f2p, from: now, until: Self.at("2027-03-01T00:00:00-05:00"),
                                               schedule: schedule))
        #expect(lines[.maintenance] == [2, 1200, 0])
        #expect(lines[.livestream] == [2, 600, 0])
    }

    @Test func alreadyClaimedMembershipCountsOnlyRenewals() {
        let projection = calculator.project(.interKnotPass, from: now, until: now.addingTimeInterval(30 * 86_400),
                                            schedule: schedule, alreadyClaimed: [.membershipMonochrome])
        #expect(amounts(projection)[.membershipMonochrome] == [1, 300, 0])
    }

    @Test func membershipCountsScheduledPurchasesOnly() {
        let later = PatchIncomeCalculator.Schedule(nextShiyuDefenseReset: schedule.nextShiyuDefenseReset,
                                                   nextDeadlyAssaultReset: schedule.nextDeadlyAssaultReset,
                                                   nextPatchStart: schedule.nextPatchStart,
                                                   nextMembershipPurchase: Self.at("2027-01-02T00:00:00-05:00"))
        let lines = amounts(calculator.project(.interKnotPass, from: now, until: december31, schedule: later))
        #expect(lines[.membershipMonochrome] == [0, 0, 0])
    }

    @Test func targetInThePastProjectsNothing() {
        let projection = calculator.project(.passAndCityFund, from: now, until: Self.at("2026-12-01T00:00:00-05:00"),
                                            schedule: schedule)
        #expect(projection.polychromes == 0)
        #expect(projection.lines.allSatisfy { $0.count == 0 })
    }

    @Test func everyRateIsOverridable() {
        var rates = PatchIncomeCalculator.Rates()
        rates.dailyPolychromes = 70
        rates.patchDays = 0
        rates.endgameCycleDays = 0
        let lines = amounts(PatchIncomeCalculator(region: .america, rates: rates)
            .project(.passAndCityFund, from: now, until: december31, schedule: schedule))
        #expect(lines[.dailies] == [28, 1960, 0])
        #expect(lines[.events] == [28, 0, 0])
        #expect(lines[.cityFund] == [28, 0, 0])
        #expect(lines[.shiyuDefense] == [1, 720, 0])
    }

    @Test func asiaServerUsesItsOwnClock() {
        let asia = PatchIncomeCalculator(region: .asia)
        let lines = amounts(asia.project(.f2p, from: Self.at("2026-12-04T19:59:00Z"),
                                         until: Self.at("2026-12-04T20:00:00Z"), schedule: schedule))
        #expect(lines[.dailies] == [2, 120, 0])
        #expect(lines[.checkIn] == [1, 20, 0])
    }
}
