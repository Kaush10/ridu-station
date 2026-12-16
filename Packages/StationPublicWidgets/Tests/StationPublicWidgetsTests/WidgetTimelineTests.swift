import Foundation
import StationCore
import StationPublicUI
import Testing
import WidgetKit
@testable import StationPublicWidgets

struct WidgetTimelineTests {
    @Test func guestTimelineUsesTheSettingsRegionThroughTheLiveSource() throws {
        let suite = "ridu.widget-region.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let region: ServerRegion = NSTimeZone.default.secondsFromGMT() > 0 ? .america : .asia
        defaults.set(region.rawValue, forKey: "StationPublic.fallbackRegion")
        let folder = FileManager.default.temporaryDirectory.appending(path: "\(suite).bundle")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let info = [StationPublicStore.appGroupInfoKey: suite, "CFBundleIdentifier": suite]
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: folder.appending(path: "Info.plist"))
        let bundle = try #require(Bundle(url: folder))
        let now = america(12, 4, 9, 41)

        let source = PublicWidgetSource.live(bundle: bundle)
        let reset = region.clock.nextDailyReset(after: now)

        #expect(source.snapshot == nil)
        #expect(PublicWidgetBoard.face(source, at: now).dailies.resetsAt == reset)
        #expect(PublicWidgetTimeline.dates(.battery, source, from: now) == [now, reset])

