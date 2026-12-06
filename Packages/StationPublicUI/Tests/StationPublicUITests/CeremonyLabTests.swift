import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct CeremonyLabTests {
    @Test func debugAndSandboxCanOpenTheLab() throws {
        let sandbox = try #require(URL(string: "file:///app/StoreKit/sandboxReceipt"))
        let production = try #require(URL(string: "file:///app/StoreKit/receipt"))
        let lookalike = try #require(URL(string: "file:///app/StoreKit/sandboxReceipt.bak"))

        #expect(CeremonyLabAvailability.allows(debug: true, receiptURL: nil))
        #expect(CeremonyLabAvailability.allows(debug: false, receiptURL: sandbox))
        #expect(!CeremonyLabAvailability.allows(debug: false, receiptURL: production))
        #expect(!CeremonyLabAvailability.allows(debug: false, receiptURL: lookalike))
        #expect(!CeremonyLabAvailability.allows(debug: false, receiptURL: nil))
    }

    @Test(arguments: zip([false, true], [200, 100]))
    func redemptionReplayReachesAfterglowWithOnlyAcceptedRewards(alreadyUsed: Bool, total: Int) async throws {
        let queue = EventsRedeemQueue(spacing: .milliseconds(5), sealPause: .zero, stepPause: .zero, payoffPause: .zero)
        let replay = CeremonyLabRedeemReplay(now: america(12, 4, 9, 0), alreadyUsed: alreadyUsed)

        await replay.run(on: queue, reduceMotion: false)

        guard case .afterglow(let afterglow) = queue.ceremony?.stage else {
            Issue.record("Expected the replay to reach Afterglow")
            return
        }
        #expect(afterglow.totalPolychromes == total)
        #expect(afterglow.tickets.map(\.code) == (alreadyUsed ? ["LABSECOND"] : ["LABFIRST", "LABSECOND"]))
        #expect(queue.skippedPulse == (alreadyUsed ? 1 : 0))
    }

    @Test func endgameSampleGoesFromNewBestToNineStars() throws {
        let plan = CeremonyLabSamples.endgame(now: america(12, 4, 9, 0))
        let beat = try #require(plan.beats.first)

        #expect(plan.beats.count == 1)
        #expect(beat.kind == .newBest)
        #expect(beat.newScore == 38_640)
        #expect(plan.revealedCycleStars == 8)
        #expect(plan.includesCycleComplete)
        #expect(plan.finalBossStars == [3, 3, 3])
    }

    @Test func checkInSampleChangesTheSameTileFromUnsignedToSigned() {
        let inputs = CeremonyLabSamples.inputs(now: america(12, 4, 9, 0))
        let unsigned = CeremonyLabSamples.checkIn(in: inputs, signed: false)
        let signed = CeremonyLabSamples.checkIn(in: inputs, signed: true)

        #expect(unsigned.days.first(where: { $0.id == 4 })?.state == .today(signed: false))
        #expect(signed.days.first(where: { $0.id == 4 })?.state == .today(signed: true))
        #expect(signed.summary == "4 of 4 signed in December")
    }
}
