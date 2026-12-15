import Foundation
import Observation
import StationCore
import Synchronization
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
        let lastSecond = try #require(TodayAccountCards(in: inputs).pass)
        #expect(lastSecond.daysLeft == 0)
        // The last day still pays out, so the pill reads LAST DAY rather than 0 DAYS LEFT.
        #expect(lastSecond.daysLeftLead + lastSecond.daysLeftUnit == "LAST DAY")
        #expect(lastSecond.daysLeftSpoken == "last day")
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

    @Test func tabTugRubberBandsPerTabAndArmsAtThirtySix() {
        #expect(TodayPassTug.offset(forPull: -20) == 0)
        #expect(TodayPassTug.offset(forPull: 0) == 0)
        #expect(TodayPassTug.offset(forPull: -20, battery: true) == 0)
        #expect(TodayPassTug.offset(forPull: 0, battery: true) == 0)

        let stubArmed = TodayPassTug.offset(forPull: 36)
        #expect(stubArmed > 5 && stubArmed < TodayPassTug.stubStretch)
        let stubFar = TodayPassTug.offset(forPull: 10_000)
        #expect(stubFar > 9.9 && stubFar < TodayPassTug.stubStretch)

        let batteryArmed = TodayPassTug.offset(forPull: 36, battery: true)
        #expect(batteryArmed > 1.5 && batteryArmed < TodayPassTug.batteryStretch)
        #expect(batteryArmed < stubArmed)
        let batteryFar = TodayPassTug.offset(forPull: 10_000, battery: true)
        #expect(batteryFar > 3.45 && batteryFar < TodayPassTug.batteryStretch)

        #expect(!TodayPassTug.isArmed(pull: 35.9))
        #expect(TodayPassTug.isArmed(pull: 36))
        #expect(TodayPassTug.ticketRise(fromTug: 12) == 358)

        #expect(TodayPassTug.acceptsPull(CGSize(width: 0, height: 20)))
        #expect(TodayPassTug.acceptsPull(CGSize(width: -8, height: 20)))
        #expect(!TodayPassTug.acceptsPull(CGSize(width: 0, height: -20)))
        #expect(!TodayPassTug.acceptsPull(CGSize(width: 12, height: 12)))
        #expect(!TodayPassTug.acceptsPull(CGSize(width: 20, height: 0)))
    }

    @Test(arguments: [TodayDeckSwitch.Mode.battery, .pass])
    func tugUpdatesOnlyTheMovingParts(shown: TodayDeckSwitch.Mode) {
        let deck = TodayDeckSwitch(at: shown)
        let redraw = Mutex(false)
        withObservationTracking {
            _ = deck.boxes
            _ = deck.content
            _ = deck.flight
            _ = deck.ticketScale
            _ = deck.ticketClips
            _ = shown == .battery ? deck.batteryTabOffset : deck.stubOffset
        } onChange: {
            redraw.withLock { $0 = true }
        }

        let movingTab: KeyPath<TodayDeckSwitch, CGFloat> = shown == .battery ? \.stubOffset : \.batteryTabOffset
        let tabUpdates = Mutex(0)
        for pull in 1...120 {
            withObservationTracking {
                _ = deck[keyPath: movingTab]
            } onChange: {
                tabUpdates.withLock { $0 += 1 }
            }
            let offset = TodayPassTug.offset(forPull: CGFloat(pull), battery: shown == .pass)
            deck.pullTab(offset, showing: shown)
            deck.holdTicket(underTug: offset, showing: shown)
            #expect(deck[keyPath: movingTab] == offset)
            #expect(deck.ticketY == (shown == .battery ? TodayPassTug.ticketRise(fromTug: offset) : 0))
        }
        #expect(tabUpdates.withLock { $0 } == 120)
        #expect(!redraw.withLock { $0 })
        _ = deck.begin(at: t0)
        #expect(redraw.withLock { $0 })
    }

    /// A pass that expires while the deck opens leaves it showing battery: the latch's completion settles there
    /// instead of holding the pass layout with no ticket or tab, with and without Reduce Motion.
    @Test(arguments: [false, true]) func aPassExpiringMidOpenSettlesTheDeckOnBattery(reduceMotion: Bool) throws {
        let deck = TodayDeckSwitch(at: .battery)
        let flight = try #require(deck.begin(at: t0))
        if reduceMotion {
            deck.place(at: .pass)
            deck.fadeContent(to: .pass)
        } else {
            deck.shootTicket(fromTug: 0)
            deck.morphBoxes(to: .pass)
            deck.fadeContent(to: .pass)
            deck.latchTab(for: .pass)
        }
        deck.finish(.pass, showing: .battery, flight: flight)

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
    @Test func aLateTicketDropAfterTheTuckFinishedLeavesTheTicketFullSize() throws {
        let deck = TodayDeckSwitch(at: .pass)
        let flight = try tuck(deck)
        deck.finish(.battery, showing: .battery, flight: flight)
        deck.dropTicket(showing: .battery, flight: flight)
        #expect(deck.ticketY == 346)
        #expect(deck.ticketScale == 1)

        try open(deck)
        #expect(deck.ticketY == 0)
        #expect(deck.ticketScale == 1)
        #expect(!deck.ticketClips)
        #expect(deck.stubOffset == -64)
        #expect(deck.batteryTabOffset == 0)
    }

    /// A late drop that lands after the deck has started opening again leaves the rising ticket alone.
    @Test func aLateTicketDropDuringTheNextOpenIsIgnored() throws {
        let deck = TodayDeckSwitch(at: .pass)
        let tuckFlight = try tuck(deck)
        deck.finish(.battery, showing: .battery, flight: tuckFlight)
        let openFlight = try #require(deck.begin(at: t0))
        deck.shootTicket(fromTug: 0)
        deck.dropTicket(showing: .pass, flight: tuckFlight)
        deck.dropTicket(showing: .pass, flight: openFlight)
        #expect(deck.ticketY == 0)
        #expect(deck.ticketScale == 1)
    }

    /// In order, the tuck drops the ticket to 266 at 96%, then parks it full size under the stub.
    @Test func aTuckDropsTheTicketThenParksItFullSize() throws {
        let deck = TodayDeckSwitch(at: .pass)
        let flight = try tuck(deck)
        deck.dropTicket(showing: .battery, flight: flight)
        #expect(deck.ticketY == 266)
        #expect(deck.ticketScale == 0.96)

        deck.finish(.battery, showing: .battery, flight: flight)
        #expect(deck.ticketY == 346)
        #expect(deck.ticketScale == 1)
        #expect(deck.ticketClips)
        #expect(deck.stubOffset == 0)
        #expect(deck.batteryTabOffset == -64)
        #expect(!deck.switching)
    }

    // MARK: Un-wedgeable switch (build 11: "sometimes there's no more pass mode")

    /// Rapid taps: a second tap inside the flight is ignored, then the next switch starts once the first finishes.
    @Test func rapidTapsRunOneSwitchAtATime() throws {
        let deck = TodayDeckSwitch(at: .battery)
        let first = try #require(deck.begin(at: t0))
        #expect(deck.begin(at: t0.addingTimeInterval(0.05)) == nil)
        #expect(deck.begin(at: t0.addingTimeInterval(0.4)) == nil)
        runOpen(deck)
        deck.finish(.pass, showing: .pass, flight: first)
        let second = try #require(deck.begin(at: t0.addingTimeInterval(0.7)))
        #expect(second != first)
    }

    /// A switch whose completion SwiftUI dropped (the view scrolled off mid-flight) no longer blocks the next one,
    /// and its late completion cannot end the new switch.
    @Test func aDroppedCompletionNeverLocksTheDeck() throws {
        let deck = TodayDeckSwitch(at: .battery)
        let lost = try #require(deck.begin(at: t0))
        deck.shootTicket(fromTug: 0)
        deck.morphBoxes(to: .pass)
        #expect(deck.inFlight(at: t0.addingTimeInterval(0.9)))
        #expect(!deck.inFlight(at: t0.addingTimeInterval(TodayDeckSwitch.maxFlight)))

        let next = try #require(deck.begin(at: t0.addingTimeInterval(1.5)))
        deck.finish(.pass, showing: .pass, flight: lost)
        #expect(deck.flight?.id == next)
        runTuck(deck)
        deck.finish(.battery, showing: .battery, flight: next)
        #expect(!deck.switching)
        #expect(deck.stubOffset == 0)
        #expect(deck.batteryTabOffset == -64)
    }

    /// Mid-flight interruption: the watchdog or a disappear rests the deck at the mode it shows, with that mode's tab
    /// hanging under it, and a completion that arrives afterwards changes nothing.
    @Test(arguments: [TodayDeckSwitch.Mode.battery, .pass])
    func settlingMidFlightAlwaysLeavesTheShownModesTabHanging(shown: TodayDeckSwitch.Mode) throws {
        for interruptAfter in 0...4 {
            let deck = TodayDeckSwitch(at: shown == .pass ? .battery : .pass)
            let flight = try #require(deck.begin(at: t0))
            let steps: [(TodayDeckSwitch) -> Void] = shown == .pass
                ? [{ $0.shootTicket(fromTug: 30) }, { $0.morphBoxes(to: .pass) }, { $0.fadeContent(to: .pass) },
                   { $0.latchTab(for: .pass) }]
                : [{ $0.clipTicket() }, { $0.tuckBatteryTab() }, { $0.liftTicket() }, { $0.morphBoxes(to: .battery) }]
            for step in steps.prefix(interruptAfter) { step(deck) }
            deck.rest(at: shown)
            deck.finish(shown == .pass ? .battery : .pass, showing: shown, flight: flight)
            deck.dropTicket(showing: shown, flight: flight)

            #expect(rests(deck, at: shown))
            #expect(shown == .battery ? deck.stubOffset == 0 : deck.batteryTabOffset == 0)
            #expect(deck.begin(at: t0.addingTimeInterval(0.01)) != nil)
        }
    }

    /// A hundred switches with random taps, dropped completions and interruptions always end with exactly one tab
    /// hanging and the deck able to switch again.
    @Test func randomTapsAndInterruptionsNeverLoseAMode() throws {
        var generator = SeededGenerator(seed: 11)
        let deck = TodayDeckSwitch(at: .battery)
        var shown = TodayDeckSwitch.Mode.battery
        var now = t0
        for _ in 0..<100 {
            now = now.addingTimeInterval(Double.random(in: 0.01...1.4, using: &generator))
            guard let flight = deck.begin(at: now) else { continue }
            shown = shown == .battery ? .pass : .battery
            shown == .pass ? runOpen(deck) : runTuck(deck)
            switch Int.random(in: 0..<3, using: &generator) {
            case 0: deck.finish(shown, showing: shown, flight: flight)
            case 1: deck.rest(at: shown)
            default: break  // the completion is lost
            }
            let settled = !deck.inFlight(at: now.addingTimeInterval(TodayDeckSwitch.maxFlight))
            #expect(settled)
        }
        deck.rest(at: shown)
        #expect(rests(deck, at: shown))
        #expect(deck.begin(at: now.addingTimeInterval(0.01)) != nil)
    }

    /// Every part where `mode` keeps it at rest, with no switch under way.
    private func rests(_ deck: TodayDeckSwitch, at mode: TodayDeckSwitch.Mode) -> Bool {
        let rest = TodayDeckSwitch(at: mode)
        return !deck.switching && deck.boxes == rest.boxes && deck.content == rest.content
            && deck.stubOffset == rest.stubOffset && deck.batteryTabOffset == rest.batteryTabOffset
            && deck.ticketY == rest.ticketY && deck.ticketScale == rest.ticketScale && deck.ticketClips == rest.ticketClips
    }

    /// wellWave timing from the handoff's wave.py: tiles start 80–240 ms on an arc that speeds up as it travels; bars
    /// sweep 0–160 ms left to right.
    @Test func wellWaveMatchesTheHandoffTiming() {
        #expect(TodayWellWave.tileDelay(row: 0, column: 0, rows: 5) == 0.08)
        #expect(abs(TodayWellWave.tileDelay(row: 4, column: 6, rows: 5) - 0.24) < 1e-9)
        let diagonal = (0..<5).map { TodayWellWave.tileDelay(row: $0, column: $0, rows: 5) }
        #expect(diagonal == diagonal.sorted())
        let steps = zip(diagonal.dropFirst(), diagonal).map { $0 - $1 }
        #expect(steps.first! > steps.last!, "the front speeds up: later steps take less time")
        #expect(TodayWellWave.barDelay(index: 0, of: 30) == 0)
        #expect(abs(TodayWellWave.barDelay(index: 29, of: 30) - 0.16) < 1e-9)
    }

    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func runOpen(_ deck: TodayDeckSwitch) {
        deck.shootTicket(fromTug: 0)
        deck.morphBoxes(to: .pass)
        deck.fadeContent(to: .pass)
        deck.latchTab(for: .pass)
    }

    private func runTuck(_ deck: TodayDeckSwitch) {
        deck.clipTicket()
        deck.tuckBatteryTab()
        deck.liftTicket()
        deck.morphBoxes(to: .battery)
        deck.fadeContent(to: .battery)
        deck.latchTab(for: .battery)
    }

    /// Pass to battery as the deck runs it, short of the lift's and latch's completions.
    @discardableResult
    private func tuck(_ deck: TodayDeckSwitch) throws -> Int {
        let flight = try #require(deck.begin(at: t0))
        deck.clipTicket()
        deck.tuckBatteryTab()
        deck.liftTicket()
        deck.morphBoxes(to: .battery)
        deck.fadeContent(to: .battery)
        deck.latchTab(for: .battery)
        return flight
    }

    /// Battery to pass as the deck runs it, through the latch's completion.
    private func open(_ deck: TodayDeckSwitch) throws {
        let flight = try #require(deck.begin(at: t0.addingTimeInterval(5)))
        runOpen(deck)
        deck.finish(.pass, showing: .pass, flight: flight)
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

/// SplitMix64, so the random switch sequence is the same on every run.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
