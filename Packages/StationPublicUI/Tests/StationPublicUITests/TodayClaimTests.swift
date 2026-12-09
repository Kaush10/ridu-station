import CoreGraphics
import Foundation
import Observation
import StationCore
import Testing
@testable import StationDesignKit
@testable import StationPublicUI

@MainActor
struct TodayClaimTests {
    /// The ceremony plays once per game day, only after the in-game claim, and remembers across launches.
    @Test func theCeremonyIsDueOncePerClaimedDay() throws {
        let defaults = try #require(UserDefaults(suiteName: "TodayClaimTests.\(UUID().uuidString)"))
        let claimed = try pass(claimed: true)
        let stage = TodayClaimStage(defaults: defaults)

        #expect(stage.isDue(claimed))
        #expect(!stage.isDue(try pass(claimed: false)))
        #expect(!stage.isDue(try pass(claimed: nil)))

        // No stage to draw on: the day is still spent, so it can't pop up later in the session.
        stage.begin(.fromNowhere, pass: claimed, art: nil, typography: SystemTypography(), reduceMotion: false, on: nil)
        #expect(!stage.holdsTicket)
        #expect(!stage.isDue(claimed))
        #expect(!TodayClaimStage(defaults: defaults).isDue(claimed))
    }

    @Test func deckReportsFramesOnlyForAPendingClaimWithAStage() throws {
        let defaults = try #require(UserDefaults(suiteName: "TodayClaimTests.\(UUID().uuidString)"))
        let claim = TodayClaimStage(defaults: defaults)
        let stage = PublicStage()
        let claimed = try pass(claimed: true)

        #expect(claim.frameReporter(for: nil, on: stage) == nil)
        #expect(claim.frameReporter(for: claimed, on: nil) == nil)
        #expect(claim.frameReporter(for: try pass(claimed: false), on: stage) == nil)
        let reporter = try #require(claim.frameReporter(for: claimed, on: stage))
        reporter.frames.stub = CGRect(x: 40, y: 480, width: 180, height: 80)
        reporter.frames.slot = CGRect(x: 25, y: 120, width: 320, height: 222)
        reporter.frames.slab = CGRect(x: 20, y: 110, width: 340, height: 420)

        claim.begin(.drawn, pass: claimed, art: nil, typography: SystemTypography(), reduceMotion: false, on: stage)
        #expect(claim.holdsTicket)
        #expect(claim.frameReporter(for: claimed, on: stage) == nil)
        claim.land()
        #expect(claim.landings == 1)
        #expect(claim.frameReporter(for: claimed, on: stage) == nil)
    }

    /// Ceremony Lab's replay switch plays the ceremony once per visit to pass mode, claimed or not, and arms again
    /// when the deck goes back to battery or Today closes.
    @Test func theReplaySwitchPlaysOncePerVisit() throws {
        let defaults = try #require(UserDefaults(suiteName: "TodayClaimTests.\(UUID().uuidString)"))
        defaults.set(true, forKey: TodayClaimStage.replayKey)
        let unclaimed = try pass(claimed: false)
        let stage = TodayClaimStage(defaults: defaults)

        #expect(stage.isDue(unclaimed))
        // A ceremony that can't start still spends the visit, and tells the deck, which hid its ticket for it.
        let redraw = Signal()
        withObservationTracking { _ = stage.isDue(unclaimed) } onChange: { redraw.fire() }
        stage.begin(.fromNowhere, pass: unclaimed, art: nil, typography: SystemTypography(), reduceMotion: false, on: nil)
        #expect(redraw.fired)
        #expect(!stage.isDue(unclaimed))
        stage.rearm()
        #expect(stage.isDue(unclaimed))
    }

    /// A drawn ticket's first frame sits exactly on the tab it replaces: same width, the body's foot on the art's
    /// clip line, the print where the tab prints it. It lands on the slot at the deck's own scale.
    @Test(arguments: [CGFloat(1), 1.1]) func theDrawnTicketStartsOnTheStubAndLandsOnTheSlot(fit: CGFloat) throws {
        let ticket = try pass(claimed: true).ticket
        let stub = CGRect(x: 20 + 12 * fit, y: 700, width: TodayDeckTab.width * fit, height: TodayDeckTab.height * fit)
        let slot = CGRect(x: 20 + 18 * fit, y: 180, width: TodayPassTicket.fitWidth * fit, height: 222 * fit)
        let frames = TodayClaimStage.Frames(slot: slot, stub: stub, slab: .null)
        let plan = TodayClaimPlan(frames: frames, ticket: ticket, screen: CGRect(x: 0, y: 0, width: 440, height: 956))

        let top = plan.stubCenter.y - plan.stubScale * TodayPassTicket.height / 2
        #expect(abs(plan.stubScale * TodayPassTicket.fitWidth - stub.width) < 1e-9)
        #expect(abs(top + plan.stubScale * plan.body.maxY - (stub.minY + fit * TodayPassStubTab.clipHeight)) < 1e-9)
        #expect(abs(top + plan.stubScale * plan.stubPrintY - (stub.minY + fit * TodayPassStubTab.printY)) < 1e-9)

        #expect(abs(plan.slotScale - fit) < 1e-9)
        #expect(abs(plan.slotCenter.x - slot.midX) < 1e-9)
        #expect(abs(plan.slotCenter.y - (slot.minY + TodayPassTicket.height * fit / 2)) < 1e-9)
        // The spotlight sits 40% down the screen and never runs closer than 24 pt to its sides.
        #expect(plan.focusCenter == CGPoint(x: 220, y: 956 * 0.4))
        #expect(plan.focusScale * TodayPassTicket.fitWidth <= 440 - 48 + 1e-9)
    }

    nonisolated private final class Signal: @unchecked Sendable {
        private(set) var fired = false
        func fire() { fired = true }
    }

    private func pass(claimed: Bool?) throws -> TodayPass {
        let inputs = try todayPassInputs(readAt: america(12, 4, 9, 41), expiresAt: america(12, 22, 20, 0), claimed: claimed)
        return try #require(TodayAccountCards(in: inputs).pass)
    }
}
