import Foundation
import StationCore
import SwiftUI
import Testing
@testable import StationDesignKit
@testable import StationPublicUI

struct TodayScrollInvalidationTests {
    @Test func belowTheFoldSectionsStayEqualAcrossMinuteTicksUntilDisplayedTextChanges() async throws {
        let station = try await openScene(.today)
        let inputs = station.inputs
        let board = TodayBoard(inputs)
        let codes = TodayCodesCard.resolve(board: board, inputs: inputs)
        let week = try #require(board.thisWeek)

        // This week shows days + hours when >= 1 day remains, so 29 minute ticks within an hour produce 0 invalidations.
        let weekBase = week.resetsAt.addingTimeInterval(-(2 * 86_400 + 3 * 3600 + 30 * 60))
        let initialWeek = TodayThisWeek(week: week, now: weekBase)
        var weekInvalidations = 0
        for minute in 1...29 {
            let candidate = TodayThisWeek(week: week, now: weekBase.addingTimeInterval(Double(minute) * 60))
            if candidate != initialWeek { weekInvalidations += 1 }
        }
        #expect(weekInvalidations == 0)
        let nextHourWeek = TodayThisWeek(week: week, now: weekBase.addingTimeInterval(31 * 60))
        #expect(nextHourWeek != initialWeek)
        #expect(nextHourWeek.resetSpan != initialWeek.resetSpan)

        // Active now cards show day-granularity countdowns when >= 1 day remains: 60 minute ticks produce 0 invalidations.
        let initialActive = TodayActiveNow(active: board.activeNow, codes: codes, now: inputs.now)
        var activeInvalidations = 0
        for minute in 1...60 {
            let candidate = TodayActiveNow(active: board.activeNow, codes: codes,
                                           now: inputs.now.addingTimeInterval(Double(minute) * 60))
            if candidate != initialActive { activeInvalidations += 1 }
        }
        #expect(activeInvalidations == 0)
        let nextDayActive = TodayActiveNow(active: board.activeNow, codes: codes,
                                           now: inputs.now.addingTimeInterval(86_400))
        #expect(nextDayActive != initialActive)

        // Needs you rows round up to hours when > 1 hour remains: 29 minute ticks within the hour produce 0 invalidations.
        let needsRows: [TodayBoard.NeedsYou] = [.endgame(assaultDeadline)]
        let needsBase = assaultDeadline.closes.addingTimeInterval(-(5 * 3600 + 30 * 60))
        let initialNeeds = TodayNeedsYou(rows: needsRows, now: needsBase)
        var needsInvalidations = 0
        for minute in 1...29 {
            let candidate = TodayNeedsYou(rows: needsRows, now: needsBase.addingTimeInterval(Double(minute) * 60))
            if candidate != initialNeeds { needsInvalidations += 1 }
        }
        #expect(needsInvalidations == 0)
        let nextHourNeeds = TodayNeedsYou(rows: needsRows, now: needsBase.addingTimeInterval(30 * 60))
        #expect(nextHourNeeds != initialNeeds)
        #expect(initialNeeds.items.first?.value == "6")
        #expect(nextHourNeeds.items.first?.value == "5")
    }

    @Test func claimingOneEventInvalidatesOnlyThatRailItem() async throws {
        let station = try await openScene(.today)
        let initialBoard = station.todayBoard
        let target = try #require(initialBoard.activeNow.rail.first { !$0.isClaimed })
        let initialCodes = TodayCodesCard.resolve(board: initialBoard, inputs: station.inputs)
        let initial = TodayActiveNow(active: initialBoard.activeNow, codes: initialCodes, now: station.inputs.now)
        #expect(initial.rail.count > 1)

        await station.setClaimed(true, eventID: target.id)
        let updatedBoard = station.todayBoard
        let updatedCodes = TodayCodesCard.resolve(board: updatedBoard, inputs: station.inputs)
        let updated = TodayActiveNow(active: updatedBoard.activeNow, codes: updatedCodes, now: station.inputs.now)

        #expect(updated != initial)
        #expect(updated.rail.count == initial.rail.count)
        let changedIDs = zip(initial.rail, updated.rail).compactMap { old, new in old == new ? nil : new.id }
        #expect(changedIDs == [target.id])
    }

    @Test func todayBoardReusesMemoAcrossUnrelatedArchiveChanges() async throws {
        let station = try await openScene(.today)
        let uid = try #require(station.inputs.uid)
        let initial = station.todayBoard
        #expect(station.todayBoardMemo.buildCount == 1)

        // Roster and pull-plan mutations are not read by TodayBoard and must not rebuild history or board state.
        let now = station.inputs.now
        station.inputs.archive.roster.recordBangboos([], for: uid, readAt: now)
        let wallet = try #require(PullWallet(polychromes: 320, encryptedMasterTapes: 1))
        station.inputs.archive.plans.update(for: uid) { $0.setWallet(wallet, at: now) }
        #expect(station.todayBoard == initial)
        #expect(station.todayBoardMemo.buildCount == 1)

        // Mutations that TodayBoard does read still invalidate the memo immediately.
        let target = try #require(initial.activeNow.rail.first { !$0.isClaimed })
        await station.setClaimed(true, eventID: target.id)
        #expect(station.todayBoard == TodayBoard(station.inputs))
        #expect(station.todayBoardMemo.buildCount == 2)
    }

    @Test(arguments: [PublicFixtureScene.today, .todayCheckIn, .todayColdStart])
    func headReadoutModeSwitchMatchesFullProjection(scene: PublicFixtureScene) async throws {
        let station = try await openScene(scene)
        let inputs = station.inputs
        let board = TodayBoard(inputs)
        let cards = TodayAccountCards(in: inputs)
        let base = TodayFormat().headReadout(board, mode: .battery, in: inputs)

        for mode in [PublicHeadTodayStatus.Mode.battery, .pass] {
            let resolved = TodayHeadReadout.resolved(base: base, hasPass: cards.pass != nil, mode: mode)
            let expected = TodayFormat().headReadout(board, mode: cards.mode(mode), in: inputs)
            #expect(resolved == expected)
        }
    }

    @Test func drawerOpenDayAndInstrumentEqualityIsolateNavigationChanges() async throws {
        let station = try await openScene(.today)
        let inputs = station.inputs
        let board = station.todayBoard
        let instrument = TodayBatteryInstrument(board, in: inputs)
        let today = inputs.clock.day(containing: inputs.now)
        let explicit = day("2026-12-01")

        #expect(TodayInstrument.openDay(for: nil, today: today) == nil)
        #expect(TodayInstrument.openDay(for: .codes, today: today) == nil)
        #expect(TodayInstrument.openDay(for: .event("e1"), today: today) == nil)
        #expect(TodayInstrument.openDay(for: .day(nil), today: today) == today.description)
        #expect(TodayInstrument.openDay(for: .day(explicit), today: today) == explicit.description)

        let mediumBefore = TodayInstrument(board: board, instrument: instrument, history: false)
        let mediumAfter = TodayInstrument(board: board, instrument: instrument, history: false)
        let expanded = TodayInstrument(board: board, instrument: instrument, history: true)
        #expect(mediumBefore == mediumAfter)
        #expect(mediumBefore != expanded)
    }
}
