import CoreGraphics
import Foundation
import StationCore
import SwiftUI
import Testing
@testable import StationDesignKit
@testable import StationPublicUI

struct TodayBroadcastDeckTests {
    @Test func batteryFigureKeepsTheDotsAndGapsIn182() throws {
        let matrix = try #require(DotMatrixFigure.matrix(for: "182"))
        try #require(abs(matrix.size.width - 75.2) < 0.001)
        try #require(abs(matrix.size.height - 31.8) < 0.001)
        let scale: CGFloat = 3
        let width = Int(ceil(matrix.size.width * scale))
        let height = Int(ceil(matrix.size.height * scale))
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                             bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(gray: 1, alpha: 1)
        context.addPath(matrix.path.cgPath)
        context.fillPath()
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        func lightsDot(at center: CGPoint) -> Bool {
            let row = height - 1 - Int(center.y * scale)
            return pixels[row * context.bytesPerRow + Int(center.x * scale)] > 127
        }

        let digits = [
            ["..#..", ".##..", "..#..", "..#..", "..#..", "..#..", ".###."],
            [".###.", "#...#", "#...#", ".###.", "#...#", "#...#", ".###."],
            [".###.", "#...#", "....#", "..##.", ".#...", "#....", "#####"],
        ]
        for (digit, rows) in digits.enumerated() {
            for (row, pattern) in rows.enumerated() {
                for (column, mark) in pattern.enumerated() {
                    let center = CGPoint(x: 1.8 + 26.4 * CGFloat(digit) + 4.7 * CGFloat(column),
                                         y: 1.8 + 4.7 * CGFloat(row))
                    #expect(lightsDot(at: center) == (mark == "#"), "Digit \(digit), row \(row), column \(column)")
                }
            }
        }
        #expect(!lightsDot(at: CGPoint(x: 24, y: 1.8)))
        #expect(DotMatrixFigure.matrix(for: "?") == nil)
    }

    @Test(arguments: [393.0, 402.0])
    func primaryBroadcastSurfacesRasterizeAt3x(phoneWidth: CGFloat) throws {
        let deckWidth = phoneWidth - 2 * PublicMetric.gutter
        let layers = TodayBroadcastDeck.slabBacking.rasterLayers(in: CGSize(width: deckWidth, height: 430), scale: 3)
        let cache = PublicSurfaceRasterCache()
        let environment = EnvironmentValues()
        for layer in [layers.outer, layers.inner] {
            let image = try #require(cache.image(for: layer.surface, size: layer.size, scale: 3, environment: environment))
            #expect(cache.image(for: layer.surface, size: layer.size, scale: 3, environment: environment) === image)
        }

        for (surface, height) in [(TodayBroadcastDeck.tvBezel, 234.0), (TodayBroadcastDeck.batteryBaySurface, 156.0)] {
            let margins = 2 * surface.outset
            let size = CGSize(width: deckWidth - 24 + margins, height: height + margins)
            let image = try #require(cache.image(for: surface, size: size, scale: 3, environment: environment))
            #expect(cache.image(for: surface, size: size, scale: 3, environment: environment) === image)
        }
        #expect(cache.counts.misses == 4)
        #expect(cache.counts.hits == 4)
        #expect(cache.counts.oversizedFallbacks == 0)
    }

    @Test func versionChannelUsesTheActiveFeedCover() throws {
        let feed = PublicEventsFeedClient.bundled
        var inputs = PublicInputs(now: america(12, 4, 9, 0),
                                  events: CatalogFeed(content: feed, origin: .bundled(fallbackFrom: nil)))
        let cover = try #require(feed.versionCover)
        let channels = TodayBroadcastChannel.channels(in: inputs, activeNow: TodayBoard(inputs).activeNow)
        #expect(channels.first?.id == .version)
        #expect(channels.first?.artwork == [cover])

        inputs.remoteArt = false
        let offlineChannels = TodayBroadcastChannel.channels(in: inputs, activeNow: TodayBoard(inputs).activeNow)
        #expect(offlineChannels.first?.artwork == [])
    }

