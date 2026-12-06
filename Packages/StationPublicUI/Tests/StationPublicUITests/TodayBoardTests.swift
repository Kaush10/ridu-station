import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct TodayBoardTests {
    @Test func rootMatchesPaper() async throws {
        let station = try await openScene(.today)
        let board = TodayBoard(station.inputs)

        #expect(board.connection == .fresh(readAt: america(12, 4, 9, 41)))
        #expect(board.lip == .amber)
        #expect(board.readout == .battery(current: 182, max: 240, isEstimate: false,
                                          dailies: [true, true, true, false], weeklies: [true, false, false]))
        #expect(board.slabs.isEmpty)
        let battery = try #require(board.battery)
        #expect(battery.state == .charging(nextChargeAt: america(12, 4, 9, 47), fullAt: america(12, 4, 15, 29)))
        #expect(battery.cells == Array(repeating: .lit, count: 12) + Array(repeating: .unlit, count: 4))
        #expect(battery.isNearCap == false)
        #expect(battery.interKnotPassDaysLeft == 18)
        #expect(board.bulbs.map(\.daily) == [.engagement, .scratchCard, .videoStore, .checkIn])
        #expect(board.needsYou == .rows([
            .endgame(assaultDeadline),
            .checkIn(reward: CheckIn.Reward(name: "W-Engine Power Supply", count: 3), resetsAt: america(12, 5, 4, 0)),
        ]))

        let week = try #require(board.thisWeek)
        #expect(week.resetsAt == america(12, 7, 4, 0))
        #expect(week.asOf == nil)
        #expect(week.notoriousHunt == .init(current: 3, max: 3))
        #expect(week.ridu == .init(current: 700, max: 1300))
        #expect(week.riduNextReward == 800)
        #expect(week.lostVoid == .init(current: 2, max: 4))

        #expect(board.activeNow.toClaim == 4)
        #expect(board.activeNow.rail.map(\.name) == [
            "Lost in a Theatrical Dream", "All-New Program", "Enter the Knight", "Labyrinth: Auction Tycoon",
            "Special Visitor", "Potential Hypothesis",
        ])
        #expect(board.activeNow.rail.map(\.isClaimed) == [false, false, false, false, true, true])
        #expect(board.activeNow.rail.prefix(4).map(\.leadReward) == ["Pom-Pom", "10 Master Tapes", "Opening Act", "Polychromes"])
        #expect(board.activeNow.rail.first?.rewards.count == 4)
        #expect(board.activeNow.doubleDrop == .init(drop: .areaPatrol, name: "Area Patrol", ends: america(12, 8, 3, 59, 59)))
        #expect(board.activeNow.codes == .init(count: 2, polychromes: 300))
    }

    @Test func activityCountsTheArchiveAndKeepsUnseenDaysUnobserved() async throws {
        let station = try await openScene(.today)
        let activity = try #require(TodayBoard(station.inputs).activity)

        #expect(activity.streak == 6)
        #expect(activity.activeDays == 156)
        #expect(activity.days == 187)
        #expect(activity.milestones == 14)
        #expect(activity.archiveStart == day("2026-06-01"))
        #expect(activity.isDayOne == false)

        let tuesday = try #require(TodayBoard.day(day("2026-12-01"), in: station.inputs))
        #expect(tuesday.state == .full)
        #expect(tuesday.engagement == .init(current: 400, max: 400))
        #expect(tuesday.milestones.map(\.name) == ["Ellen", "Yixuan"])

        #expect(activity.day(day("2026-11-28")).state == .noEngagement)
        #expect(activity.day(day("2026-11-22")).state == .unobserved)
        #expect(activity.day(day("2026-11-25")).state == .partial)

        let grid = activity.weeks(18)
        #expect(grid.first?.day == day("2026-08-03"))
        #expect(grid.last?.day == day("2026-12-04"))
        #expect(grid.last?.isToday == true)
    }

    @Test func importedSRanksMarkTheirGameDaysWithoutChangingEngagement() throws {
        let stationDay = day("2026-12-04")
        let now = america(12, 4, 9, 41)
        var inputs = PublicInputs(now: now, account: .uidOnly(fixtureRole))
        let uid = fixtureRole.uid
        inputs.archive.profiles.upsert(fixtureRole, linkedAccount: nil)
        let beforeReset = PullRecord(id: PullID(rawValue: 1), channel: .wEngine, itemID: 12001, name: "Ice-Jade Teapot",
                                     kind: .wEngine, rarity: .s, time: america(12, 4, 3, 59))
        let afterReset = PullRecord(id: PullID(rawValue: 2), channel: .exclusive, itemID: 1091, name: "Ellen",
                                    kind: .agent, rarity: .s, time: america(12, 4, 4, 0))
        let lowerRank = PullRecord(id: PullID(rawValue: 3), channel: .exclusive, itemID: 1011, name: "Anby",
                                   kind: .agent, rarity: .a, time: america(12, 2, 9, 0))
        let expired = PullRecord(id: PullID(rawValue: 4), channel: .exclusive, itemID: 1091, name: "Ellen",
                                 kind: .agent, rarity: .s, time: america(5, 30, 9, 0))
        inputs.archive.pulls.merge([beforeReset, afterReset, beforeReset, lowerRank, expired], for: uid)
        inputs.archive.pulls.merge([PullRecord(id: PullID(rawValue: 5), channel: .exclusive, itemID: 1091, name: "Ellen",
                                               kind: .agent, rarity: .s, time: america(12, 1, 9, 0))],
                                   for: GameUID(rawValue: "1300000042")!)

        let activity = try #require(TodayBoard(inputs).activity)
        #expect(activity.day(day("2026-12-03")).milestones.map(\.name) == ["Ice-Jade Teapot"])
        #expect(activity.day(stationDay).milestones.map(\.name) == ["Ellen"])
        #expect(activity.day(stationDay).engagement == nil)
        #expect(activity.activeDays == 0)
        #expect(activity.streak == 0)
        #expect(activity.milestones == 2)
        let cells = TodayFormat.months(activity.weeks(27), style: .calendar).flatMap(\.columns).flatMap { $0 }.compactMap { $0 }
        #expect(cells.filter(\.milestone).map(\.id) == ["2026-12-03", "2026-12-04"])
    }

    @Test func coldStartShowsTheCatalogWithoutAVerdict() async throws {
        let station = try await openScene(.todayColdStart)
        let board = TodayBoard(station.inputs)

        #expect(board.connection == .noAccount)
        #expect(board.lip == .unlit)
        #expect(board.readout == .catalog(events: 6, codes: 2))
        #expect(board.battery == nil)
        #expect(board.thisWeek == nil)
        #expect(board.activity == nil)
        #expect(board.needsYou == .hidden)
        #expect(board.activeNow.rail.count == 6)
    }

    @Test func signedOutEstimatesFromTheLastRead() async throws {
        let station = try await openScene(.todaySignedOut)
        let board = TodayBoard(station.inputs)

        #expect(station.inputs.gate == .paused(.sessionExpired(retcode: -100), since: america(12, 4, 9, 41)))
        #expect(board.connection == .sessionExpired(lastRead: america(12, 4, 6, 29)))
        #expect(board.lip == .unlit)
        #expect(board.slabs == [.signedOut(estimatingFrom: america(12, 4, 6, 29))])
        #expect(board.readout == .battery(current: 214, max: 240, isEstimate: true,
                                          dailies: [false, true, true, false], weeklies: [true, false, false]))
        #expect(board.needsYou == .rows([.endgame(assaultDeadline)]))
        #expect(board.thisWeek?.asOf == america(12, 4, 6, 29))
    }

    @Test func verifyAndMaintenancePauseTheVerdict() async throws {
        let station = try await openScene(.todayVerify)
        let board = TodayBoard(station.inputs)

        #expect(board.connection == .verify(since: america(12, 4, 8, 53)))
        #expect(board.lip == .unlit)
        #expect(board.slabs == [.patchMaintenance(backAt: america(12, 4, 14, 41)), .verify(since: america(12, 4, 8, 53))])
        #expect(board.battery?.current == 182)
        #expect(board.battery?.isEstimate == true)
        #expect(board.needsYou == .rows([.endgame(assaultDeadline)]))
        #expect(board.thisWeek?.asOf == america(12, 4, 8, 53))
    }

    @Test func nearCapLeadsNeedsYou() async throws {
        let station = try await openScene(.todayNearCap)
        let board = TodayBoard(station.inputs)

        #expect(board.lip == .amber)
        #expect(board.battery?.isNearCap == true)
        #expect(board.battery?.cells.filter { $0 == .lit }.count == 15)
        #expect(board.needsYou == .rows([
            .batteryNearCap(current: 232, max: 240, fullAt: america(12, 4, 10, 29)),
            .endgame(assaultDeadline),
            .checkIn(reward: CheckIn.Reward(name: "W-Engine Power Supply", count: 3), resetsAt: america(12, 5, 4, 0)),
        ]))
    }

    @Test func cappedTurnsEveryCellRedAndCountsTheLoss() async throws {
        let station = try await openScene(.todayCapped)
        let board = TodayBoard(station.inputs)

        #expect(board.lip == .red)
        #expect(board.battery?.cells == Array(repeating: .capped, count: 16))
        #expect(board.battery?.state == .capped(since: america(12, 4, 8, 53), lost: 8))
        #expect(board.readout == .battery(current: 240, max: 240, isEstimate: false,
                                          dailies: [true, true, true, false], weeklies: [true, false, false]))
        #expect(board.needsYou == .rows([
            .endgame(assaultDeadline),
            .checkIn(reward: CheckIn.Reward(name: "W-Engine Power Supply", count: 3), resetsAt: america(12, 5, 4, 0)),
        ]))
    }

    @Test func calmIsGreenOnlyWhenEveryDailyIsDoneAndNothingCloses() async throws {
        let station = try await openScene(.todayCalm)
        let board = TodayBoard(station.inputs)

        #expect(board.lip == .green)
        #expect(board.needsYou == .calm)
        #expect(board.bulbs.map(\.isDone) == [true, true, true, true])
        #expect(board.battery?.state == .charging(nextChargeAt: america(12, 4, 9, 47), fullAt: america(12, 5, 0, 5)))
        #expect(board.thisWeek?.ridu == .init(current: 1300, max: 1300))
        #expect(board.thisWeek?.riduNextReward == nil)
        #expect(board.thisWeek?.lostVoid == .init(current: 4, max: 4))
        #expect(board.activeNow.allClaimed)
        #expect(board.activeNow.codes == nil)

        var unsigned = station.inputs
        unsigned.checkIn = CheckIn(signedToday: false, totalDays: 3, rewards: [])
        let waiting = TodayBoard(unsigned)
        #expect(waiting.lip == .unlit)
        #expect(waiting.needsYou == .rows([.checkIn(reward: nil, resetsAt: america(12, 5, 4, 0))]))
    }

    @Test func dayOneStartsTheArchiveToday() async throws {
        let station = try await openScene(.todayDayOne)
        let activity = try #require(TodayBoard(station.inputs).activity)

        #expect(activity.isDayOne)
        #expect(activity.streak == 1)
        #expect(activity.activeDays == 1)
        #expect(activity.days == 1)
        #expect(activity.milestones == 0)
        let grid = activity.weeks(18)
        #expect(grid.count == 18 * 7 - 2)
        #expect(grid.dropLast().allSatisfy { $0.state == .unobserved })
        #expect(grid.last?.state == .full)
    }

    @Test func anUnseenDayBreaksTheStreakButTodayDoesNotUntilItEnds() throws {
        func activity(observed days: [String]) throws -> PublicActivity {
            var archive = PublicArchive()
            archive.profiles.upsert(fixtureRole, linkedAccount: fixtureAccount)
            for text in days {
                let readAt = america(12, Int(text.suffix(2))!, 12, 0)
                try archive.recordToday(TodaySnapshot(
                    uid: fixtureRole.uid, readAt: readAt,
                    battery: BatteryReading(current: 100, max: 240, fullAt: readAt, provenance: .live(readAt: readAt)),
                    engagement: .init(current: 400, max: 400), scratchCard: .scratched, videoStore: .running,
                    interKnotPass: .inactive, riduWeekly: nil, lostVoidBounty: nil))
            }
            let inputs = PublicInputs(now: america(12, 4, 9, 41), account: .hoyolab(fixtureRole, fixtureAccount),
                                      archive: archive)
            return PublicActivity(inputs, uid: fixtureRole.uid)
        }

        #expect(try activity(observed: ["2026-12-02", "2026-12-03"]).streak == 2)
        #expect(try activity(observed: ["2026-12-01", "2026-12-02"]).streak == 0)
        let gap = try activity(observed: ["2026-12-01", "2026-12-03"])
        #expect(gap.streak == 1)
        #expect(gap.day(day("2026-12-02")).state == .unobserved)
        #expect(gap.days == 4)
        #expect(gap.activeDays == 2)
    }

    @Test func signingTheCheckInLightsItsBulb() async throws {
        let station = try await openScene(.today)
        await station.signCheckIn()

        let board = TodayBoard(station.inputs)
        #expect(station.checkInAction == .idle)
        #expect(board.bulbs.map(\.isDone) == [true, true, true, true])
        #expect(board.needsYou == .rows([.endgame(assaultDeadline)]))
    }

    @Test func settingHuntClearsUpdatesThisWeek() async throws {
        let station = try await openScene(.today)
        await station.setNotoriousHuntClears(1)

        #expect(TodayBoard(station.inputs).thisWeek?.notoriousHunt == .init(current: 1, max: 3))
    }

    @Test func transientConnectionFailuresStaySilentOnToday() async throws {
        let station = try await openScene(.today)
        let retryAt = america(12, 4, 10, 11)

        var offlineInputs = station.inputs
        offlineInputs.gate = .retryLater(.offline, at: retryAt)
        let offlineBoard = TodayBoard(offlineInputs)
        #expect(offlineBoard.connection == .offline(lastRead: america(12, 4, 9, 41), retryAt: retryAt))
        #expect(offlineBoard.slabs.isEmpty)
        #expect(offlineBoard.battery?.isEstimate == true)
        #expect(offlineBoard.thisWeek?.asOf == america(12, 4, 9, 41))
        #expect(AccountBoard(offlineInputs).hoyolab?.status.detail.hasPrefix("Offline") == true)

        var unavailableInputs = station.inputs
        unavailableInputs.gate = .retryLater(.httpError(500), at: retryAt)
        let unavailableBoard = TodayBoard(unavailableInputs)
        #expect(unavailableBoard.connection == .unavailable(lastRead: america(12, 4, 9, 41), retryAt: retryAt))
        #expect(unavailableBoard.slabs.isEmpty)
        #expect(unavailableBoard.battery?.isEstimate == true)
        #expect(unavailableBoard.thisWeek?.asOf == america(12, 4, 9, 41))
        #expect(AccountBoard(unavailableInputs).hoyolab?.status.detail.hasPrefix("Unavailable") == true)
    }
}
