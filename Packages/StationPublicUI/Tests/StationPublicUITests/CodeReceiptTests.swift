import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct CodeReceiptTests {
    @Test func mixedRunCreditsOnlyConfirmedRewardsAndKeepsUnsentRowsVisible() async throws {
        let station = try await openScene(.eventsCodesSealed)
        let codes = EventsBoard(station.inputs).codes
        let now = station.inputs.now
        var run = EventsCeremony.begin(codes: codes.waiting, version: nil)
        try #require(run.tickets.count == 3)
        run.recordAnswer(index: 0, phase: .redeemed, at: now)
        run.beginCooldown(nextIndex: 1, duration: 5.5)
        run.updateCooldown(remaining: 2.2)
        let during = CodeReceipt(run)
        #expect(during.nextCode == run.tickets[1].code)
        #expect(during.seconds == 3)
        #expect(during.caption == "Redeemed so far")
        #expect(during.progressLabel == "Waiting to send 2 of 3")
        #expect(during.amount == 100)
        #expect(!during.finished)
        run.recordAnswer(index: 1, phase: .failed(.offline), at: now)
        run.finish(at: now)
        let receipt = CodeReceipt(run)
        #expect(receipt.finished && receipt.interrupted)
        #expect(receipt.amount == 100)
        #expect(receipt.caption == "1 of 3 redeemed")
        #expect(receipt.credit?.totalPolychromes == 100)
        #expect(run.tickets.map(receipt.status) == ["Redeemed", "Offline", "Not sent"])
        #expect(run.markAddedToPlanner() == 100)
        #expect(run.markAddedToPlanner() == nil)
    }

    @Test func waitingBeforeTheFirstRequestNeverImpliesMailOrAnAttempt() async throws {
        let station = try await openScene(.eventsCodesSealed)
        var run = EventsCeremony.begin(codes: station.eventsBoard.codes.waiting, version: nil)
        run.beginCooldown(nextIndex: 0, duration: 5.5)
        let waiting = CodeReceipt(run)
        #expect(waiting.progressLabel == "Waiting to send 1 of 3")
        #expect(waiting.amount == 0)
        #expect(!waiting.interrupted)
        run.finish(at: station.inputs.now)
        let stopped = CodeReceipt(run)
        #expect(stopped.interrupted)
        #expect(stopped.credit == nil)
        #expect(run.tickets.map(stopped.status) == ["Not sent", "Not sent", "Not sent"])
    }

    @Test func reviewIncludesOnlyTheOriginalUnfinishedSelection() async throws {
        let station = try await openScene(.eventsCodesSealed)
        let codes = station.eventsBoard.codes
        let selection = Array(codes.waiting.prefix(2))
        var run = EventsCeremony.begin(codes: selection, version: nil)
        run.recordAnswer(index: 0, phase: .redeemed, at: station.inputs.now)
        run.recordAnswer(index: 1, phase: .failed(.offline), at: station.inputs.now)
        run.finish(at: station.inputs.now)
        let remaining = CodeReceipt(run).remaining(in: codes)
        #expect(remaining.sendableEntries == [selection[1]])
        #expect(remaining.newPolychromes == 100)
    }

    @Test func aManualCodeHasNoAssumedValueAndHistoryRemembersAlreadyUsed() async throws {
        let station = try await EventsRedeemTests.station { _ in EventsRedeemTests.retcode(-2017) }
        let codes = EventsBoard(station.inputs).codes
        let manual = try #require(CodeRedemption.Code(rawValue: " mycode "))
        let entry = try #require(CodeEntrySheet.candidate(manual, in: codes, inputs: station.inputs))
        #expect(entry.code == "MYCODE")
        #expect(entry.rewards.isEmpty)
        let queue = EventsRedeemQueue(spacing: .zero)
        await queue.runCeremony(codes: [entry], version: nil, with: station)
        let receipt = try CodeReceipt(#require(queue.ceremony))
        #expect(receipt.credit == nil)
        #expect(receipt.accepted == 0)
        #expect(receipt.model.tickets.map(receipt.status) == ["Already used"])
        queue.clearCeremony()
        let history = CodeHistoryItem.history(codes, in: station.inputs)
        #expect(history.first(where: { $0.id == "MYCODE" })?.result == "Already used")
        #expect(CodeEntrySheet.candidate(manual, in: codes, inputs: station.inputs) == nil)
    }

    @Test func duplicateRowsAndASecondTapCannotCreditAStoredAnswer() async throws {
        let sent = SentCodes()
        let station = try await EventsRedeemTests.station { code in
            sent.append(code)
            return EventsRedeemTests.retcode(0)
        }
        let first = try #require(EventsBoard(station.inputs).codes.waiting.first)
        let queue = station.redeemQueue
        queue.spacing = .zero
        await queue.runCeremony(codes: [first, first], version: nil, with: station)
        let receipt = try CodeReceipt(#require(queue.ceremony))
        #expect(receipt.accepted == 1)
        #expect(receipt.amount == 200)
        queue.clearCeremony()
        await queue.runCeremony(codes: [first], version: nil, with: station)
        #expect(queue.ceremony == nil)
        #expect(sent.codes == [first.code])
    }

    @Test func manualEntryUsesKnownRewardsAndRejectsGuestAndExpiredCodes() async throws {
        let station = try await openScene(.events)
        let codes = EventsBoard(station.inputs).codes
        let known = try #require(CodeRedemption.Code(rawValue: "finality34"))
        let entry = try #require(CodeEntrySheet.candidate(known, in: codes, inputs: station.inputs))
        #expect(!entry.rewards.isEmpty)
        let expired = try #require(codes.expired.first)
        let ended = try #require(CodeRedemption.Code(rawValue: expired.code))
        #expect(CodeEntrySheet.candidate(ended, in: codes, inputs: station.inputs) == nil)
        let guest = try await openScene(.todayColdStart)
        #expect(CodeEntrySheet.candidate(known, in: EventsBoard(guest.inputs).codes, inputs: guest.inputs) == nil)
    }
}
