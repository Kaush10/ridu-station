import Foundation
import StationCore
import Testing
@testable import StationDesignKit
@testable import StationPublicUI

struct TodayPassTests {
    /// GAR-26 and Q4: the last day keeps the pass and its tab until the pass expires, then the deck stays in battery.
    @Test func lastDayKeepsThePassUntilItExpires() throws {
        let expires = america(12, 4, 20, 0)
        var inputs = try todayPassInputs(readAt: america(12, 4, 9, 0), expiresAt: expires, claimed: true)

        let lastDay = try #require(TodayAccountCards(in: inputs).pass)
        #expect(lastDay.daysLeft == 0)
        #expect(lastDay.projection.isLastDay)
        #expect(lastDay.endsStamp == "FRI DEC 4")
        #expect(lastDay.toCome == "0")
        #expect(TodayAccountCards(in: inputs).mode(.pass) == .pass)

        inputs.now = expires.addingTimeInterval(-1)
        #expect(TodayAccountCards(in: inputs).pass?.daysLeft == 0)
        inputs.now = expires
        #expect(TodayAccountCards(in: inputs).pass == nil)
        #expect(TodayAccountCards(in: inputs).mode(.pass) == .battery)
    }

    /// GAR-26: today's 90 stays in "to come" until it is claimed. Q2: unclaimed shows the amber clock.
    @Test(arguments: [true, false]) func toComeAddsTodayBackWhileUnclaimed(claimed: Bool) throws {
        let inputs = try todayPassInputs(readAt: america(12, 4, 9, 41), expiresAt: america(12, 22, 20, 0), claimed: claimed)
        let pass = try #require(TodayAccountCards(in: inputs).pass)

        #expect(pass.daysLeft == 18)
        #expect(pass.daysLeftUnit == " DAYS LEFT")
        #expect(pass.endsStamp == "TUE DEC 22")
        #expect(pass.toCome == (claimed ? "1,620" : "1,710"))
        #expect(pass.toComeCaption == (claimed ? "to come · 18 × 90" : "to come · 19 × 90"))
        #expect(pass.showsWaitingClock == !claimed)
        #expect(pass.blockTrailing == "NOV 23 – DEC 22")
        #expect(pass.blockTotal == "2700")
        #expect(try todayLook(pass) == (claimed ? .todayClaimed : .todayWaiting))
    }

    /// Q3: a claim the app never read shows today as waiting, without the clock.
    @Test func unverifiedClaimShowsTodayWaitingWithoutTheClock() throws {
        let inputs = try todayPassInputs(readAt: america(12, 4, 9, 41), expiresAt: america(12, 22, 20, 0), claimed: nil)
        let pass = try #require(TodayAccountCards(in: inputs).pass)

        #expect(pass.projection.claimToday == .unverified)
        #expect(!pass.showsWaitingClock)
        #expect(try todayLook(pass) == .todayWaiting)
        #expect(pass.toCome == "1,710")
    }

    /// Yesterday's read says nothing about today once the 4:00 AM reset passes.
    @Test func aClaimDoesNotCarryPastTheDailyReset() throws {
        var inputs = try todayPassInputs(readAt: america(12, 4, 9, 41), expiresAt: america(12, 22, 20, 0), claimed: true)
        inputs.now = america(12, 5, 3, 59)
        #expect(try todayLook(try #require(TodayAccountCards(in: inputs).pass)) == .todayClaimed)

        inputs.now = america(12, 5, 4, 0)
        let next = try #require(TodayAccountCards(in: inputs).pass)
        #expect(next.projection.claimToday == .unverified)
        #expect(!next.showsWaitingClock)
        #expect(try todayLook(next) == .todayWaiting)
        let yesterday = try #require(next.projection.barStrip.first { $0.day == next.projection.today.adding(days: -1) })
        #expect(next.look(yesterday) == .claimed)
    }

    /// Q6: stacked passes keep the strip and calendar on the current block and count the queued days.
    @Test func stackedPassQueuesWholeBlocks() throws {
        let now = america(12, 4, 9, 41)
        let inputs = try todayPassInputs(readAt: now, expiresAt: now.addingTimeInterval(48 * 86_400), claimed: true)
        let pass = try #require(TodayAccountCards(in: inputs).pass)

        #expect(pass.projection.queuedDays == 30)
        #expect(pass.blockTrailing == "+30 DAYS QUEUED")
        #expect(pass.projection.barStrip.count == 30)
        #expect(pass.projection.barStrip.last?.day == pass.projection.lastBlockDay)
        #expect(pass.endsOn == pass.projection.lastBlockDay.adding(days: 30))
        #expect(pass.projection.calendarWeeks.allSatisfy { $0.count == 7 })
    }