    @Test func fullDeckUsesTheVersionTheFeaturedEventAndBothLimitedPortraits() async throws {
        var inputs = try await openScene(.today).inputs
        #expect(TodayAccountCards(in: inputs).pass?.seal(for: .peek) == .dailyPass(.peek, claimed: true))
        inputs.remoteArt = true
        let channels = TodayBroadcastChannel.channels(in: inputs, activeNow: TodayBoard(inputs).activeNow)

        #expect(channels.map(\.id) == [.version, .featured, .banners])
        #expect(channels.map(\.title) == ["The Finality of the Day", "Lost in a Theatrical Dream", "Lighter · Miyabi"])
        #expect(channels[0].destination == .events)
        #expect(channels[0].artwork.isEmpty)
        #expect(channels[1].destination == .event("Lost in a Theatrical Dream@2026-12-02 15:00:00"))
        #expect(channels[1].artwork.count == 1)
        #expect(channels[2].ends == america(12, 11, 23, 59, 59))
        #expect(channels[2].artwork == [
            try #require(inputs.catalog.agent(named: "Lighter")?.portrait),
            try #require(inputs.catalog.agent(named: "Miyabi")?.portrait),
        ])
    }

    @Test func partialDeckRetainsOnlyChannelsWithLiveData() async throws {
        var inputs = try await openScene(.today).inputs
        inputs.events = nil
        var channels = TodayBroadcastChannel.channels(in: inputs, activeNow: TodayBoard(inputs).activeNow)

        #expect(channels.map(\.id) == [.banners])
        #expect(channels[0].title == "Lighter · Miyabi")
        #expect(channels[0].artwork.isEmpty)

        inputs.now = america(12, 12, 12, 0)
        channels = TodayBroadcastChannel.channels(in: inputs, activeNow: TodayBoard(inputs).activeNow)
        #expect(channels.map(\.title) == ["Sunbringer · Robin"])
    }

    @Test func coldStartNeedsNoAccountAndNeverFillsMissingSlots() async throws {
        var inputs = try await openScene(.todayColdStart).inputs
        let available = TodayBroadcastChannel.channels(in: inputs, activeNow: TodayBoard(inputs).activeNow)
        #expect(inputs.account == .none)
        #expect(available.map(\.id) == [.version, .featured, .banners])

        inputs.events = nil
        inputs.banners = nil
        let waiting = TodayBroadcastChannel.channels(in: inputs, activeNow: TodayBoard(inputs).activeNow)
        #expect(waiting.isEmpty)
    }
}

struct TodayAccountCardsTests {
    @Test(arguments: [true, false]) func passChangesSealSizeAndOnlyUsesTheCurrentGameDayClaim(claimed: Bool) throws {
        let read = america(12, 4, 4, 0)
        let expires = america(1, 8, 6, 0, year: 2027)
        var inputs = try passInputs(readAt: read, expiresAt: expires, claimed: claimed)
        let peek = TodayPassTicket.Presentation.peek
        let expanded = peek.toggled
        let fresh = try ticket(in: inputs)

        #expect(fresh.daysLeft == 35)
        #expect(fresh.remainingInBlock == 5)
        #expect(fresh.polychromesRemaining == 3_150)
        #expect(fresh.seal(for: peek) == .dailyPass(.peek, claimed: claimed))
        #expect(fresh.seal(for: expanded) == .dailyPass(.ticket, claimed: claimed))
        #expect(fresh.seal(for: expanded.toggled) == .dailyPass(.peek, claimed: claimed))

        inputs.now = america(12, 5, 3, 59)
        #expect(try ticket(in: inputs).seal(for: expanded) == .dailyPass(.ticket, claimed: claimed))
        inputs.now = america(12, 5, 4, 0)
        let stale = try ticket(in: inputs)
        #expect(stale.claimedToday == nil)
        #expect(stale.seal(for: expanded) == .dailyPass(.ticket, claimed: false))
        #expect(stale.polychromesRemaining == 3_060)
    }

    @Test func activePassAndCheckInAreBothShown() throws {
        let now = america(12, 4, 9, 0)
        var inputs = try passInputs(readAt: now, expiresAt: america(12, 8, 9, 0), claimed: true)
        inputs.checkIn = CheckIn(signedToday: false, totalDays: 3, rewards: [])

        #expect(try ticket(in: inputs).daysLeft == 4)
        #expect(TodayAccountCards(in: inputs).checkIn?.days[3].state == .today(signed: false))
    }

    @Test func passExpirationDoesNotAffectLinkedCheckIn() throws {
        let expires = america(12, 4, 9, 0)
        var inputs = try passInputs(readAt: america(12, 3, 7, 0), expiresAt: expires, claimed: true)
        inputs.checkIn = CheckIn(signedToday: false, totalDays: 3, rewards: [])

        #expect(try ticket(in: inputs).daysLeft == 1)
        inputs.now = expires.addingTimeInterval(-1)
        #expect(TodayAccountCards(in: inputs).pass == nil)

        inputs.now = expires
        let ritual = try #require(TodayAccountCards(in: inputs).checkIn)
        #expect(TodayAccountCards(in: inputs).pass == nil)
        #expect(ritual.days.map(\.id) == [1, 2, 3, 4, 5, 6, 7])
        inputs.account = .uidOnly(fixtureRole)
        #expect(TodayAccountCards(in: inputs).checkIn == nil)
        inputs.account = .hoyolab(fixtureRole, fixtureAccount)
        inputs.checkIn = nil
        #expect(TodayAccountCards(in: inputs).checkIn == nil)
    }

