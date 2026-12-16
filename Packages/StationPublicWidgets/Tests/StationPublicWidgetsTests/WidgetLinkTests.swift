import Foundation
import StationCore
import StationPublicUI
import Testing
@testable import StationPublicWidgets

struct WidgetLinkTests {
    @Test func eachWidgetOpensThePlaceItShowsWithoutNamingItsAccount() async throws {
        let face = PublicWidgetBoard.face(source(try await fixtureSnapshot(.today)), at: america(12, 4, 9, 41))
        #expect(face.proxy != nil)
        #expect(face.doubleDrop != nil)

        for (kind, size, url) in [
            (PublicWidgetKind.battery, PublicWidgetSize.small, "ridustation://public/today?detent=medium&deck=battery"),
            (.battery, .medium, "ridustation://public/today?detent=medium&deck=battery"),
            (.battery, .large, "ridustation://public/today?detent=medium&deck=battery"),
            (.battery, .circular, "ridustation://public/today?detent=medium&deck=battery"),
            (.battery, .rectangular, "ridustation://public/today?detent=medium&deck=battery"),
            (.dailyWeekly, .small, "ridustation://public/today"),
            (.dailyWeekly, .medium, "ridustation://public/today"),
            (.dailyWeekly, .circular, "ridustation://public/today"),
            (.endgameEvents, .small, "ridustation://public/endgame"),
            (.endgameEvents, .medium, "ridustation://public/endgame"),
            (.endgameEvents, .rectangular, "ridustation://public/endgame"),
            (.doubleDrop, .circular, "ridustation://public/events"),
            (.doubleDrop, .rectangular, "ridustation://public/events"),
        ] {
            #expect(PublicWidgetLinks.url(for: kind, size: size, face: face).absoluteString == url, "\(kind) \(size)")
        }
        #expect(PublicWidgetLinks.dailies.absoluteString == "ridustation://public/today")
        #expect(PublicWidgetLinks.events.absoluteString == "ridustation://public/events")
    }

    @Test func theInlineBatteryLineOpensEventsOnlyWhileItShowsADoubleDrop() async throws {
        let snapshot = try await fixtureSnapshot(.today)
        let during = PublicWidgetBoard.face(source(snapshot), at: america(12, 4, 9, 41))
        let after = PublicWidgetBoard.face(source(snapshot), at: america(12, 9, 9, 41))
        #expect(after.doubleDrop == nil)

        #expect(PublicWidgetLinks.url(for: .battery, size: .inline, face: during).absoluteString
                == "ridustation://public/events")
        #expect(PublicWidgetLinks.url(for: .battery, size: .inline, face: after).absoluteString
                == "ridustation://public/today?detent=medium&deck=battery")
    }

    @Test func liveActivitiesOpenWhatTheyCount() async throws {
        let due = PublicLiveActivityPlan.due(try await fixtureSnapshot(.today), at: america(12, 4, 12, 53))

        #expect(due.map(\.content.kind) == [.battery, .endgame, .doubleDrop])
        #expect(due.map { PublicWidgetLinks.url(for: $0.content).absoluteString } == [
            "ridustation://public/today?detent=medium&deck=battery", "ridustation://public/endgame", "ridustation://public/events",
        ])
    }

    @Test func aBatteryTapOpensTodaysMediumDrawerOverWhateverSheetWasUp() throws {
        let navigation = PublicNavigation()
        navigation.open(PublicLink(root: .today, detent: .expanded, sheet: .codes))

        let link = try #require(PublicLink(url: PublicWidgetLinks.battery))
        navigation.open(link)

        #expect(link.root == .today)
        #expect(navigation.detent(of: .today) == .medium)
        #expect(navigation.sheet(of: .today) == nil)
    }
}
