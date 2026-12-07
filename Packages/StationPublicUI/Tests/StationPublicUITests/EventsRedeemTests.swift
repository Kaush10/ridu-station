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

    @Test func oneKeySendsEveryNewCodeInTurn() async throws {
        let sent = SentCodes()
        let station = try await Self.station { code in
            sent.append(code)
            return code == "FINALITY34" ? Self.retcode(0) : Self.retcode(-2017)
        }
        let codes = EventsBoard(station.inputs).codes
        #expect(codes.sendable.map(\.rawValue) == ["FINALITY34", "NEWERIDU34"])
        let queue = EventsRedeemQueue(spacing: .zero)

        await queue.redeem(codes.sendable, with: station)

        #expect(sent.codes == ["FINALITY34", "NEWERIDU34"])
        #expect(queue.isRunning == false)
        #expect(try Self.line("FINALITY34", in: station).mark == .redeemed("Now"))
        #expect(try Self.line("NEWERIDU34", in: station).mark == .used)
        let after = EventsBoard(station.inputs).codes
        #expect(after.waiting.isEmpty)
        #expect(after.sendable.isEmpty)
    }

    @Test(arguments: [true, false])
    func switchingProfileStopsTheBatch(ceremony: Bool) async throws {
        let sent = SentCodes()
        let station = try await Self.station { code in
            sent.append(code)
            return Self.retcode(0)
        }
        let other = GameRole(uid: GameUID(rawValue: "1000000043")!, region: .america, nickname: "Second", level: 60)
        await station.write { [fixtureAccount] in $0.profiles.upsert(other, linkedAccount: fixtureAccount) }
        let queue = EventsRedeemQueue(spacing: .milliseconds(300), sealPause: .zero, stepPause: .zero, payoffPause: .zero)
        let codes = EventsBoard(station.inputs).codes
        let batch = Task {
            if ceremony {
                await queue.runCeremony(codes: codes.waiting, version: nil, with: station)
            } else {
                await queue.redeem(codes.sendable, with: station)
            }
        }
        let deadline = ContinuousClock.now + .seconds(5)
        while queue.waiting.count != 1, ContinuousClock.now < deadline { await Task.yield() }
        try #require(queue.waiting.count == 1)
        await station.selectProfile(other.uid)
        await batch.value
        #expect(station.inputs.uid == other.uid)
        #expect(sent.codes == ["FINALITY34"])
        #expect(queue.waiting.isEmpty && !queue.isRunning)
    }

    @Test func aCooldownStopsTheRestOfTheBatch() async throws {
        let sent = SentCodes()
        let station = try await Self.station { code in
            sent.append(code)
            return Self.retcode(-2016)
        }
        let queue = EventsRedeemQueue(spacing: .zero)

        await queue.redeem(EventsBoard(station.inputs).codes.sendable, with: station)

        #expect(sent.codes == ["FINALITY34"])
        #expect(try Self.line("NEWERIDU34", in: station).mark == .new)
        #expect(EventsBoard(station.inputs).codes.sendable.map(\.rawValue) == ["NEWERIDU34"])
    }

    @Test func anUnlinkedAccountOnlyCopies() async throws {
        let station = try await openScene(.todayColdStart)
        let codes = EventsBoard(station.inputs).codes
        #expect(codes.canRedeem == false)
        #expect(codes.sendable.isEmpty)
        let queue = EventsRedeemQueue(spacing: .zero)

        await queue.redeem([CodeRedemption.Code(rawValue: "FINALITY34")!], with: station)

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
                                       newPolychromes: 200, checkedAt: guestCodes.checkedAt, uid: nil,
                                       region: guestCodes.region, canRedeem: false)
        #expect(EventsRedeemBay.guestCopy(for: single) == .init(title: "Copy code", payload: "FINALITY34"))

        let empty = EventsBoard.Codes(new: [], redeemed: [], expired: [], newPolychromes: 0,
                                      checkedAt: guestCodes.checkedAt, uid: nil, region: guestCodes.region,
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
    private let list = Mutex<[String]>([])

    func append(_ code: String) { list.withLock { $0.append(code) } }

    var codes: [String] { list.withLock { $0 } }
}