    @Test func fullThirtyDayBlockLeavesNoElapsedSegments() throws {
        let now = america(12, 4, 9, 0)
        let inputs = try passInputs(readAt: now, expiresAt: now.addingTimeInterval(60 * 86_400), claimed: nil)
        let active = try ticket(in: inputs)

        #expect(active.remainingInBlock == 30)
        #expect(active.polychromesRemaining == 5_400)
        #expect(active.seal(for: .peek) == .dailyPass(.peek, claimed: false))
    }

    private func ticket(in inputs: PublicInputs) throws -> TodayPassTicket {
        try #require(TodayAccountCards(in: inputs).pass)
    }

    private func passInputs(readAt: Date, expiresAt: Date, claimed: Bool?) throws -> PublicInputs {
        var inputs = PublicInputs(now: readAt, account: .hoyolab(fixtureRole, fixtureAccount))
        inputs.archive.profiles.upsert(fixtureRole, linkedAccount: fixtureAccount)
        try inputs.archive.recordToday(TodaySnapshot(
            uid: fixtureRole.uid, readAt: readAt,
            battery: .init(current: 240, max: 240, fullAt: readAt, provenance: .live(readAt: readAt)),
            engagement: .init(current: 400, max: 400), scratchCard: .scratched, videoStore: .running,
            interKnotPass: .active(expiresAt: expiresAt), riduWeekly: nil, lostVoidBounty: nil, memberCardClaimedToday: claimed))
        return inputs
    }
}

struct TodayCheckInWindowTests {
    @Test func todayIsTheNextRewardSlotEvenAfterMissedDates() {
        let inputs = PublicInputs(now: america(12, 11, 8, 0))
        let rewards = Array(repeating: CheckIn.Reward(name: "Dennies", count: 5_000), count: 7)
            + [.init(name: "Polychrome", count: 20)]
        let window = TodayCheckInWindow(.init(signedToday: false, totalDays: 7, rewards: rewards), in: inputs)

        #expect(window.days.map(\.id) == [8, 9, 10, 11, 12, 13, 14])
        #expect(window.days.first == .init(id: 8, state: .today(signed: false), reward: .init(name: "Polychrome", count: 20)))
        #expect(window.days.last == .init(id: 14, state: .upcoming, reward: nil))
        #expect(window.summary == "7 of 11 signed in December")
    }

    @Test func signingKeepsTheCurrentRewardAndItsWeekInView() {
        let inputs = PublicInputs(now: america(12, 11, 8, 0))
        let rewards = Array(repeating: CheckIn.Reward(name: "Polychrome", count: 20), count: 7)
        let window = TodayCheckInWindow(.init(signedToday: true, totalDays: 7, rewards: rewards), in: inputs)

        #expect(window.days.map(\.id) == [1, 2, 3, 4, 5, 6, 7])
        #expect(window.days.map(\.state) == Array(repeating: .complete, count: 6) + [.today(signed: true)])
        #expect(window.days.last?.reward == .init(name: "Polychrome", count: 20))
        #expect(window.signedToday)
    }

    @Test func monthBoundariesKeepTheFinalSlotsAndOmitAnImpossibleDenominator() {
        let beforeReset = PublicInputs(now: america(3, 1, 3, 59, year: 2028))
        let leapDay = TodayCheckInWindow(.init(signedToday: true, totalDays: 29, rewards: []), in: beforeReset)
        #expect(leapDay.days == [.init(id: 29, state: .today(signed: true), reward: nil)])
        #expect(leapDay.summary == "29 of 29 signed in February")

        let laggingCalendar = PublicInputs(now: america(3, 1, 8, 0))
        let summary = TodayCheckInWindow(.init(signedToday: true, totalDays: 3, rewards: []), in: laggingCalendar)
        #expect(summary.summary == "3 signed in March")
    }

