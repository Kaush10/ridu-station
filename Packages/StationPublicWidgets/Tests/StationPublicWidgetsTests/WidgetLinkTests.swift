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

        #expect(PublicWidgetLinks.battery.absoluteString == "ridustation://public/today?detent=medium&deck=battery")
        #expect(PublicWidgetLinks.endgame.absoluteString == "ridustation://public/endgame")
    }

    @Test func liveActivitiesOpenWhatTheyCount() async throws {
        let due = PublicLiveActivityPlan.due(try await fixtureSnapshot(.today), at: america(12, 4, 12, 53))

        #expect(due.map(\.content.kind) == [.battery, .endgame])
        #expect(due.map { PublicWidgetLinks.url(for: $0.content).absoluteString } == [
            "ridustation://public/today?detent=medium&deck=battery", "ridustation://public/endgame",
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
