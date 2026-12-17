import Foundation
import StationCore
import SwiftUI
import Testing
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

        for (surface, height) in [(PublicSurface.tvBezel, 234.0), (TodayBroadcastDeck.batteryBaySurface, 156.0)] {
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
        let channels = TodayBroadcastChannel.channels(in: inputs)
        guard case .version(let art) = channels.first?.picture else { Issue.record("Missing version"); return }
        #expect(art == cover)
        #expect(channels.first?.destination == nil)

        inputs.remoteArt = false
        guard case .version(let offline) = TodayBroadcastChannel.channels(in: inputs).first?.picture else {
            Issue.record("Missing offline version")
            return
        }
        #expect(offline == nil)
    }

    @Test func deckShowsVersionBothScoresAndCurrentAgents() async throws {
        var inputs = try await openScene(.today).inputs
        #expect(TodayAccountCards(in: inputs).pass?.projection.claimToday == .claimed)
        inputs.remoteArt = true
        let channels = TodayBroadcastChannel.channels(in: inputs)
        try #require(channels.map(\.id) == [.version, .endgame, .banners])
        #expect(channels.map(\.destination) == [nil, .endgame, .events])
        #expect(channels[0].title == "The Finality of the Day")
        guard case .endgame(let scores) = channels[1].picture else { Issue.record("Missing endgame"); return }
        #expect(scores.shiyuValue == "21,300")
        #expect(scores.shiyuBadge == .s)
        #expect(scores.assaultScore == "14,920")
        #expect(scores.stars == 6)
        #expect(scores.limit == 9)
        #expect(channels[1].ends == assaultDeadline.closes)
        guard case .banners(let signals) = channels[2].picture else { Issue.record("Missing banners"); return }
        #expect(channels[2].ends == america(12, 11, 23, 59, 59))
        #expect(channels[2].title == "Lighter · Miyabi")
        #expect(signals.map(\.art) == ["Lighter", "Miyabi"].map { inputs.catalog.agent(named: $0)?.portrait })
    }

    @Test func completedCyclesStillCountDownAndShowAdversity() async throws {
        var inputs = try await openScene(.today).inputs
        let uid = try #require(inputs.uid)
        let earlier = america(12, 5, 4, 0)
        let later = america(12, 11, 4, 0)
        let open = america(12, 1, 4, 0)
        let cycle = AssaultCycle(id: 1023, opens: open, closes: later, stars: 9, score: 20_000, runs: [],
                                 hasHard: true, hardChallenges: [.init(boss: "Boss", stars: 1, score: 12_004)])
        inputs.archive.endgame.recordAssaultRead([cycle], for: uid, readAt: inputs.now)
        let shiyu = ShiyuCycle(id: 62031, opens: open, closes: earlier,
                               outcome: .cleared(rating: .sPlus, frontier: 7, score: 100_426))
        inputs.archive.endgame.recordShiyuRead([shiyu], for: uid, readAt: inputs.now)
        let channel = try #require(TodayBroadcastChannel.channels(in: inputs).first { $0.id == .endgame })
        guard case .endgame(let scores) = channel.picture else { Issue.record("Missing endgame"); return }
        #expect(channel.ends == earlier)
        #expect(scores.shiyuValue == "100,426")
        #expect(scores.shiyuBadge == .sPlus)
        #expect(scores.assaultScore == "12,004")
        #expect(scores.adversity)
        #expect(scores.stars == 1)
        #expect(scores.limit == 3)
    }

    @Test func adversityShowsOneRunAndNeverSubstitutesTheTrialScore() {
        func result(_ runs: [AssaultCycle.Run]) -> TodayBroadcastChannel.Endgame {
            let cycle = AssaultCycle(id: 1023, opens: america(12, 1, 4, 0), closes: america(12, 15, 4, 0),
                                     stars: 9, score: 89_864, runs: [], hasHard: true, hardChallenges: runs)
            return .init(shiyu: .reached(frontier: 4), assault: cycle, remoteArt: false)
        }
        let unplayed = result([])
        #expect(unplayed.assaultScore == nil)
        #expect(unplayed.stars == 0)
        #expect(unplayed.shiyuValue == "Frontier 4")
        let played = result([.init(boss: "A", stars: 2, score: 12_000),
                             .init(boss: "B", stars: 2, score: 12_044),
                             .init(boss: "C", stars: 1, score: 12_300)])
        #expect(played.assaultScore == "12,044")
        #expect(played.stars == 2)
    }

    @Test func phaseTwoReplacesOverlappingPatchLongAgentsAtServerStart() throws {
        // The 3.4 feed keeps Sunbringer and Robin live through the launch of Kafka and Alice.
        let banners = PublicBannersFeedClient.bundled
        let start = america(1, 1, 12, 0, year: 2027)
        let firstEnd = america(1, 12, 14, 59, 59, year: 2027)
        let lastEnd = america(1, 21, 14, 59, 59, year: 2027)
        var inputs = PublicInputs(now: start.addingTimeInterval(-1),
                                  banners: CatalogFeed(content: banners, origin: .bundled(fallbackFrom: nil)))
        #expect(TodayBroadcastChannel.channels(in: inputs).last?.title == "Sunbringer · Robin")
        inputs.now = start
        let channels = TodayBroadcastChannel.channels(in: inputs)
        #expect(channels.map(\.id) == [.endgame, .banners])
        #expect(channels.last?.title == "Kafka · Alice")
        #expect(channels.last?.ends == firstEnd)
        inputs.now = firstEnd
        #expect(TodayBroadcastChannel.channels(in: inputs).last?.title == "Kafka")
        #expect(TodayBroadcastChannel.channels(in: inputs).last?.ends == lastEnd)
        inputs.now = lastEnd
        #expect(TodayBroadcastChannel.channels(in: inputs).map(\.id) == [.endgame])
    }

    @Test func offlineBannerUsesNamesWithoutRequestingPortraits() async throws {
        var inputs = try await openScene(.today).inputs
        inputs.remoteArt = false
        inputs.events = nil
        let channels = TodayBroadcastChannel.channels(in: inputs)
        guard case .banners(let signals) = channels.last?.picture else { Issue.record("Missing banners"); return }
        #expect(signals.map(\.name) == ["Lighter", "Miyabi"])
        #expect(signals.allSatisfy { $0.art == nil })
    }

    @Test func coldStartUsesPublicScheduleWithoutInventingResults() async throws {
        var inputs = try await openScene(.todayColdStart).inputs
        #expect(inputs.account == .none)
        #expect(TodayBroadcastChannel.channels(in: inputs).map(\.id) == [.version, .endgame, .banners])
        inputs.events = nil
        inputs.banners = nil
        let waiting = TodayBroadcastChannel.channels(in: inputs)
        #expect(waiting.map(\.id) == [.endgame])
        guard case .endgame(let scores) = waiting.first?.picture else { Issue.record("Missing endgame"); return }
        #expect(scores.shiyuValue == "—")
        #expect(scores.assaultScore == nil)
        #expect(scores.stars == nil)
        #expect(!scores.remoteArt)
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
    @Test func inspectingAnotherDayCannotTriggerAClaim() {
        let inputs = PublicInputs(now: america(12, 4, 8, 0))
        let checkIn = CheckIn(signedToday: false, totalDays: 3, rewards: [])
        let window = TodayCheckInWindow(checkIn, in: inputs)
        #expect(CheckInControl(window: window, action: .idle, selection: nil) == .ready)
        #expect(CheckInControl(window: window, action: .idle, selection: 2) == .received)
        #expect(CheckInControl(window: window, action: .idle, selection: 7) == .upcoming)
        #expect(CheckInControl(window: window, action: .signing, selection: nil) == .sending)
        #expect(CheckInControl(window: window, action: .failed(.decodeError), selection: nil) == .retry)
    }

    @Test func accountGatesRouteOnlyTodaysUnclaimedReward() {
        var inputs = PublicInputs(now: america(12, 4, 8, 0))
        let gates: [(HoYoLABError, PublicAccountPage)] = [
            (.captchaRequired(retcode: 1034), .verify),
            (.chroniclePrivate(retcode: 10102), .verify),
            (.sessionExpired(retcode: -100), .signIn),
        ]
        for (error, page) in gates {
            inputs.gate = .paused(error, since: inputs.now)
            let window = TodayCheckInWindow(.init(signedToday: false, totalDays: 3, rewards: []), in: inputs)
            #expect(CheckInControl(window: window, action: .idle, selection: nil) == .account(page))
            #expect(CheckInControl(window: window, action: .failed(error), selection: nil) == .account(page))
            #expect(CheckInControl(window: window, action: .idle, selection: 2) == .received)
            #expect(CheckInControl(window: window, action: .idle, selection: 5) == .upcoming)
            let signed = TodayCheckInWindow(.init(signedToday: true, totalDays: 4, rewards: []), in: inputs)
            #expect(CheckInControl(window: signed, action: .idle, selection: nil) == .received)
        }
    }

    @Test func retryOnlyAppearsWhenTheClaimCanRun() {
        var inputs = PublicInputs(now: america(12, 4, 8, 0))
        let retryAt = inputs.now.addingTimeInterval(60)
        let checkIn = CheckIn(signedToday: false, totalDays: 3, rewards: [])
        inputs.gate = .retryLater(.offline, at: retryAt)
        let waiting = TodayCheckInWindow(checkIn, in: inputs)
        #expect(CheckInControl(window: waiting, action: .failed(.offline), selection: nil) == .paused("Check connection"))
        inputs.now = retryAt
        let ready = TodayCheckInWindow(checkIn, in: inputs)
        #expect(CheckInControl(window: ready, action: .failed(.offline), selection: nil) == .retry)
    }

    @MainActor @Test func zeroWeeklyClearsDrawThreeSeparateUnlitSegments() throws {
        let meter = PublicSegments(lit: 0, of: 3).frame(width: 120)
        let renderer = ImageRenderer(content: meter)
        renderer.scale = 3
        let image = try #require(renderer.cgImage)
        let context = try #require(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                             bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let middle = bytes.advanced(by: image.height / 2 * context.bytesPerRow)
        // The three centers are opaque and the four-point gaps are clear.
        let samples = [19, 39, 60, 81, 101].map { middle[($0 * image.width / 120) * 4 + 3] }
        #expect(samples == [255, 0, 255, 0, 255])
    }

    @Test func missedIsReservedForRewardsBeyondTheLastReachableSlot() {
        let inputs = PublicInputs(now: america(12, 30, 8, 0))
        let checkIn = CheckIn(signedToday: false, totalDays: 24, rewards: [], lastReachableDay: 26)
        let window = TodayCheckInWindow(checkIn, in: inputs)
        #expect(CheckInControl(window: window, action: .idle, selection: 24) == .received)
        #expect(CheckInControl(window: window, action: .idle, selection: 25) == .ready)
        #expect(CheckInControl(window: window, action: .idle, selection: 26) == .upcoming)
        #expect(CheckInControl(window: window, action: .idle, selection: 27) == .missed)
    }

    @MainActor @Test(arguments: [288, 370, 408] as [CGFloat])
    func checkInDrawsSevenKeyFacesAClaimedWellAndTheHeadLamp(width: CGFloat) throws {
        let inputs = PublicInputs(now: america(12, 14, 8, 0))
        let rewards = Array(repeating: CheckIn.Reward(name: "W-Engine Power Supply", count: 2), count: 14)
        let check = CheckIn(signedToday: true, totalDays: 14, rewards: rewards)
        let panel = VStack(spacing: 8) {
            PublicHeadSteadyLamp(model: PublicHeadModel(), tone: .green)
            TodayCheckInRitual(window: TodayCheckInWindow(check, in: inputs)) {}
        }
        .frame(width: width)
        .background(PublicColor.ground)
        .environment(\.colorScheme, .dark)
        .environment(\.dynamicTypeSize, .large)
        let renderer = ImageRenderer(content: panel)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let context = try #require(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                             bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        func green(_ x: CGFloat, _ y: CGFloat) -> Int {
            let column = Int(x * renderer.scale), row = Int(y * renderer.scale)
            guard (0..<image.width).contains(column), (0..<image.height).contains(row) else {
                Issue.record("Sample lies outside the rendered control")
                return 0
            }
            return Int(bytes[row * context.bytesPerRow + column * 4 + 1])
        }
        let height = CGFloat(image.height) / 2
        let pitch = (width - 32) / 7
        // Sample beside the day number and across the top rim of the claimed well, clear of the glyphs.
        let top = height - 12 - PublicMetric.key - 11 - 7 - 74
        #expect(green(width / 2, 10) > 130)
        for slot in 0..<7 {
            let edge = 16 + CGFloat(slot) * pitch
            let face = green(edge + 8, top + 12)
            #expect(face > green(edge, top + 12) + 18)
            #expect((face > 180) == (slot == 6))
        }
        #expect(green(width - 73, height - 49) + 6 < green(width - 73, height - 59))
    }

    @MainActor @Test func checkInKeepsItsFootprintAcrossConfirmation() {
        let inputs = PublicInputs(now: america(12, 4, 8, 0))
        let rewards = Array(repeating: CheckIn.Reward(name: "W-Engine Power Supply", count: 3), count: 7)
        for width: CGFloat in [288, 343, 370] {
            func size(signed: Bool, action: CheckInAction) -> CGSize {
                let check = CheckIn(signedToday: signed, totalDays: signed ? 4 : 3, rewards: rewards)
                let card = TodayCheckInRitual(window: TodayCheckInWindow(check, in: inputs), action: action) {}
                let renderer = ImageRenderer(content: card)
                renderer.proposedSize = ProposedViewSize(width: width, height: nil)
                var measured = CGSize.zero
                renderer.render { size, _ in measured = size }
                return measured
            }
            let before = size(signed: false, action: .idle)
            #expect(abs(before.width - width) < 0.01)
            #expect(before.height > 140)
            #expect(size(signed: false, action: .signing) == before)
            #expect(size(signed: true, action: .idle) == before)
        }
    }

    @Test func todayIsTheNextRewardSlotEvenAfterMissedDates() {
        let inputs = PublicInputs(now: america(12, 11, 8, 0))
        let rewards = Array(repeating: CheckIn.Reward(name: "Dennies", count: 5_000), count: 7)
            + [.init(name: "Polychrome", count: 20)]
        let window = TodayCheckInWindow(.init(signedToday: false, totalDays: 7, rewards: rewards), in: inputs)

        #expect(window.days.map(\.id) == [8, 9, 10, 11, 12, 13, 14])
        #expect(window.days.first == .init(id: 8, state: .today(signed: false), reward: .init(name: "Polychrome", count: 20)))
        #expect(window.days.last == .init(id: 14, state: .upcoming, reward: nil))
        #expect(window.count == "7 days")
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
        #expect(leapDay.days.map(\.id) == Array(23...29))
        #expect(leapDay.today.id == 29 && leapDay.month == "February")

        let laggingCalendar = PublicInputs(now: america(3, 1, 8, 0))
        let summary = TodayCheckInWindow(.init(signedToday: true, totalDays: 3, rewards: []), in: laggingCalendar)
        #expect(summary.count == "3 days" && summary.month == "March")
    }

    @Test func signedTodayMarksTodaysDayAsSignedAlongsideCompletedDays() async throws {
        let station = try await openScene(.todayCheckIn)
        let unsigned = try #require(TodayAccountCards(in: station.inputs).checkIn)
        #expect(unsigned.days.allSatisfy { $0.reward?.icon?.host == "act-webstatic.hoyoverse.com" })
        #expect(unsigned.days.map(\.isSigned) == [true, true, true, false, false, false, false])

        await station.signCheckIn()
        let signed = try #require(TodayAccountCards(in: station.inputs).checkIn)
        #expect(signed.signedToday)
        #expect(CheckInControl(window: signed, action: .idle, selection: nil) == .received)
        #expect(signed.days.map(\.isSigned) == [true, true, true, true, false, false, false])
    }

    @Test func broadcastBatteryMapsThreeInGameBulbsAndCheckInShowsMonthlyCount() async throws {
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
        #expect(ritual.count == "3 days")
        #expect(ritual.month == "December")
    }
}