    /// Q7: the hero reads TOTAL COLLECTED at rest and the first sign-in day after a tap.
    @Test func heroLabelSwapsToTheFirstSignInDay() async throws {
        let pass = try #require(TodayAccountCards(in: try await openScene(.today).inputs).pass)
        let first = try #require(pass.projection.firstObservedDay)

        #expect(pass.heroLabel(showsSince: false) == "TOTAL COLLECTED")
        #expect(pass.heroLabel(showsSince: true) == "SINCE \(TodayFormat.monthDay(of: first).uppercased())")
        #expect(pass.hero == TodayFormat.number(pass.projection.lifetimeCounts.claimed * 90))
        #expect(pass.worth == "\(pass.projection.totalCollectedPolychromes / 160) pulls")
    }

    @Test func noActivePassHidesTheTabAndHoldsBatteryMode() throws {
        let now = america(12, 4, 9, 0)
        var inputs = try todayPassInputs(readAt: now, expiresAt: nil, claimed: nil)
        #expect(TodayAccountCards(in: inputs).pass == nil)
        #expect(TodayAccountCards(in: inputs).mode(.pass) == .battery)

        inputs = try todayPassInputs(readAt: now, expiresAt: america(12, 22, 20, 0), claimed: true)
        #expect(TodayAccountCards(in: inputs).mode(.pass) == .pass)
        inputs.account = .uidOnly(fixtureRole)
        #expect(TodayAccountCards(in: inputs).pass == nil)
        #expect(TodayAccountCards(in: inputs).mode(.pass) == .battery)
    }

    /// The deck stands 496 in both modes; switching moves the tabs and the ticket between two rests.
    @Test func deckModesShareOneSlabAndSwapTheirTabs() {
        #expect(TodayDeckLayout.Boxes(.battery, channel: true, battery: true).slab == 496)
        #expect(TodayDeckLayout.Boxes(.pass, channel: true, battery: true).slab == 496)
        #expect(TodayDeckLayout.Boxes(.pass, channel: false, battery: false).slab == 496)
        #expect(TodayDeckLayout.Boxes(.battery, channel: false, battery: true).slab == 169)
        #expect(TodayDeckLayout.Boxes(.battery, channel: true, battery: false).slab == 339)

        #expect(TodayDeckLayout.stubOffset(at: .battery) == 0)
        #expect(TodayDeckLayout.batteryTabOffset(at: .battery) == -64)
        #expect(TodayDeckLayout.ticketY(at: .battery) == 346)
        #expect(TodayDeckLayout.stubOffset(at: .pass) == -64)
        #expect(TodayDeckLayout.batteryTabOffset(at: .pass) == 0)
        #expect(TodayDeckLayout.ticketY(at: .pass) == 0)
        #expect(TodayDeckLayout.boxDelay(toward: .pass) == 0.06)
        #expect(TodayDeckLayout.boxDelay(toward: .battery) == 0.08)
    }

    @Test func tabTugRubberBandsToEighteenAndArmsAtThirtySix() {
        #expect(TodayPassTug.offset(forPull: -20) == 0)
        #expect(TodayPassTug.offset(forPull: 0) == 0)
        let armed = TodayPassTug.offset(forPull: 36)
        #expect(armed > 9 && armed < 18)
        let far = TodayPassTug.offset(forPull: 10_000)
        #expect(far > 17.9 && far < 18)

        #expect(!TodayPassTug.isArmed(pull: 35.9))
        #expect(TodayPassTug.isArmed(pull: 36))
        #expect(TodayPassTug.ticketRise(fromTug: 12) == 358)

        #expect(TodayPassTug.acceptsPull(CGSize(width: 0, height: 20)))
        #expect(TodayPassTug.acceptsPull(CGSize(width: -8, height: 20)))
        #expect(!TodayPassTug.acceptsPull(CGSize(width: 0, height: -20)))
        #expect(!TodayPassTug.acceptsPull(CGSize(width: 12, height: 12)))
        #expect(!TodayPassTug.acceptsPull(CGSize(width: 20, height: 0)))
    }

