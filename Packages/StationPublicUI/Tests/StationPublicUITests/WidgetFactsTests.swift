import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct WidgetFactsTests {
    @Test func theMorningsFeedCheckInAndReadReachTheWidgetSnapshot() async throws {
        let station = try await openScene(.today)
        await station.publishWidgetFacts()

        let snapshot = try #require(PublicWidgetSnapshot.read(from: station.services.storeFolder))
        #expect(station.widgetSnapshot == snapshot)
        let proxy = try #require(snapshot.selected)
        #expect(snapshot.checkedIn(proxy, at: america(12, 4, 9, 41)) == false)
        #expect(snapshot.readStatus(of: proxy) == .live(readAt: america(12, 4, 9, 41)))
        #expect(proxy.battery?.current == 182)
        #expect(snapshot.eventsToClaim(by: proxy, at: america(12, 4, 9, 41)).count == 4)
        #expect(snapshot.activeDoubleDrop(at: america(12, 4, 9, 41), on: .america)?.kind == .areaPatrol)
        #expect(proxy.activity?.since == day("2026-06-01"))
        #expect(station.writeError == nil)
    }

    @Test func aPausedSessionMarksEveryLinkedProxyAsAnEstimate() async throws {
        let station = try await openScene(.widgetsPaused)
        await station.publishWidgetFacts()

        let snapshot = try #require(PublicWidgetSnapshot.read(from: station.services.storeFolder))
        let proxy = try #require(snapshot.selected)
        #expect(snapshot.readsPausedSince == america(12, 4, 9, 41))
        #expect(snapshot.readStatus(of: proxy) == .estimate(lastRead: america(12, 4, 9, 41)))
        #expect(proxy.battery?.estimated(at: america(12, 4, 12, 53)).current == 214)
    }

    @Test func guestPublishesTheCatalogAssaultWindowWhenTheWikiHasNoRotation() async throws {
        let station = try await openScene(.endgameUnlinked)
        station.inputs.companion.currentAssaultBrief = nil
        station.inputs.companion.recentAssaultBriefs = []
        await station.publishWidgetFacts()

        let snapshot = try #require(PublicWidgetSnapshot.read(from: station.services.storeFolder))
        #expect(snapshot.assaultWindow == .init(opens: america(11, 21, 4, 0), closes: america(12, 5, 4, 0)))
        let board = EndgameBoard(station.inputs)
        guard case .unlinked(_, _, let bosses) = board.assault else {
            Issue.record("Expected the catalog's guest lineup")
            return
        }
        #expect(bosses.map(\.name) == ["Corrupted Overlord Pompey", "Dead End Butcher", "Typhon Destroyer"])
    }

    @Test func factsChangeWhenTheGameDayTurns() async throws {
        let station = try await openScene(.todayCalm)
        let morning = station.widgetFacts
        #expect(morning.checkIn?.signed == true)

        station.inputs.now = america(12, 5, 4, 0)
        station.inputs.checkIn = nil
        #expect(station.widgetFacts.checkIn == nil)
        #expect(station.widgetFacts.events == morning.events)
    }
}
