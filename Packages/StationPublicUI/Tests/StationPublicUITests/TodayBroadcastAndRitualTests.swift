import Foundation
import StationCore
import SwiftUI
import Testing
#if os(macOS)
import AppKit
#endif
@testable import StationDesignKit
@testable import StationPublicUI

struct TodayBroadcastDeckTests {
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
        #expect(TodayAccountCards(in: inputs).pass?.projection.claimToday == .claimed)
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
    @Test func activePassAndCheckInAreBothShown() throws {
        let now = america(12, 4, 9, 0)
        var inputs = try todayPassInputs(readAt: now, expiresAt: america(12, 8, 9, 0), claimed: true)
        inputs.checkIn = CheckIn(signedToday: false, totalDays: 3, rewards: [])

        #expect(TodayAccountCards(in: inputs).pass?.daysLeft == 4)
        #expect(TodayAccountCards(in: inputs).checkIn?.days[3].state == .today(signed: false))
    }

    @Test func passExpirationDoesNotAffectLinkedCheckIn() throws {
        let expires = america(12, 4, 9, 0)
        var inputs = try todayPassInputs(readAt: america(12, 3, 7, 0), expiresAt: expires, claimed: true)
        inputs.checkIn = CheckIn(signedToday: false, totalDays: 3, rewards: [])

        #expect(TodayAccountCards(in: inputs).pass?.daysLeft == 1)
        inputs.now = expires.addingTimeInterval(-1)
        #expect(TodayAccountCards(in: inputs).pass?.daysLeft == 0)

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
}

struct TodayCheckInWindowTests {
    #if os(macOS)
    @Test(arguments: [(viewport: 346.0, expected: 346.0), (viewport: 280.0, expected: 306.0)])
    func theHostedCheckInRowExpandsToFitOrKeepsItsIdealWidth(viewport: CGFloat, expected: CGFloat) {
        let row = TodayCheckInStripLayout(viewportWidth: viewport) {
            HStack(spacing: 5) {
                Color.clear.frame(width: 60, height: 84)
                ForEach(0..<6) { _ in
                    Color.clear.frame(width: 34, height: 84)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(TodayCheckInStripLayout.padding)
        }
        let host = NSHostingView(rootView: row)
        #expect(host.fittingSize == CGSize(width: expected, height: 96))
    }
    #endif

    @Test func checkInStripPreservesFittedAndOverflowWidths() {
        let fitted = TodayCheckInStripLayout.rowProposal(idealWidth: 306, viewportWidth: 346)
        let exactFit = TodayCheckInStripLayout.rowProposal(idealWidth: 306, viewportWidth: 306)
        let overflow = TodayCheckInStripLayout.rowProposal(idealWidth: 306, viewportWidth: 280)
        #expect(fitted.width == 346)
        #expect(exactFit.width == 306)
        #expect(overflow == .unspecified)

        let inputs = PublicInputs(now: america(2, 29, 8, 0, year: 2028))
        let open = TodayCheckInWindow(.init(signedToday: false, totalDays: 28, rewards: []), in: inputs)
        let signed = TodayCheckInWindow(.init(signedToday: true, totalDays: 29, rewards: []), in: inputs)
        #expect(TodayCheckInStripLayout.maximumViewportWidth(days: open.days, tileFlipped: false) == 72)
        #expect(TodayCheckInStripLayout.maximumViewportWidth(days: signed.days, tileFlipped: false) == 72)
        #expect(TodayCheckInStripLayout.maximumViewportWidth(days: signed.days, tileFlipped: true) == nil)
    }

    @Test func onlyUnsignedSealedTilesBreatheAndRetryRestartsTheHalo() {
        var phase = TodayCheckInRitualPhase.initial(signedToday: false)
        #expect(phase.showsHalo(signedToday: false))
        #expect(!phase.showsHalo(signedToday: true))
        phase = phase.onTapSign()
        #expect(!phase.showsHalo(signedToday: false))
        #expect(phase.onSignedResult(succeeded: false).showsHalo(signedToday: false))
        phase = phase.onSignedResult(succeeded: true)
        #expect(!phase.showsHalo(signedToday: false))
        #expect(!phase.onStampSettled().showsHalo(signedToday: true))
    }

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