        defaults.set(ServerRegion.europe.rawValue, forKey: "StationPublic.fallbackRegion")
        let reloaded = PublicWidgetSource.live(bundle: bundle)
        let europeanReset = ServerRegion.europe.clock.nextDailyReset(after: now)
        #expect(PublicWidgetTimeline.dates(.battery, reloaded, from: now) == [now, europeanReset])
    }

    @Test(arguments: [WidgetFamily.systemSmall, .systemMedium])
    func compactBatteryChargeEntriesDoNotBuildPlayHistory(family: WidgetFamily) async throws {
        let source = source(try await fixtureSnapshot(.today))
        let now = america(12, 4, 9, 41)
        let faces = PublicWidgetTimeline.faces(.battery, source, family: family, from: now)

        #expect(faces.prefix(3).map(\.battery.current) == [182, 183, 184])
        #expect(faces.compactMap(\.activity).isEmpty)
    }

    @Test func largeBatteryEntriesShareOnePlayGridUntilTheGameDayChanges() async throws {
        let source = source(try await fixtureSnapshot(.today))
        let now = america(12, 4, 9, 41)
        let reset = america(12, 5, 4, 0)
        let faces = PublicWidgetTimeline.faces(.battery, source, family: .systemLarge, from: now)
        let first = try #require(faces.first?.activity)
        let afterReset = try #require(faces.first { $0.date == reset }?.activity)

        #expect(first.columns.count == 26)
        #expect(afterReset.days == first.days + 1)
        first.columns.withUnsafeBufferPointer { initial in
            for face in faces.prefix(while: { $0.date < reset }) {
                let grid = face.activity?.columns
                #expect(grid?.withUnsafeBufferPointer { $0.baseAddress == initial.baseAddress } == true)
            }
        }
        #expect(PublicWidgetTimeline.faces(.dailyWeekly, source, family: .systemLarge, from: now)
            .compactMap(\.activity).isEmpty)
    }

    @Test func theBatteryTimelineStepsEveryChargeAndFlipsToCappedAtTheFullTime() async throws {
        let source = source(try await fixtureSnapshot(.today))
        let now = america(12, 4, 9, 41)
        let dates = PublicWidgetTimeline.dates(.battery, source, from: now)

        #expect(dates.first == now)
        let charges = dates.filter { $0 > now && $0 <= america(12, 4, 15, 29) }
        #expect(charges.count == 58)
        #expect(charges.first == america(12, 4, 9, 47))
        #expect(charges.last == america(12, 4, 15, 29))
        #expect(zip(charges, charges.dropFirst()).allSatisfy { $1.timeIntervalSince($0) == 360 })
        #expect(dates.contains(america(12, 5, 4, 0)))
        #expect(dates.allSatisfy { $0.timeIntervalSince(now) <= PublicWidgetTimeline.horizon })

        let values = charges.map { PublicWidgetBoard.face(source, at: $0).battery.current }
        #expect(values == Array(183...240))
        let last = PublicWidgetBoard.face(source, at: america(12, 4, 15, 29)).battery
        #expect(last.isCapped)
        #expect(last.meter.capped)
        #expect(last.meter.lit == 16)
        let penultimate = PublicWidgetBoard.face(source, at: america(12, 4, 15, 23)).battery
        #expect(!penultimate.isCapped)
        #expect(penultimate.meter.lit == 15)
    }

    @Test func anEstimateTicksOnTheSameChargesAndStaysAnEstimate() async throws {
        let source = source(try await fixtureSnapshot(.widgetsPaused))
        let now = america(12, 4, 12, 53)
        let dates = PublicWidgetTimeline.dates(.battery, source, from: now)

        #expect(Array(dates.prefix(3)) == [now, america(12, 4, 12, 59), america(12, 4, 13, 5)])
        let faces = dates.prefix(3).map { PublicWidgetBoard.face(source, at: $0).battery }
        #expect(faces.map(\.current) == [214, 215, 216])
        #expect(faces.allSatisfy { $0.reading == .estimate })
    }

    @Test func afterTwoDaysTheBatteryStaysCappedAndTheTimelineStillIncludesReset() async throws {
        let source = source(try await fixtureSnapshot(.today))
        let now = america(12, 6, 16, 29)
        let dates = PublicWidgetTimeline.dates(.battery, source, from: now)
        let battery = PublicWidgetBoard.face(source, at: now).battery

        #expect(battery.current == 240)
        #expect(battery.cappedSince == america(12, 4, 15, 29))
        #expect(battery.nextChargeAt == nil)
        #expect(dates.first == now)
        #expect(dates.contains(america(12, 7, 4, 0)))
        #expect(dates == Array(Set(dates)).sorted())
        #expect(dates.allSatisfy { $0 <= america(12, 7, 16, 29) })
    }

    @Test func endgameTimelinesStepEachHourAndEachMinuteOfTheLastHour() async throws {
        let source = source(try await fixtureSnapshot(.today))
        let now = america(12, 4, 9, 41)
        let dates = PublicWidgetTimeline.dates(.endgameEvents, source, from: now)

        #expect(dates.contains(america(12, 5, 4, 0)))
        #expect(dates.contains(america(12, 5, 3, 0)))
        #expect(dates.contains(america(12, 5, 3, 59)))
        #expect(dates.contains(america(12, 4, 10, 0)))
        #expect(!dates.contains(america(12, 4, 9, 47)))
        let afterClose = PublicWidgetBoard.face(source, at: america(12, 5, 4, 0))
        #expect(afterClose.endgame.assault == nil)
        let hourBefore = PublicWidgetBoard.face(source, at: america(12, 5, 3, 0))
        #expect(PublicWidgetFormat.closesIn(try #require(hourBefore.endgame.assault).closes.timeIntervalSince(hourBefore.date))
            == ("1", "h"))
    }

    @Test func aWeeklyCountdownInsideADayStaysTrueUntilTheNextEntry() async throws {
        let source = source(try await fixtureSnapshot(.today))
        let reset = america(12, 7, 4, 0)
        let dates = PublicWidgetTimeline.dates(.dailyWeekly, source, from: america(12, 6, 9, 41)).filter { $0 <= reset }
        func shown(_ date: Date) -> String { PublicWidgetFormat.span(reset.timeIntervalSince(date)) }

        #expect(dates.map(shown).prefix(3) == ["19h", "18h", "17h"])
        #expect(dates.suffix(3).map(shown) == ["2m", "1m", "0m"])
        for (entry, next) in zip(dates, dates.dropFirst()) {
            #expect(shown(entry) == shown(next.addingTimeInterval(-1)))
        }
        #expect(PublicWidgetFormat.span(5 * 3600, spaced: true) == "5 h")
        #expect(PublicWidgetFormat.span(86_400) == "1d 0h")
    }

    @Test func dailyWeeklyTimelinesReachTheResetAndStopAtTheHorizon() async throws {
        let source = source(try await fixtureSnapshot(.today))
        let now = america(12, 4, 9, 41)
        let dates = PublicWidgetTimeline.dates(.dailyWeekly, source, from: now)

        #expect(dates.contains(america(12, 5, 4, 0)))
        #expect(dates.contains(america(12, 5, 3, 0)))
        #expect(dates.last.map { $0 <= now.addingTimeInterval(PublicWidgetTimeline.horizon) } == true)
        #expect(dates.count < PublicWidgetTimeline.entryLimit)
    }
}