    /// A pass that expires while the deck opens leaves it showing battery: the latch's completion settles there
    /// instead of holding the pass layout with no ticket or tab, with and without Reduce Motion.
    @Test(arguments: [false, true]) func aPassExpiringMidOpenSettlesTheDeckOnBattery(reduceMotion: Bool) {
        var deck = TodayDeckSwitch(at: .battery)
        let began = deck.begin()
        #expect(began)
        if reduceMotion {
            deck.place(at: .pass)
            deck.fadeContent(to: .pass)
        } else {
            deck.shootTicket(fromTug: 0)
            deck.morphBoxes(to: .pass)
            deck.fadeContent(to: .pass)
            deck.latchTab(for: .pass)
        }
        deck.finish(.pass, showing: .battery)

        #expect(deck.boxes == .battery)
        #expect(deck.content == .battery)
        #expect(!deck.switching)
        #expect(deck.stubOffset == 0)
        #expect(deck.batteryTabOffset == -64)
        #expect(deck.ticketY == 346)
        #expect(deck.ticketScale == 1)
        #expect(deck.ticketClips)
    }

    /// The tuck's latch can complete before its lift, as it did on a device's first switch out of pass mode. The late
    /// drop must not shrink the parked ticket, or the next open shows it at 96%.
    @Test func aLateTicketDropAfterTheTuckFinishedLeavesTheTicketFullSize() {
        var deck = TodayDeckSwitch(at: .pass)
        tuck(&deck)
        deck.finish(.battery, showing: .battery)
        deck.dropTicket(showing: .battery)
        #expect(deck.ticketY == 346)
        #expect(deck.ticketScale == 1)

        open(&deck)
        #expect(deck.ticketY == 0)
        #expect(deck.ticketScale == 1)
        #expect(!deck.ticketClips)
        #expect(deck.stubOffset == -64)
        #expect(deck.batteryTabOffset == 0)
    }

    /// A late drop that lands after the deck has started opening again leaves the rising ticket alone.
    @Test func aLateTicketDropDuringTheNextOpenIsIgnored() {
        var deck = TodayDeckSwitch(at: .pass)
        tuck(&deck)
        deck.finish(.battery, showing: .battery)
        let began = deck.begin()
        #expect(began)
        deck.shootTicket(fromTug: 0)
        deck.dropTicket(showing: .pass)
        #expect(deck.ticketY == 0)
        #expect(deck.ticketScale == 1)
    }

    /// In order, the tuck drops the ticket to 266 at 96%, then parks it full size under the stub.
    @Test func aTuckDropsTheTicketThenParksItFullSize() {
        var deck = TodayDeckSwitch(at: .pass)
        tuck(&deck)
        deck.dropTicket(showing: .battery)
        #expect(deck.ticketY == 266)
        #expect(deck.ticketScale == 0.96)

        deck.finish(.battery, showing: .battery)
        #expect(deck.ticketY == 346)
        #expect(deck.ticketScale == 1)
        #expect(deck.ticketClips)
        #expect(deck.stubOffset == 0)
        #expect(deck.batteryTabOffset == -64)
        #expect(!deck.switching)
    }

    /// Pass to battery as the deck runs it, short of the lift's and latch's completions.
    private func tuck(_ deck: inout TodayDeckSwitch) {
        let began = deck.begin()
        #expect(began)
        deck.clipTicket()
        deck.tuckBatteryTab()
        deck.liftTicket()
        deck.morphBoxes(to: .battery)
        deck.fadeContent(to: .battery)
        deck.latchTab(for: .battery)
    }

    /// Battery to pass as the deck runs it, through the latch's completion.
    private func open(_ deck: inout TodayDeckSwitch) {
        let began = deck.begin()
        #expect(began)
        deck.shootTicket(fromTug: 0)
        deck.morphBoxes(to: .pass)
        deck.fadeContent(to: .pass)
        deck.latchTab(for: .pass)
        deck.finish(.pass, showing: .pass)
    }

    private func todayLook(_ pass: TodayPass) throws -> TodayPass.Look {
        pass.look(try #require(pass.projection.barStrip.first { $0.day == pass.projection.today }))
    }
}

/// A linked account with one Today read. A nil `expiresAt` reads an inactive pass.
func todayPassInputs(readAt: Date, expiresAt: Date?, claimed: Bool?) throws -> PublicInputs {
    var inputs = PublicInputs(now: readAt, account: .hoyolab(fixtureRole, fixtureAccount))
    inputs.archive.profiles.upsert(fixtureRole, linkedAccount: fixtureAccount)
    try inputs.archive.recordToday(TodaySnapshot(
        uid: fixtureRole.uid, readAt: readAt,
        battery: .init(current: 240, max: 240, fullAt: readAt, provenance: .live(readAt: readAt)),
        engagement: .init(current: 400, max: 400), scratchCard: .scratched, videoStore: .running,
        interKnotPass: expiresAt.map { .active(expiresAt: $0) } ?? .inactive, riduWeekly: nil, lostVoidBounty: nil,
        memberCardClaimedToday: claimed))
    return inputs
}
