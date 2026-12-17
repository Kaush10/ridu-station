import Foundation
import StationCore
import StationDesignKit
import StationPublicUI
import SwiftUI
import Testing
import WidgetKit
@testable import StationPublicWidgets

struct WidgetBoardTests {
    @Test func thePaperMorningReadsAsPaperDrawsIt() async throws {
        let face = PublicWidgetBoard.face(source(try await fixtureSnapshot(.today)), at: america(12, 4, 9, 41))

        #expect(face.proxy?.nickname == "Proxy")
        #expect(face.battery.reading == .live)
        #expect(face.battery.current == 182)
        #expect(face.battery.fullAt == america(12, 4, 15, 29))
        #expect(face.battery.nextChargeAt == america(12, 4, 9, 47))

        #expect(face.dailies.bulbs.map(\.name) == ["Engagement", "Scratch", "Video Store", "Check-in"])
        #expect(face.dailies.bulbs.map(\.done) == [true, true, true, false])
        #expect(face.dailies.done == 3)
        #expect(face.dailies.spokenCount == "3 of 4 dailies done")
        #expect(face.dailies.spokenDetails == "Engagement, done. Scratch, done. Video Store, done. Check-in, not done")
        #expect(face.dailies.resetsAt == america(12, 5, 4, 0))

        #expect(face.weekly.rows.map(\.current) == [3, 700, 2])
        #expect(face.weekly.rows.map(\.max) == [3, 1300, 4])
        #expect(face.weekly.done == 1)
        #expect(PublicWidgetFaceView.remaining(face.weekly.resetsAt, at: face.date) == "2d 18h")

        let lead = try #require(face.endgame.closingFirst)
        #expect(lead.mode == .deadlyAssault(stars: 6, maxStars: 9, score: 14_920))
        #expect(PublicWidgetFaceView.remaining(lead.closes, at: face.date) == "18h 19m")
        #expect(lead.isClosingSoon(at: face.date))
        let shiyu = try #require(face.endgame.shiyu)
        #expect(shiyu.mode == .shiyuDefense(rating: "S"))
        #expect(PublicWidgetFaceView.remaining(shiyu.closes, at: face.date) == "6d 18h")
        #expect(!shiyu.isClosingSoon(at: face.date))

        let drop = try #require(face.doubleDrop)
        #expect(drop.name == "Area Patrol")
        #expect(drop.ends == america(12, 8, 3, 59, 59))
    }

    @Test func guestWidgetUsesThePublishedEventsAndAssaultWithoutBundledData() async throws {
        let snapshot = try await fixtureSnapshot(.todayColdStart)
        let at = america(12, 4, 9, 41)
        let face = PublicWidgetBoard.face(
            PublicWidgetSource(snapshot: snapshot, feed: [], endgame: .none, fallbackRegion: .america), at: at
        )

        #expect(face.endgame.assault?.mode == .deadlyAssault(stars: nil, maxStars: 9, score: nil))
        #expect(face.endgame.shiyu?.closes == america(12, 11, 3, 59, 59))
    }

    @Test func aPausedReadShowsAnEstimateThatKeepsCharging() async throws {
        let face = PublicWidgetBoard.face(source(try await fixtureSnapshot(.widgetsPaused)), at: america(12, 4, 12, 53))

        #expect(face.battery.reading == .estimate)
        #expect(face.battery.current == 214)
    }

    @Test func atFullTimeTheChargeRailFillsAndTheClockStops() async throws {
        let snapshot = try await fixtureSnapshot(.today)
        let before = PublicWidgetBoard.face(source(snapshot), at: america(12, 4, 15, 28))
        let capped = PublicWidgetBoard.face(source(snapshot), at: america(12, 4, 15, 29))

        #expect(before.battery.current == 239)
        #expect(!before.battery.isCapped)
        #expect(capped.battery.current == 240)
        #expect(capped.battery.cappedSince == america(12, 4, 15, 29))
        #expect(capped.battery.nextChargeAt == nil)
    }

    @Test func afterTheResetTodaysDailiesGoDarkUntilTheAppReadsAgain() async throws {
        let face = PublicWidgetBoard.face(source(try await fixtureSnapshot(.today)), at: america(12, 5, 4, 0))

        #expect(!face.dailies.isKnown)
        #expect(face.dailies.bulbs.allSatisfy { !$0.done })
        #expect(face.dailies.spokenCount == "Dailies status unavailable")
        #expect(face.dailies.spokenDetails == face.dailies.spokenCount)
        #expect(face.dailies.resetsAt == america(12, 6, 4, 0))
        #expect(face.endgame.assault == nil)
        #expect(face.endgame.closingFirst?.mode == .shiyuDefense(rating: "S"))
    }

    @Test func withoutTheAppGroupTheBatteryAsksForALinkAndClocksComeFromTheCatalog() {
        let face = PublicWidgetBoard.face(source(nil), at: america(12, 4, 9, 41))

        #expect(face.proxy == nil)
        #expect(face.battery.reading == .unlinked)
        #expect(face.battery.current == nil)
        #expect(!face.dailies.isKnown)
        #expect(face.dailies.resetsAt == america(12, 5, 4, 0))
        #expect(!face.weekly.isKnown)
        #expect(face.weekly.resetsAt == america(12, 7, 4, 0))
        #expect(face.endgame.shiyu == .init(mode: .shiyuDefense(rating: nil), closes: america(12, 11, 3, 59, 59),
                                            isComplete: false))
    }

    @Test func aProfileWithNoProxyLinkedYetShowsTheUnlinkedFace() async throws {
        let snapshot = try await fixtureSnapshot(.todayColdStart)
        let face = PublicWidgetBoard.face(source(snapshot), at: america(12, 4, 9, 41))

        #expect(snapshot.profiles.isEmpty)
        #expect(face.battery.reading == .unlinked)
        #expect(face.endgame.assault == .init(mode: .deadlyAssault(stars: nil, maxStars: 9, score: nil),
                                              closes: america(12, 5, 4, 0), isComplete: false))
        #expect(face.endgame.shiyu == .init(mode: .shiyuDefense(rating: nil), closes: america(12, 11, 3, 59, 59),
                                            isComplete: false))
    }
}
