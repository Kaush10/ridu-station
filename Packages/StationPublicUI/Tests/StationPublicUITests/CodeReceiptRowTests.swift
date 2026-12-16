import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct CodeReceiptRowTests {
    private let now = Date(timeIntervalSince1970: 1_796_395_260)

    private func freshRun() async throws -> EventsCeremony {
        let station = try await openScene(.eventsCodesSealed)
        let run = EventsCeremony.begin(codes: EventsBoard(station.inputs).codes.waiting, version: nil)
        try #require(run.tickets.count == 3)
        try #require(run.tickets.allSatisfy { !$0.rewards.isEmpty })
        return run
    }

    @Test func aRowNamesItsRewardsOnlyOnceTheCodeIsAccepted() async throws {
        var run = try await freshRun()
        run.startSending(index: 0)
        var receipt = CodeReceipt(run)
        #expect(run.tickets.map(receipt.state) == [.sending, .waiting, .waiting])
        #expect(run.tickets.map(receipt.detail)
            == ["Waiting for HoYoLAB’s answer", "Waiting its turn", "Waiting its turn"])

        run.recordAnswer(index: 0, phase: .redeemed, at: now)
        run.beginCooldown(nextIndex: 1, duration: 5.5)
        receipt = CodeReceipt(run)
        #expect(run.tickets.map(receipt.state) == [.accepted, .next, .waiting])
        #expect(run.tickets.map(receipt.detail)
            == ["100 Polychromes · 2 Senior Investigator Logs", "Sends next", "Waiting its turn"])

        run.recordAnswer(index: 1, phase: .invalid, at: now)
        run.recordAnswer(index: 2, phase: .alreadyRedeemed, at: now)
        run.finish(at: now)
        receipt = CodeReceipt(run)
        #expect(run.tickets.map(receipt.state) == [.accepted, .rejected, .rejected])
        #expect(run.tickets.map(receipt.detail) == ["100 Polychromes · 2 Senior Investigator Logs",
                                                    "HoYoLAB doesn’t know this code", "HoYoLAB says this UID used it"])
    }

    @Test func aStoppedRunSeparatesTheCodeThatStoppedItFromTheOnesNeverSent() async throws {
        let stops: [(CodeRedemption.Phase, status: String, detail: String)] = [
            (.rateLimited(until: now), "On hold", "HoYoLAB asked for a moment"),
            (.captchaRequired, "Check required", "HoYoLAB wants a captcha first"),
            (.sessionExpired, "Sign in again", "Your HoYoLAB sign-in ended"),
            (.failed(.offline), "Offline", "HoYoLAB couldn’t be reached"),
            (.failed(.maintenance(endsAt: nil)), "Maintenance", "HoYoLAB is down for maintenance"),
            (.failed(.decodeError), "Unconfirmed", "No clear answer from HoYoLAB"),
        ]
        let fresh = try await freshRun()
        for stop in stops {
            var run = fresh
            run.recordAnswer(index: 0, phase: stop.0, at: now)
            run.finish(at: now)
            let receipt = CodeReceipt(run)
            #expect(run.tickets.map(receipt.state) == [.stopped, .unsent, .unsent])
            #expect(run.tickets.map(receipt.status) == [stop.status, "Not sent", "Not sent"])
            #expect(run.tickets.map(receipt.detail)
                == [stop.detail, "The run stopped before this code", "The run stopped before this code"])
        }
    }

    @Test func theCountdownIsSpokenAsASentence() async throws {
        var run = try await freshRun()
        run.beginCooldown(nextIndex: 0, duration: 5.5)
        run.updateCooldown(remaining: 2.2)
        #expect(CodeReceipt(run).status(run.tickets[0]) == "3s")
        #expect(run.tickets.map(CodeReceipt(run).spokenStatus) == ["Sends in 3 seconds", "Queued", "Queued"])
        run.updateCooldown(remaining: 0.4)
        #expect(CodeReceipt(run).spokenStatus(run.tickets[0]) == "Sends in 1 second")
    }
}
