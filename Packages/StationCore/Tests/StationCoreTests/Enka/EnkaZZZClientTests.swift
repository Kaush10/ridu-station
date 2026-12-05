import Foundation
import Testing
@testable import StationCore

struct EnkaZZZClientTests {
    @Test func requestsTheShowcaseWithAGenericUserAgentAndNoCredentials() async throws {
        let server = try EnkaFixtures.server(serving: "showcase-oracle.json")
        let client = EnkaZZZClient(session: server.session, tables: .bundled, now: { EnkaTestClock.start })
        _ = try await client.showcase(uid: EnkaFixtures.uid)
        let request = try #require(server.requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://enka.network/api/zzz/uid/1000000042")
        #expect(request.header("User-Agent") == "StationPublic/1.0")
        #expect(request.header("Cookie") == nil)
    }

    @Test func readsThePlayerSummary() async throws {
        let showcase = try await EnkaFixtures.showcase("showcase-oracle.json")
        #expect(showcase.player == EnkaShowcase.Player(uid: EnkaFixtures.uid, nickname: "Proxy", interKnotLevel: 60,
                                                       signature: "Fixture showcase", profilePictureID: 3200001,
                                                       namecardID: 3130001, mainCharacterID: 2021))
        #expect(showcase.refreshesAt == EnkaTestClock.start.addingTimeInterval(60))
    }

    @Test func mapsMiyabiWithEngineSkillsAndExactRolls() async throws {
        let showcase = try await EnkaFixtures.showcase("showcase-oracle.json")
        let miyabi = try #require(showcase.builds.first { $0.agentID == AgentID(1091) })
        #expect(miyabi.source == .enka)
        #expect(miyabi.level == 60)
        #expect(miyabi.mindscape == 0)
        #expect(miyabi.engine == EquippedEngine(id: 14109, rarity: .s, level: 60, modification: 5, refinement: 1))
        #expect(miyabi.skills == [.basic: 12, .special: 10, .dodge: 8, .chain: 12, .core: 7, .assist: 8])
        #expect(miyabi.disc(in: .one) == DriveDisc(
            slot: .one, setID: 31000, rarity: .s, level: 15, main: StatAmount(.flatHP, 2200),
            subs: [DiscSubstat(StatAmount(.critRate, 7.2), rolls: .exact(3)),
                   DiscSubstat(StatAmount(.anomalyProficiency, 9), rolls: .exact(1)),
                   DiscSubstat(StatAmount(.defPercent, 9.6), rolls: .exact(2)),
                   DiscSubstat(StatAmount(.atkPercent, 6), rolls: .exact(2))]))
        #expect(miyabi.disc(in: .four)?.main == StatAmount(.critDMG, 48))
        #expect(miyabi.disc(in: .six)?.main == StatAmount(.anomalyMasteryPercent, 30))
    }

    @Test func servesTheCachedShowcaseUntilTheTTLRunsOut() async throws {
        let server = try EnkaFixtures.server(serving: "showcase-oracle.json")
        let clock = EnkaTestClock()
        let client = EnkaZZZClient(session: server.session, tables: .bundled, now: { clock.now })
        let first = try await client.showcase(uid: EnkaFixtures.uid)
        clock.advance(seconds: 59)
        let second = try await client.showcase(uid: EnkaFixtures.uid)
        #expect(second == first)
        #expect(server.requests.count == 1)
        clock.advance(seconds: 1)
        let third = try await client.showcase(uid: EnkaFixtures.uid)
        #expect(server.requests.count == 2)
        #expect(third.refreshesAt == EnkaTestClock.start.addingTimeInterval(120))
    }

    @Test(arguments: [
        (400, EnkaError.invalidUID), (404, .playerNotFound), (424, .unavailable), (429, .rateLimited),
        (500, .serverError(status: 500)), (503, .serverError(status: 503)), (418, .unexpectedStatus(418)),
    ])
    func mapsEnkaStatuses(status: Int, expected: EnkaError) async {
        let server = StubServer { _ in .json(#"{"detail":"nope"}"#, status: status) }
        let client = EnkaZZZClient(session: server.session, tables: .bundled, now: { EnkaTestClock.start })
        await #expect(throws: expected) { try await client.showcase(uid: EnkaFixtures.uid) }
    }

    @Test(arguments: [
        (URLError.Code.notConnectedToInternet, EnkaError.offline), (.timedOut, .offline),
        (.secureConnectionFailed, .network(.secureConnectionFailed)),
    ])
    func mapsTransportFailures(code: URLError.Code, expected: EnkaError) async {
        let server = StubServer { _ in .failure(code) }
        let client = EnkaZZZClient(session: server.session, tables: .bundled, now: { EnkaTestClock.start })
        await #expect(throws: expected) { try await client.showcase(uid: EnkaFixtures.uid) }
    }

    @Test func rejectsAResponseThatIsNotAShowcase() async {
        let server = StubServer { _ in .json("<html>Enka is updating</html>") }
        let client = EnkaZZZClient(session: server.session, tables: .bundled, now: { EnkaTestClock.start })
        await #expect(throws: EnkaError.malformedResponse) { try await client.showcase(uid: EnkaFixtures.uid) }
    }

    @Test func benBiggerGainsEightyPercentOfHisDEFAsATKAtCoreF() async throws {
        let showcase = try await EnkaFixtures.showcase("showcase-constructed.json")
        let ben = try #require(showcase.builds.first { $0.agentID == AgentID(1121) })
        #expect(ben.stats == [
            .hp: 8577, .atk: 2629, .def: 1690, .impact: 95, .critRate: 7.4, .critDMG: 50, .penRatio: 0, .pen: 0,
            .energyRegen: 1.56, .anomalyProficiency: 90, .anomalyMastery: 86, .fireDMG: 0,
        ])
        #expect(ben.disc(in: .six)?.main == StatAmount(.defPercent, 48))
    }

    @Test func ruptureSheerForceFloorsEachPartSeparately() async throws {
        let showcase = try await EnkaFixtures.showcase("showcase-constructed.json")
        let yixuan = try #require(showcase.builds.first { $0.agentID == AgentID(1371) })
        #expect(yixuan.stats == [
            .hp: 673, .atk: 126, .def: 35, .impact: 93, .critRate: 5, .critDMG: 50, .penRatio: 0, .pen: 0,
            .anomalyProficiency: 90, .anomalyMastery: 92, .etherDMG: 0, .sheerForce: 104,
        ])
        #expect(yixuan.engine == nil)
        #expect(yixuan.discs.isEmpty)
    }

    @Test func mindscapeFiveRaisesEverySkillButCoreByFour() async throws {
        let showcase = try await EnkaFixtures.showcase("showcase-constructed.json")
        let yixuan = try #require(showcase.builds.first { $0.agentID == AgentID(1371) })
        #expect(yixuan.mindscape == 5)
        #expect(yixuan.skills == [.basic: 5, .special: 5, .dodge: 5, .chain: 5, .core: 1, .assist: 5])
    }

    @Test func listsAgentsTheTablesDoNotKnowInsteadOfGuessing() async throws {
        let showcase = try await EnkaFixtures.showcase("showcase-constructed.json")
        #expect(showcase.builds.map(\.agentID) == [AgentID(1121), AgentID(1371)])
        #expect(showcase.unresolvedAgents == [AgentID(9999)])
        #expect(showcase.player.profilePictureID == nil)
        #expect(showcase.player.signature == "")
    }
}
