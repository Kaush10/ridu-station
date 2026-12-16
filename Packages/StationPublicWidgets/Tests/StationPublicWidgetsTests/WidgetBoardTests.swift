import Foundation
import StationCore
import StationDesignKit
import StationPublicUI
import SwiftUI
import Testing
import WidgetKit
@testable import StationPublicWidgets

struct WidgetBoardTests {
    @Test func tintedActivityLevelsRemainDistinctAfterColorIsRemoved() {
        let values = [ActivityLampState.off, .coreDone, .done].map {
            WidgetInk.activity($0, fullColor: false).resolve(in: EnvironmentValues()).opacity
        }
        #expect(values[0] < values[1])
        #expect(values[1] < values[2])
        #expect(values[2] == 1)
        #expect(WidgetInk.activity(.done, fullColor: true) == PublicColor.lampGreen)
    }

    @Test func thePaperMorningReadsAsPaperDrawsIt() async throws {
        let face = PublicWidgetBoard.face(source(try await fixtureSnapshot(.today)), at: america(12, 4, 9, 41),
                                          kind: .battery, family: .systemLarge)
        let format = PublicWidgetFormat()

        #expect(face.proxy?.nickname == "Proxy")
        #expect(face.battery.reading == .live)
        #expect(face.battery.current == 182)
        #expect(face.battery.fullAt.map { format.time($0) } == "3:29 PM")
        #expect(face.battery.nextChargeAt == america(12, 4, 9, 47))
        #expect(face.battery.meter == CellMeterReading(value: 182, capacity: 240))
        #expect(face.battery.meter.lit == 12)

        #expect(face.dailies.bulbs.map(\.name) == ["Engagement", "Scratch", "Video Store", "Check-in"])
        #expect(face.dailies.bulbs.map(\.done) == [true, true, true, false])
        #expect(face.dailies.done == 3)
        #expect(face.dailies.spokenCount == "3 of 4 dailies done")
        #expect(face.dailies.spokenDetails == "Engagement, done. Scratch, done. Video Store, done. Check-in, not done")
        #expect(format.time(face.dailies.resetsAt) == "4:00 AM")

        #expect(face.weekly.rows.map(\.current) == [3, 700, 2])
        #expect(face.weekly.rows.map(\.max) == [3, 1300, 4])
        #expect(face.weekly.done == 1)
        #expect(format.weekday(face.weekly.resetsAt) == "Mon")
        #expect(PublicWidgetFormat.span(face.weekly.resetsAt.timeIntervalSince(face.date)) == "2d 18h")

        let lead = try #require(face.endgame.closingFirst)
        #expect(lead.mode == .deadlyAssault(stars: 6, maxStars: 9, score: 14_920))
        #expect(PublicWidgetFormat.closesIn(lead.closes.timeIntervalSince(face.date)) == ("19", "h"))
        #expect(format.weekdayTime(lead.closes) == "Sat 4:00 AM")
        #expect(lead.isClosingSoon(at: face.date))
        let shiyu = try #require(face.endgame.shiyu)
        #expect(shiyu.mode == .shiyuDefense(rating: "S"))
        #expect(PublicWidgetFormat.span(shiyu.closes.timeIntervalSince(face.date)) == "6d 18h")
        #expect(format.weekdayMonthDay(shiyu.closes) == "Fri Dec 11")
        #expect(!shiyu.isClosingSoon(at: face.date))

        #expect(face.events.toClaim == 4)
        #expect(face.events.nextEnds.map { format.weekdayMonthDay($0) } == "Wed Dec 9")

        let drop = try #require(face.doubleDrop)
        #expect(drop.name == "Area Patrol")
        #expect(drop.ends == america(12, 8, 3, 59, 59))
        #expect((drop.days, drop.elapsedDays) == (7, 3))
        #expect(format.weekdayTime(PublicWidgetFormat.closing(drop.ends)) == "Tue 4:00 AM")
        #expect(PublicWidgetFormat.closing(lead.closes) == lead.closes)

        let activity = try #require(face.activity)
        #expect((activity.activeDays, activity.days) == (156, 187))
        #expect(activity.columns.count == 26)
        #expect(activity.columns.last == [.coreDone, .done, .done, .done, .done, nil, nil])
        #expect(activity.months == ["Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"])
    }