    @Test func signedTodayMarksTodaysDayAsSignedAlongsideCompletedDays() async throws {
        let station = try await openScene(.todayCheckIn)
        let unsigned = try #require(TodayAccountCards(in: station.inputs).checkIn)
        #expect(unsigned.days.map(\.isSigned) == [true, true, true, false, false, false, false])

        await station.signCheckIn()
        let signed = try #require(TodayAccountCards(in: station.inputs).checkIn)
        #expect(signed.signedToday)
        #expect(signed.days.map(\.isSigned) == [true, true, true, true, false, false, false])
    }

    @Test func collapsedPassOnlyClaimsDownwardDominantDrags() {
        #expect(!TodayPassSnapGeometry.acceptsPeekPull(CGSize(width: 0, height: -20)))
        #expect(!TodayPassSnapGeometry.acceptsPeekPull(CGSize(width: 20, height: 0)))
        #expect(!TodayPassSnapGeometry.acceptsPeekPull(CGSize(width: -20, height: 8)))
        #expect(!TodayPassSnapGeometry.acceptsPeekPull(CGSize(width: 12, height: 12)))
        #expect(TodayPassSnapGeometry.acceptsPeekPull(CGSize(width: 0, height: 20)))
        #expect(TodayPassSnapGeometry.acceptsPeekPull(CGSize(width: -8, height: 20)))
    }

    @Test func passSnapGrammarRubberBandsArmsAndCatchesMidFlight() {
        #expect(TodayPassSnapGeometry.pullOffset(0) == 0)
        #expect(TodayPassSnapGeometry.pullOffset(20) == 20)
        #expect(TodayPassSnapGeometry.pullOffset(32) == 32)
        let stretched = TodayPassSnapGeometry.pullOffset(100)
        #expect(stretched > 32 && stretched < 32 + 48)

        #expect(!TodayPassSnapGeometry.isArmed(pull: 31.9))
        #expect(TodayPassSnapGeometry.isArmed(pull: 32))
        #expect(TodayPassSnapGeometry.shouldOpen(pull: 32, velocity: 0))
        #expect(TodayPassSnapGeometry.shouldOpen(pull: 12, velocity: 350))
        #expect(!TodayPassSnapGeometry.shouldOpen(pull: 20, velocity: 100))
        #expect(!TodayPassSnapGeometry.shouldOpen(pull: 0, velocity: 600))

        #expect(TodayPassSnapGeometry.shouldTuck(pushUp: 32, velocity: 0))
        #expect(TodayPassSnapGeometry.shouldTuck(pushUp: 8, velocity: 350))
        #expect(!TodayPassSnapGeometry.shouldTuck(pushUp: 16, velocity: 100))

        #expect(TodayPassSnapGeometry.settleMidFlight(progress: 0.2, velocity: 400) == .expanded)
        #expect(TodayPassSnapGeometry.settleMidFlight(progress: 0.8, velocity: -400) == .peek)
        #expect(TodayPassSnapGeometry.settleMidFlight(progress: 0.6, velocity: 0) == .expanded)
        #expect(TodayPassSnapGeometry.settleMidFlight(progress: 0.4, velocity: 0) == .peek)

        #expect(TodayPassSnapGeometry.unitVelocity(velocity: 560, from: 0, to: 1) == 2)
        #expect(TodayPassSnapGeometry.unitVelocity(velocity: -560, from: 0, to: 1) == 0)

        let start = ContinuousClock.now
        let flight = TodayPassFlight(from: 0, to: 1, unitVelocity: 0, start: start)
        #expect(flight.progress(at: start) == 0)
        let midway = flight.progress(at: start + .milliseconds(120))
        #expect(midway > 0.1 && midway < 1.1)
        #expect(flight.progress(at: start + .seconds(3)) == 1)
    }

    @Test func broadcastBatteryMapsThreeInGameBulbsAndCheckInSummarySplitsLead() async throws {
        let station = try await openScene(.today)
        let board = TodayBoard(station.inputs)
        let source = try #require(station.inputs.today?.battery)
        let battery = try #require(board.battery)
        let bay = TodayBroadcastBattery(
            instrument: TodayBatteryInstrument(battery, source: source, now: station.inputs.now),
            dailies: board.bulbs,
            nextDailyReset: station.inputs.clock.nextDailyReset(after: station.inputs.now)
        )
        #expect(bay.inGameBulbs.map(\.label) == ["ENGAGE", "SCRATCH", "VIDEO"])
        #expect(bay.inGameBulbs.map(\.isDone) == [true, true, true])

        let checkInStation = try await openScene(.todayCheckIn)
        let ritual = try #require(TodayAccountCards(in: checkInStation.inputs).checkIn)
        #expect(ritual.summaryLead == "3 of 4")
        #expect(ritual.summaryTail == " signed in December")
    }
}
