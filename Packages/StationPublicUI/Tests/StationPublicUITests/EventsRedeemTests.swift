import Foundation
import StationCore
import Synchronization
import Testing
@testable import StationPublicUI

struct EventsRedeemTests {
    nonisolated static let redeemHost = "public-operation-nap.hoyoverse.com"

    static func station(answering answer: @escaping @Sendable (String) -> FixtureReply?) async throws -> PublicStation {
        let base = try PublicFixture.services(for: .events)
        let scene = PublicFixture.router(PublicFixtureScene.events.setup.files)
        let router: @Sendable (URLRequest) -> FixtureReply? = { request in
            guard let url = request.url, url.host() == redeemHost else { return scene(request) }
            let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                .first { $0.name == "cdkey" }?.value ?? ""
            return answer(code)
        }
        let services = PublicServices(storeFolder: base.storeFolder, vault: base.vault,
                                      session: PublicFixtureProtocol.session(answering: router), now: base.now,
                                      eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI, catalogURL: base.catalogURL,
                                      fallbackRegion: base.fallbackRegion, loadGate: base.loadGate, saveGate: base.saveGate)
        let station = PublicStation(services: services)
        await station.start()
        return station
    }

    nonisolated static func retcode(_ retcode: Int) -> FixtureReply {
        .data(Data(#"{"retcode":\#(retcode),"message":"","data":null}"#.utf8))
    }

    static func line(_ code: String, in station: PublicStation) throws -> EventsCodeLine {
        let codes = EventsBoard(station.inputs).codes
        let row = try #require(codes.new.first { $0.code == code })
        return EventsCodeLine(row, now: station.inputs.now, format: EventsFormat(region: .america))
    }

    nonisolated struct Outcome: Sendable, CustomTestStringConvertible {
        let name: String
        let reply: FixtureReply
        let detail: String
        let mark: EventsCodeLine.Mark
        let feel: EventsCodeLine.Feel

        var testDescription: String { name }
    }

    nonisolated static let now = try! Date("2026-12-04T14:41:00Z", strategy: .iso8601)

    nonisolated static let outcomes = [
        Outcome(name: "redeemed", reply: retcode(0), detail: "200 Polychromes", mark: .redeemed("Now"), feel: .success),
        Outcome(name: "already redeemed", reply: retcode(-2017), detail: "HoYoLAB says this UID used it", mark: .used,
                feel: .warning),
        Outcome(name: "expired", reply: retcode(-2001), detail: "Ended Mon Dec 7", mark: .ended("Expired"), feel: .warning),
        Outcome(name: "invalid", reply: retcode(-2003), detail: "HoYoLAB doesn't know this code",
                mark: .note("Invalid", .muted), feel: .warning),
        Outcome(name: "ineligible", reply: retcode(-2011), detail: "This UID can't use it yet",
                mark: .note("Not eligible", .muted), feel: .warning),
        Outcome(name: "cooldown", reply: retcode(-2016), detail: "HoYoLAB asked for a moment",
                mark: .wait(until: now.addingTimeInterval(5)), feel: .warning),
        Outcome(name: "too many requests", reply: retcode(-110), detail: "HoYoLAB asked for a moment",
                mark: .wait(until: now.addingTimeInterval(60)), feel: .warning),
        Outcome(name: "captcha", reply: retcode(10035), detail: "HoYoLAB wants a captcha · try again",
                mark: .note("Captcha", .amber), feel: .error),
        Outcome(name: "signed out", reply: retcode(-100), detail: "Sign in to HoYoLAB again", mark: .note("Sign in", .amber),
                feel: .error),
        Outcome(name: "unreadable answer", reply: .data(Data("<html>".utf8)), detail: "Didn't go through · try again",
                mark: .note("Retry", .red), feel: .error),
    ]

    @Test(arguments: outcomes)
    func aTapShowsHoYoLABsAnswerOnTheCode(_ outcome: Outcome) async throws {
        let station = try await Self.station { _ in outcome.reply }
        #expect(try Self.line("FINALITY34", in: station).mark == .new)

        await station.redeem(CodeRedemption.Code(rawValue: "FINALITY34")!)

        let line = try Self.line("FINALITY34", in: station)
        #expect(line.detail == outcome.detail)
        #expect(line.mark == outcome.mark)
        #expect(line.feel == outcome.feel)
        #expect(line.needsAccount == (outcome.name == "signed out"))
    }

    @Test func refreshingTheSameProxyUnlocksTheExpiredCodeWithoutSendingIt() async throws {
        let sent = SentCodes()
        let station = try await Self.station { code in
            sent.append(code)
            return Self.retcode(-100)
        }
        let code = try #require(CodeRedemption.Code(rawValue: "FINALITY34"))
        let uid = station.inputs.uid
        await station.redeem(code)
        #expect(station.inputs.redemption(of: code).phase == .sessionExpired)
        #expect(station.mergeVerifyCookies("cookie_token_v2=renewed-fixture; account_mid_v2=fixture-mid"))
        #expect(station.inputs.uid == uid)
        #expect(station.inputs.redemption(of: code).phase == .ready)
        #expect(sent.codes == ["FINALITY34"])
    }

    @Test func signingInAgainKeepsTheAcceptedRewardAndRetriesOnlyTheExpiredCode() async throws {
        let sent = SentCodes()
        let station = try await Self.station { code in
            sent.append(code)
            return Self.retcode(sent.codes.count == 2 ? -100 : 0)
        }
        let queue = station.redeemQueue
        queue.spacing = .zero
        let codes = station.eventsBoard.codes.waiting
        let total = codes.flatMap(\.rewards).map(\.polychromes).reduce(0, +)
        let uid = station.inputs.uid
        let before = station.inputs.archive.plans.planner(of: uid).wallet?.polychromes ?? 0
        await queue.runCeremony(codes: codes, version: nil, with: station)
        let receipt = try #require(queue.ceremony)
        #expect(receipt.tickets.last?.outcome == .sessionExpired)
        try #require(station.mergeVerifyCookies("cookie_token_v2=renewed-fixture; account_mid_v2=fixture-mid"))
        #expect(queue.ceremony == receipt)
        let retry = CodeReceipt(receipt).remaining(in: station.eventsBoard.codes)
        await queue.runCeremony(codes: retry.sendableEntries, version: nil, with: station)
        #expect(sent.codes == ["FINALITY34", "NEWERIDU34", "NEWERIDU34"])
        await queue.addAfterglowToPlanner(with: station)
        await queue.addAfterglowToPlanner(with: station)
        #expect(station.inputs.archive.plans.planner(of: uid).wallet?.polychromes == before + total)
    }

    @Test(arguments: [1, 2])
    func renewalFinishesTheCurrentSendBeforeStoppingTheBatch(renewOn: Int) async throws {
        let sent = SentCodes()
        let station = try await Self.station { code in
            sent.append(code)
            return sent.codes.count == renewOn ? .late(0.5, Self.retcode(0)) : Self.retcode(0)
        }
        let queue = station.redeemQueue
        queue.spacing = .zero
        let codes = station.eventsBoard.codes.waiting
        let batch = Task { await queue.runCeremony(codes: codes, version: nil, with: station) }
        let deadline = ContinuousClock.now + .seconds(5)
        while sent.codes.count < renewOn, ContinuousClock.now < deadline { await Task.yield() }
        try #require(sent.codes.count == renewOn)
        try #require(station.mergeVerifyCookies("cookie_token_v2=renewed-fixture; account_mid_v2=fixture-mid"))
        #expect(queue.isRunning)
        await batch.value
        let receipt = try CodeReceipt(#require(queue.ceremony))
        #expect(receipt.finished)
        #expect(receipt.accepted == renewOn)
        #expect(receipt.interrupted == (renewOn < codes.count))
        #expect(receipt.credit?.totalPolychromes == codes.prefix(renewOn).flatMap(\.rewards).map(\.polychromes).reduce(0, +))
        #expect(sent.codes.count == renewOn)
        #expect(!queue.isRunning && queue.waiting.isEmpty)
    }

    @Test func renewingWithoutCreditDismissesTheExpiredSignInPrompt() async throws {
        let station = try await Self.station { _ in Self.retcode(-100) }
        let queue = station.redeemQueue
        await queue.runCeremony(codes: station.eventsBoard.codes.waiting, version: nil, with: station)
        #expect(TodayCodesCard(runOn: station)?.status == .signIn)
        try #require(station.mergeVerifyCookies("cookie_token_v2=renewed-fixture; account_mid_v2=fixture-mid"))
        #expect(TodayCodesCard(runOn: station) == nil)
        #expect(station.eventsBoard.codes.sendableEntries.count == 2)
    }

    @Test func oneKeySendsEveryNewCodeInTurn() async throws {
        let sent = SentCodes()
        let station = try await Self.station { code in
            sent.append(code)
            return code == "FINALITY34" ? Self.retcode(0) : Self.retcode(-2017)
        }
        let codes = EventsBoard(station.inputs).codes
        #expect(codes.sendableEntries.map(\.code) == ["FINALITY34", "NEWERIDU34"])
        let queue = station.redeemQueue
        queue.spacing = .zero

        await queue.runCeremony(codes: codes.waiting, version: nil, with: station)

        #expect(sent.codes == ["FINALITY34", "NEWERIDU34"])
        #expect(queue.isRunning == false)
        #expect(try Self.line("FINALITY34", in: station).mark == .redeemed("Now"))
        #expect(try Self.line("NEWERIDU34", in: station).mark == .used)
        let after = EventsBoard(station.inputs).codes
        #expect(after.waiting.isEmpty)
        #expect(after.sendableEntries.isEmpty)
    }

    @Test func switchingProfileStopsTheRunAndLeavesNothingBehind() async throws {
        let sent = SentCodes()
        let station = try await Self.station { code in
            sent.append(code)
            return Self.retcode(0)
        }
        let other = try await addSecondProfile(to: station)
        let queue = station.redeemQueue
        queue.spacing = .milliseconds(300)
        let codes = EventsBoard(station.inputs).codes
        let batch = Task { await queue.runCeremony(codes: codes.waiting, version: nil, with: station) }
        let deadline = ContinuousClock.now + .seconds(5)
        while queue.waiting.count != 1, ContinuousClock.now < deadline { await Task.yield() }
        try #require(queue.waiting.count == 1)
        await station.selectProfile(other)
        #expect(queue.ceremony == nil && queue.waiting.isEmpty && !queue.isRunning)
        await batch.value
        #expect(station.inputs.uid == other)
        #expect(sent.codes == ["FINALITY34"])
        #expect(queue.ceremony == nil)
        #expect(queue.payoffSuccessPulse == 0 && queue.payoffWarningPulse == 0)
    }

    @Test func switchingProfileDropsAFinishedReceiptBeforeItCanCreditTheNextPlanner() async throws {
        let station = try await Self.station { _ in Self.retcode(0) }
        let other = try await addSecondProfile(to: station)
        let queue = station.redeemQueue
        queue.spacing = .zero
        await queue.runCeremony(codes: EventsBoard(station.inputs).codes.waiting, version: nil, with: station)
        guard case .afterglow = queue.ceremony?.stage else {
            Issue.record("Expected a receipt for the first profile")
            return
        }

        await station.selectProfile(other)
        #expect(queue.ceremony == nil)
        await queue.addAfterglowToPlanner(with: station)

        #expect(station.inputs.uid == other)
        #expect(station.inputs.archive.plans.planner(of: other).wallet == nil)
    }

    @Test func aLateAnswerFromTheLastAccountLeavesTheNextRunAlone() async throws {
        let station = try await openScene(.events)
        let queue = station.redeemQueue
        let codes = EventsBoard(station.inputs).codes.waiting
        let first = Array(codes.prefix(1)), second = Array(codes.suffix(1))
        let (oldAnswer, answerOld) = AsyncStream<Void>.makeStream()
        let (newAnswer, answerNew) = AsyncStream<Void>.makeStream()
        let old = Task {
            await queue.runCeremony(codes: first, version: nil, now: station.now) { _ in
                for await _ in oldAnswer { break }
                return .redeemed
            }
        }
        await Task.yield()
        try #require(queue.isRunning)

        station.invalidateAccountWork(for: .none)
        #expect(!queue.isRunning && queue.ceremony == nil)
        let new = Task {
            await queue.runCeremony(codes: second, version: nil, now: station.now) { _ in
                for await _ in newAnswer { break }
                return .redeemed
            }
        }
        await Task.yield()
        let sending = try #require(queue.ceremony)

        answerOld.yield()
        await old.value
        #expect(queue.isRunning)
        #expect(queue.ceremony == sending)
        #expect(queue.waiting.map(\.rawValue) == second.map(\.code))
        #expect(queue.payoffSuccessPulse == 0)

        answerNew.yield()
        await new.value
        #expect(!queue.isRunning)
        #expect(queue.payoffSuccessPulse == 1)
    }

    @Test func aPlannerSaveFinishingAfterAnAccountChangeLeavesTheNextReceiptAlone() async throws {
        let station = try await openScene(.events)
        let queue = station.redeemQueue
        let codes = Array(EventsBoard(station.inputs).codes.waiting.prefix(1))
        await queue.runCeremony(codes: codes, version: nil, now: station.now) { _ in .redeemed }
        let save = Task { await queue.addAfterglowToPlanner(with: station) }
        await Task.yield()
        try #require(queue.isSavingReward)

        station.invalidateAccountWork(for: .none)
        #expect(!queue.isSavingReward && queue.ceremony == nil)
        await queue.runCeremony(codes: codes, version: nil, now: station.now) { _ in .redeemed }
        let receipt = try #require(queue.ceremony)
        await save.value

        #expect(queue.ceremony == receipt)
        #expect(queue.plannerFailurePulse == 0)
    }

    @Test func aSecondRunWaitsOutTheCooldownOfTheFirst() async throws {
        let sent = SentCodes()
        let station = try await Self.station { code in
            sent.append(code)
            return Self.retcode(0)
        }
        let queue = station.redeemQueue
        queue.spacing = .milliseconds(300)
        let codes = EventsBoard(station.inputs).codes.waiting

        await queue.runCeremony(codes: Array(codes.prefix(1)), version: nil, with: station)
        queue.clearCeremony()
        await queue.runCeremony(codes: Array(codes.suffix(1)), version: nil, with: station)

        try #require(sent.codes == ["FINALITY34", "NEWERIDU34"])
        #expect(sent.times[0].duration(to: sent.times[1]) >= .milliseconds(300))
    }

    @Test func aSingleCodeGoesStraightFromSendToReceipt() async throws {
        let queue = EventsRedeemQueue()
        let codes = Array(EventsBoard(try await openScene(.events).inputs).codes.waiting.prefix(1))

        let started = ContinuousClock.now
        await queue.runCeremony(codes: codes, version: nil, now: { Self.now }) { _ in .redeemed }

        #expect(started.duration(to: .now) < .seconds(1))
        #expect(queue.payoffSuccessPulse == 1)
    }

    @Test func aCooldownStopsTheRestOfTheBatch() async throws {
        let sent = SentCodes()
        let station = try await Self.station { code in
            sent.append(code)
            return Self.retcode(-2016)
        }
        let queue = station.redeemQueue
        queue.spacing = .zero

        await queue.runCeremony(codes: EventsBoard(station.inputs).codes.waiting, version: nil, with: station)

        #expect(sent.codes == ["FINALITY34"])
        #expect(try Self.line("NEWERIDU34", in: station).mark == .new)
        #expect(EventsBoard(station.inputs).codes.sendableEntries.map(\.code) == ["NEWERIDU34"])
    }

    nonisolated static let stops: [(CodeRedemption.Phase, String)] = [
        (.rateLimited(until: now.addingTimeInterval(60)), "On hold"),
        (.captchaRequired, "Check required"),
        (.sessionExpired, "Sign in again"),
        (.failed(.offline), "Offline"),
        (.failed(.maintenance(endsAt: nil)), "Maintenance"),
        (.failed(.httpError(502)), "Unconfirmed"),
    ]

    @Test(arguments: stops)
    func anInterruptionMidRunSendsNothingMoreAndCreditsOnlyWhatLanded(phase: CodeRedemption.Phase, status: String) async throws {
        let codes = EventsBoard(try await openScene(.eventsCodesSealed).inputs).codes.waiting
        try #require(codes.count == 3)
        let queue = EventsRedeemQueue(spacing: .zero)
        var sent: [String] = []

        await queue.runCeremony(codes: codes, version: nil, now: { Self.now }) { code in
            sent.append(code.rawValue)
            return sent.count == 1 ? .redeemed : phase
        }

        #expect(sent == codes.prefix(2).map(\.code))
        #expect(!queue.isRunning && queue.waiting.isEmpty)
        let receipt = try CodeReceipt(#require(queue.ceremony))
        #expect(receipt.model.tickets.map(receipt.status) == ["Redeemed", status, "Not sent"])
        #expect(receipt.credit?.totalPolychromes == codes[0].rewards.map(\.polychromes).reduce(0, +))
    }

    @Test func aCodeTheStationNeverSentReadsAsNotSentAndStaysReady() async throws {
        let sent = SentCodes()
        let station = try await Self.station { code in
            sent.append(code)
            return Self.retcode(0)
        }
        let queue = station.redeemQueue
        queue.spacing = .milliseconds(300)
        let codes = EventsBoard(station.inputs).codes.waiting
        let batch = Task { await queue.runCeremony(codes: codes, version: nil, with: station) }
        let deadline = ContinuousClock.now + .seconds(5)
        while queue.waiting.count != 1, ContinuousClock.now < deadline { await Task.yield() }
        try #require(queue.waiting.count == 1)

        // An account change that fails leaves the same account, and this receipt, in place.
        station.isChangingAccount = true
        await batch.value
        station.isChangingAccount = false

        #expect(sent.codes == ["FINALITY34"])
        let receipt = try CodeReceipt(#require(queue.ceremony))
        #expect(receipt.model.tickets.map(receipt.status) == ["Redeemed", "Not sent"])
        #expect(receipt.credit?.totalPolychromes == 200)
        #expect(EventsBoard(station.inputs).codes.sendableEntries.map(\.code) == ["NEWERIDU34"])
    }

    @Test func aRateLimitHoldsADifferentCodeUntilItEnds() async throws {
        let sent = SentCodes()
        let station = try await Self.station { code in
            sent.append(code)
            return Self.retcode(-110)
        }
        let queue = station.redeemQueue
        queue.spacing = .zero
        let codes = EventsBoard(station.inputs).codes.waiting
        await queue.runCeremony(codes: Array(codes.prefix(1)), version: nil, with: station)
        queue.clearCeremony()

        let next = Task { await queue.runCeremony(codes: Array(codes.suffix(1)), version: nil, with: station) }
        let deadline = ContinuousClock.now + .seconds(5)
        var wait: Int?
        while wait == nil, sent.codes.count == 1, ContinuousClock.now < deadline {
            await Task.yield()
            wait = queue.ceremony.flatMap { CodeReceipt($0).seconds }
        }

        #expect(sent.codes == ["FINALITY34"])
        #expect(try #require(wait) > 50)
        next.cancel()
        await next.value
        #expect(sent.codes == ["FINALITY34"])
        #expect(!queue.isRunning && queue.ceremony == nil)
    }

    @Test func renewingTheSessionCannotResendAnInFlightOrSettledCode() async throws {
        let sent = SentCodes()
        let station = try await Self.station { code in
            sent.append(code)
            return .late(0.6, Self.retcode(0))
        }
        let code = try #require(CodeRedemption.Code(rawValue: "FINALITY34"))
        let first = Task { await station.redeem(code) }
        let deadline = ContinuousClock.now + .seconds(5)
        while sent.codes.isEmpty, ContinuousClock.now < deadline { await Task.yield() }
        try #require(sent.codes == ["FINALITY34"])
        try #require(station.mergeVerifyCookies("cookie_token_v2=renewed-fixture; account_mid_v2=fixture-mid"))
        await station.redeem(code)
        await first.value
        let uid = try #require(station.inputs.uid)
        #expect(station.inputs.archive.claims.settledCodes(of: uid).contains(code))
        await station.redeem(code)
        #expect(sent.codes == ["FINALITY34"])
    }

    @Test func aRunWaitsOutAnAnswerTheLastAccountLeftInFlight() async throws {
        let sent = SentCodes()
        let station = try await Self.station { code in
            sent.append(code)
            return code == "FINALITY34" ? .late(0.6, Self.retcode(0)) : Self.retcode(0)
        }
        let queue = station.redeemQueue
        queue.spacing = .milliseconds(700)
        let codes = EventsBoard(station.inputs).codes.waiting
        let old = Task { await queue.runCeremony(codes: Array(codes.prefix(1)), version: nil, with: station) }
        let deadline = ContinuousClock.now + .seconds(5)
        while sent.codes.isEmpty, ContinuousClock.now < deadline { await Task.yield() }
        try #require(sent.codes == ["FINALITY34"])

        station.invalidateAccountWork(for: .none)
        await queue.runCeremony(codes: Array(codes.suffix(1)), version: nil, with: station)
        await old.value

        try #require(sent.codes == ["FINALITY34", "NEWERIDU34"])
        #expect(sent.times[0].duration(to: sent.times[1]) >= .milliseconds(1_250))
        #expect(queue.payoffSuccessPulse == 1)
    }

    @Test func anUnlinkedAccountOnlyCopies() async throws {
        let station = try await openScene(.todayColdStart)
        let codes = EventsBoard(station.inputs).codes
        #expect(codes.canRedeem == false)
        #expect(codes.sendableEntries.isEmpty)

        await station.redeem(CodeRedemption.Code(rawValue: "FINALITY34")!)

        let line = try Self.line("FINALITY34", in: station)
        #expect(line.mark == .new)
        #expect(line.isIdle)
        #expect(line.detail == "200 Polychromes · ends Mon Dec 7")
    }

    @Test func guestCopyBayOffersDirectCopyForOneOrManyCodes() async throws {
        let guestCodes = EventsBoard(try await openScene(.todayColdStart).inputs).codes
        #expect(EventsRedeemBay.guestCopy(for: guestCodes)
            == .init(title: "Copy all 2 codes", payload: "FINALITY34\nNEWERIDU34"))

        let single = EventsBoard.Codes(new: Array(guestCodes.new.prefix(1)), redeemed: [], expired: [],
                                       newPolychromes: 200, uid: nil,
                                       region: guestCodes.region, canRedeem: false)
        #expect(EventsRedeemBay.guestCopy(for: single) == .init(title: "Copy code", payload: "FINALITY34"))

        let empty = EventsBoard.Codes(new: [], redeemed: [], expired: [], newPolychromes: 0,
                                      uid: nil, region: guestCodes.region,
                                      canRedeem: false)
        #expect(EventsRedeemBay.guestCopy(for: empty) == nil)

        let linkedCodes = EventsBoard(try await openScene(.events).inputs).codes
        #expect(EventsRedeemBay.guestCopy(for: linkedCodes) == nil)
    }

    @Test func offlineAndMaintenanceReadAsTheirCause() {
        let tapped = CodeRedemption(accountLinked: true).on(.youTapRedeem)
        let format = EventsFormat(region: .america)
        func detail(_ error: HoYoLABError) -> String {
            let code = EventsBoard.Code(code: "FINALITY34", rewards: [], expires: nil,
                                        status: .new(tapped.on(.serverAnswered(.failed(error)))))
            return EventsCodeLine(code, now: Self.now, format: format).detail
        }

        #expect(detail(.offline) == "No connection · try again")
        #expect(detail(.maintenance(endsAt: nil)) == "HoYoLAB is down for maintenance")
        #expect(detail(.httpError(502)) == "Didn't go through · try again")
    }

    @Test func aQueuedCodeShowsAsWorkingUntilItsTurn() {
        let format = EventsFormat(region: .america)
        let code = EventsBoard.Code(code: "NEWERIDU34", rewards: [], expires: nil,
                                    status: .new(CodeRedemption(accountLinked: true)))

        #expect(EventsCodeLine(code, now: Self.now, format: format, queued: true).mark == .working)
        #expect(EventsCodeLine(code, now: Self.now, format: format, queued: true).isIdle == false)
        #expect(EventsCodeLine(code, now: Self.now, format: format).mark == .new)
    }
}

nonisolated final class SentCodes: Sendable {
    private let list = Mutex<[(code: String, at: ContinuousClock.Instant)]>([])

    func append(_ code: String) { list.withLock { $0.append((code, .now)) } }

    var codes: [String] { list.withLock { $0.map(\.code) } }
    var times: [ContinuousClock.Instant] { list.withLock { $0.map(\.at) } }
}