    @Test func guestWidgetUsesThePublishedEventsAndAssaultWithoutBundledData() async throws {
        let snapshot = try await fixtureSnapshot(.todayColdStart)
        let at = america(12, 4, 9, 41)
        let face = PublicWidgetBoard.face(
            PublicWidgetSource(snapshot: snapshot, feed: [], endgame: .none, fallbackRegion: .america), at: at
        )

        #expect(face.events.running == 6)
        #expect(face.events.nextEnds == america(12, 9, 2, 59, 59))
        #expect(face.events.toClaim == nil)
        #expect(face.endgame.assault?.mode == .deadlyAssault(stars: nil, maxStars: 9, score: nil))
        #expect(face.endgame.shiyu?.closes == america(12, 11, 3, 59, 59))
    }

    @Test func aPausedReadShowsAnEstimateThatKeepsCharging() async throws {
        let face = PublicWidgetBoard.face(source(try await fixtureSnapshot(.widgetsPaused)), at: america(12, 4, 12, 53))

        #expect(face.battery.reading == .estimate)
        #expect(face.battery.current == 214)
        #expect(face.battery.meter.lit == 14)
        #expect(face.battery.isNearCap(at: face.date) == false)
    }

    @Test func atTheFullTimeEveryCellTurnsRedAndTheClockStops() async throws {
        let snapshot = try await fixtureSnapshot(.today)
        let before = PublicWidgetBoard.face(source(snapshot), at: america(12, 4, 15, 28))
        let capped = PublicWidgetBoard.face(source(snapshot), at: america(12, 4, 15, 29))

        #expect(before.battery.current == 239)
        #expect(!before.battery.isCapped)
        #expect(before.battery.isNearCap(at: before.date))
        #expect(capped.battery.current == 240)
        #expect(capped.battery.cappedSince == america(12, 4, 15, 29))
        #expect(capped.battery.meter == CellMeterReading(value: 240, capacity: 240))
        #expect(capped.battery.meter.capped)
        #expect(capped.battery.nextChargeAt == nil)
    }

    @Test func afterTheResetTodaysDailiesGoDarkUntilTheAppReadsAgain() async throws {
        let face = PublicWidgetBoard.face(source(try await fixtureSnapshot(.today)), at: america(12, 5, 4, 0),
                                          kind: .battery, family: .systemLarge)

        #expect(!face.dailies.isKnown)
        #expect(face.dailies.bulbs.allSatisfy { !$0.done })
        #expect(face.dailies.spokenCount == "Dailies status unavailable")
        #expect(face.dailies.spokenDetails == face.dailies.spokenCount)
        #expect(face.dailies.resetsAt == america(12, 6, 4, 0))
        #expect(face.endgame.assault == nil)
        #expect(face.endgame.closingFirst?.mode == .shiyuDefense(rating: "S"))
        #expect(face.activity?.columns.last == [.coreDone, .done, .done, .done, .done, .off, nil])
    }

    @Test func withoutTheAppGroupTheBatteryAsksForALinkAndClocksComeFromTheCatalog() {
        let face = PublicWidgetBoard.face(source(nil), at: america(12, 4, 9, 41))

        #expect(face.proxy == nil)
        #expect(face.battery.reading == .unlinked)
        #expect(face.battery.current == nil)
        #expect(face.battery.meter.lit == 0)
        #expect(!face.dailies.isKnown)
        #expect(face.dailies.resetsAt == america(12, 5, 4, 0))
        #expect(!face.weekly.isKnown)
        #expect(face.weekly.resetsAt == america(12, 7, 4, 0))
        #expect(face.events.toClaim == nil)
        #expect(face.events.running == PublicEventsFeedClient.bundled.events.count {
            if case .doubleDrop = $0.kind { false } else { $0.window.status(at: face.date, on: .america) == .active }
        })
        #expect(face.activity == nil)
        #expect(face.endgame.shiyu == .init(mode: .shiyuDefense(rating: nil), closes: america(12, 11, 3, 59, 59),
                                            isComplete: false))
    }

    @Test func aProfileWithNoProxyLinkedYetShowsTheUnlinkedFace() async throws {
        let snapshot = try await fixtureSnapshot(.todayColdStart)
        let face = PublicWidgetBoard.face(source(snapshot), at: america(12, 4, 9, 41))

        #expect(snapshot.profiles.isEmpty)
        #expect(face.battery.reading == .unlinked)
        #expect(face.events.toClaim == nil)
        #expect(face.endgame.assault == .init(mode: .deadlyAssault(stars: nil, maxStars: 9, score: nil),
                                              closes: america(12, 5, 4, 0), isComplete: false))
        #expect(face.endgame.shiyu == .init(mode: .shiyuDefense(rating: nil), closes: america(12, 11, 3, 59, 59),
                                            isComplete: false))
    }
}
