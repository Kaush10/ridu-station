import Foundation
import StationCore
import StationDesignKit
import Testing
@testable import StationPublicUI

struct TodayBroadcastDeckTests {
    @Test func fullDeckUsesTheVersionTheFeaturedEventAndBothLimitedPortraits() async throws {
        var inputs = try await openScene(.today).inputs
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

struct TodayAccountCardTests {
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

    @Test func ritualReplacesAnExpiredPassAndRequiresLinkedCheckInData() throws {
        let expires = america(12, 4, 9, 0)
        var inputs = try passInputs(readAt: america(12, 3, 7, 0), expiresAt: expires, claimed: true)
        inputs.checkIn = CheckIn(signedToday: false, totalDays: 3, rewards: [])

        #expect(try ticket(in: inputs).daysLeft == 1)
        inputs.now = expires.addingTimeInterval(-1)
        #expect(TodayAccountCard(in: inputs) == nil)

        inputs.now = expires
        guard case .checkIn(let ritual) = TodayAccountCard(in: inputs) else {
            Issue.record("Expected the ritual after expiration")
            return
        }
        #expect(ritual.days.map(\.id) == [1, 2, 3, 4, 5, 6, 7])
        inputs.account = .uidOnly(fixtureRole)
        #expect(TodayAccountCard(in: inputs) == nil)
        inputs.account = .hoyolab(fixtureRole, fixtureAccount)
        inputs.checkIn = nil
        #expect(TodayAccountCard(in: inputs) == nil)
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
        let card = TodayAccountCard(in: inputs)
        let ticket: TodayPassTicket? = if case .pass(let ticket) = card { ticket } else { nil }
        return try #require(ticket)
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
        guard case .checkIn(let unsigned) = TodayAccountCard(in: station.inputs) else {
            Issue.record("Expected the check-in ritual for the no-pass fixture")
            return
        }
        #expect(unsigned.days.map(\.isSigned) == [true, true, true, false, false, false, false])

        await station.signCheckIn()
        guard case .checkIn(let signed) = TodayAccountCard(in: station.inputs) else {
            Issue.record("Expected the check-in ritual after signing")
            return
        }
        #expect(signed.signedToday)
        #expect(signed.days.map(\.isSigned) == [true, true, true, true, false, false, false])
    }
}
