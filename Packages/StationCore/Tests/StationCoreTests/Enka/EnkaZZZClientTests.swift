import Foundation
import Synchronization
import Testing
@testable import StationCore

private final class EnkaBlockingGate: @unchecked Sendable {
    private let condition = NSCondition()
    private var opened = false

    func open() {
        condition.lock()
        opened = true
        condition.broadcast()
        condition.unlock()
    }

    func wait(timeoutSeconds: TimeInterval = 5) {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        condition.lock()
        while !opened {
            if !condition.wait(until: deadline) { break }
        }
        condition.unlock()
    }
}

private final class EnkaAsyncSignal: Sendable {
    private struct State: Sendable {
        var signaled = false
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    func signal() {
        let waiters = state.withLock { current -> [CheckedContinuation<Void, Never>] in
            current.signaled = true
            let pending = current.waiters
            current.waiters.removeAll()
            return pending
        }
        for waiter in waiters {
            waiter.resume()
        }
    }

    func wait() async {
        await withCheckedContinuation { continuation in
            let alreadySignaled = state.withLock { current -> Bool in
                if current.signaled { return true }
                current.waiters.append(continuation)
                return false
            }
            if alreadySignaled {
                continuation.resume()
            }
        }
    }
}

struct EnkaZZZClientTests {
    @Test func unresolvedAgentsKeepTheirShowcasePositions() throws {
        let data = Data("""
        {"PlayerInfo":{"SocialDetail":{"ProfileDetail":{"Nickname":"Proxy","Level":60}},
         "ShowcaseDetail":{"AvatarList":[{"Id":9999},{"Id":1091,"Level":60,"PromotionLevel":6},{"Id":9999}]}}}
        """.utf8)
        let read = try EnkaShowcase(response: data, uid: EnkaFixtures.uid, calculator: .init(tables: .bundled),
                                    fetchedAt: StoreFixtures.now)
        var roster = AgentRoster()
        roster.recordShowcase(read, readAt: StoreFixtures.now, now: StoreFixtures.now)
        #expect(roster.showcase?.agents == [AgentID(9999), AgentID(1091)])
    }

    @Test func anInFlightSuccessCannotCancelAnotherRequestsRetryAfter() async throws {
        let breaker = HostCircuitBreaker<EnkaError>()
        let data = try Fixture.data("Enka/showcase-oracle.json")
        let server = StubServer { _ in
            breaker.trip(host: "enka.network", failure: .rateLimited, baseCooldown: 60, retryAfter: 300,
                         at: EnkaTestClock.start)
            return .json(200, data)
        }
        let client = EnkaZZZClient(session: server.session, tables: .bundled, now: { EnkaTestClock.start },
                                   circuitBreaker: breaker)
        _ = try await client.showcase(uid: EnkaFixtures.uid)
        #expect(breaker.activeState(for: "enka.network", at: EnkaTestClock.start + 299)?.failure == .rateLimited)
    }

    @Test func duplicateShowcaseFieldsKeepTheFirstValueEvenWhenNull() throws {
        let data = Data("""
        {"ttl":null,"ttl":60,"PlayerInfo":{
          "SocialDetail":{"ProfileDetail":{"Nickname":"First","Nickname":"Second","Level":60}},
          "ShowcaseDetail":{"AvatarList":[{"Id":1091,"Id":1011,"Level":60,"PromotionLevel":6}]}
        }}
        """.utf8)
        let showcase = try EnkaShowcase(response: data, uid: EnkaFixtures.uid, calculator: .init(tables: .bundled),
                                        fetchedAt: StoreFixtures.now)
        #expect(showcase.refreshesAt == StoreFixtures.now)
        #expect(showcase.player.nickname == "First")
        #expect(showcase.builds.map(\.agentID) == [AgentID(1091)])
    }

    @Test func leadingByteOrderMarkInsideNicknameIsPartOfTheName() throws {
        let nickname = "\u{FEFF}Proxy"
        let data = Data("""
        {"PlayerInfo":{"SocialDetail":{"ProfileDetail":{"Nickname":"\(nickname)","Level":60}}}}
        """.utf8)
        let showcase = try EnkaShowcase(response: data, uid: EnkaFixtures.uid, calculator: .init(tables: .bundled),
                                        fetchedAt: StoreFixtures.now)
        #expect(showcase.player.nickname == nickname)
    }

    @Test func malformedShowcaseKeyCannotBeSkippedAsAnUnknownField() {
        let data = Data(#"{"PlayerInfo":{"SocialDetail":{"ProfileDetail":{"Nickname":"Proxy","Level":60}}},""#.utf8)
            + Data([0xFF]) + Data(#"":1}"#.utf8)
        #expect(throws: EnkaError.malformedResponse) {
            _ = try EnkaShowcase(response: data, uid: EnkaFixtures.uid, calculator: .init(tables: .bundled),
                                 fetchedAt: StoreFixtures.now)
        }
    }

    @Test func aResolvedAvatarSupersedesStubsAndIgnoresUnusableGear() throws {
        let data = Data("""
        {"PlayerInfo":{"SocialDetail":{"ProfileDetail":{"Nickname":"Proxy","Level":60}},
         "ShowcaseDetail":{"AvatarList":[{"Id":1121},{"Id":9999},
          {"Id":1121,"Level":60,"PromotionLevel":6,
           "Weapon":{"Id":13112,"Level":60,"BreakLevel":5,"UpgradeLevel":8},
           "EquippedList":[{"Slot":3,"Equipment":{"Id":31543,"Level":15,
            "MainPropertyList":[{"PropertyId":99999,"PropertyValue":1},{"PropertyId":13103,"PropertyValue":46}],
            "RandomPropertyList":[{"PropertyId":99999,"PropertyValue":1,"PropertyLevel":0},
                                  {"PropertyId":20103,"PropertyValue":240,"PropertyLevel":1}]}}]},
          {"Id":1121,"Level":1},{"Id":9999}]}}}
        """.utf8)
        let showcase = try EnkaShowcase(response: data, uid: EnkaFixtures.uid, calculator: .init(tables: .bundled),
                                        fetchedAt: EnkaTestClock.start)
        #expect(showcase.unresolvedAgents == [AgentID(9999)])
        #expect(showcase.builds.map(\.level) == [60])
        let build = try #require(showcase.builds.first)
        #expect(build.engine == nil)
        #expect(build.disc(in: .three)?.subs.map(\.amount) == [StatAmount(.critRate, 2.4)])
    }

    @Test func requestsTheShowcaseWithAGenericUserAgentAndNoCredentials() async throws {
        let server = try EnkaFixtures.server(serving: "showcase-oracle.json")
        let client = EnkaZZZClient(session: server.session, tables: .bundled, now: { EnkaTestClock.start })
        _ = try await client.showcase(uid: EnkaFixtures.uid)
        let request = try #require(server.requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://enka.network/api/zzz/uid/1000000042")
        #expect(request.header("User-Agent") == "StationPublic/1.0")
        #expect(request.header("Cache-Control") == "no-store")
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

    @Test func retriesTransient503AndTimeoutWithRetryAfterAndRecovers() async throws {
        let data = try Fixture.data("Enka/showcase-oracle.json")
        let attempts = Mutex(0)
        let sleeps = Mutex<[Duration]>([])
        let server = StubServer { _ in
            let current = attempts.withLock { count -> Int in
                count += 1
                return count
            }
            switch current {
            case 1: return .json(503, Data("{}".utf8), headers: ["Retry-After": "3"])
            case 2: return .failure(.timedOut)
            default: return .json(200, data)
            }
        }
        let policy = HTTPRetryPolicy(maxAttempts: 3, baseDelay: 0.5, maxDelay: 4.0, maxRetryAfter: 10.0, jitterFraction: 0)
        let client = EnkaZZZClient(
            session: server.session,
            tables: .bundled,
            now: { EnkaTestClock.start },
            retryPolicy: policy,
            sleep: { delay in sleeps.withLock { $0.append(delay) } },
            randomUnit: { 0.5 }
        )

        let showcase = try await client.showcase(uid: EnkaFixtures.uid)
        #expect(showcase.player.nickname == "Proxy")
        #expect(server.requests.count == 3)
        #expect(sleeps.withLock { $0 } == [.seconds(3), .seconds(1.0)])
    }

    @Test(arguments: [
        (400, EnkaError.invalidUID),
        (404, .playerNotFound),
        (424, .unavailable),
    ])
    func doesNotRetryNonRetryableEnkaStatuses(status: Int, expected: EnkaError) async {
        let sleeps = Mutex<[Duration]>([])
        let server = StubServer { _ in .json(status, Data("{}".utf8), headers: ["Retry-After": "1"]) }
        let client = EnkaZZZClient(
            session: server.session,
            tables: .bundled,
            now: { EnkaTestClock.start },
            retryPolicy: .default,
            sleep: { delay in sleeps.withLock { $0.append(delay) } },
            randomUnit: { 0.5 }
        )

        await #expect(throws: expected) {
            try await client.showcase(uid: EnkaFixtures.uid)
        }
        #expect(server.requests.count == 1)
        #expect(sleeps.withLock { $0 }.isEmpty)
    }

    @Test(arguments: [
        (424, EnkaError.unavailable, 120.0),
        (429, .rateLimited, 90.0),
        (503, .serverError(status: 503), 75.0),
    ])
    func maintenanceAndRateLimitActivatePerHostCircuitBreakerAcrossFreshClients(
        status: Int,
        expected: EnkaError,
        cooldownSeconds: TimeInterval
    ) async throws {
        let data = try Fixture.data("Enka/showcase-oracle.json")
        let clock = EnkaTestClock()
        let fail = Mutex(true)
        let server = StubServer { _ in
            if fail.withLock({ $0 }) {
                return .json(status, Data("{}".utf8), headers: status == 424 ? [:] : ["Retry-After": "\(Int(cooldownSeconds))"])
            }
            return .json(200, data)
        }

        func makeClient() -> EnkaZZZClient {
            EnkaZZZClient(session: server.session, tables: .bundled, now: { clock.now }, retryPolicy: .none)
        }

        await #expect(throws: expected) {
            try await makeClient().showcase(uid: EnkaFixtures.uid)
        }
        #expect(server.requests.count == 1)

        // Fresh client sharing the same URLSession is short-circuited during cooldown (zero network traffic).
        clock.advance(seconds: cooldownSeconds - 1)
        await #expect(throws: expected) {
            try await makeClient().showcase(uid: EnkaFixtures.uid)
        }
        #expect(server.requests.count == 1)

        // Once cooldown expires, requests resume and succeed.
        fail.withLock { $0 = false }
        clock.advance(seconds: 1)
        let recovered = try await makeClient().showcase(uid: EnkaFixtures.uid)
        #expect(recovered.player.nickname == "Proxy")
        #expect(server.requests.count == 2)
    }

    @Test func futureUnknownCharacterEngineDiscAndStatNeverFailShowcaseDecode() async throws {
        var json = try #require(
            try JSONSerialization.jsonObject(with: Fixture.data("Enka/showcase-oracle.json")) as? [String: Any]
        )
        var playerInfo = try #require(json["PlayerInfo"] as? [String: Any])
        var showcaseDetail = try #require(playerInfo["ShowcaseDetail"] as? [String: Any])
        var avatars = try #require(showcaseDetail["AvatarList"] as? [[String: Any]])

        // Mutate Miyabi (1091) to simulate future-patch gear & stat additions:
        var miyabi = try #require(avatars.first { ($0["Id"] as? Int) == 1091 })
        let secondKnown = try #require(avatars.first { ($0["Id"] as? Int) == 1371 })

        // 1. Unknown future W-Engine ID (14999)
        var weapon = try #require(miyabi["Weapon"] as? [String: Any])
        weapon["Id"] = 14999
        miyabi["Weapon"] = weapon

        // 2. Disc slot 1 has an unknown future substat property ID (99999)
        //    Disc slot 2 is an unknown future Disc ID (99999)
        //    Disc slot 3 has an unknown future main stat property ID (88888)
        //    Add an extra future slot 7
        var equipped = try #require(miyabi["EquippedList"] as? [[String: Any]])
        var slot1 = equipped[0]
        var slot1Equip = try #require(slot1["Equipment"] as? [String: Any])
        var slot1Subs = try #require(slot1Equip["RandomPropertyList"] as? [[String: Any]])
        slot1Subs[0] = ["PropertyId": 99999, "PropertyValue": 120, "PropertyLevel": 2]
        slot1Equip["RandomPropertyList"] = slot1Subs
        slot1["Equipment"] = slot1Equip
        equipped[0] = slot1

        var slot2 = equipped[1]
        var slot2Equip = try #require(slot2["Equipment"] as? [String: Any])
        slot2Equip["Id"] = 99999
        slot2["Equipment"] = slot2Equip
        equipped[1] = slot2

        var slot3 = equipped[2]
        var slot3Equip = try #require(slot3["Equipment"] as? [String: Any])
        slot3Equip["MainPropertyList"] = [["PropertyId": 88888, "PropertyValue": 500, "PropertyLevel": 1]]
        slot3["Equipment"] = slot3Equip
        equipped[2] = slot3

        equipped.append(["Slot": 7, "Equipment": ["Id": 99997, "Level": 15]])
        miyabi["EquippedList"] = equipped

        // 3. Unknown future skill index (99) and unknown extra JSON field
        var skills = try #require(miyabi["SkillLevelList"] as? [[String: Any]])
        skills.append(["Index": 99, "Level": 5])
        miyabi["SkillLevelList"] = skills
        miyabi["FuturePatchMetadata"] = ["version": "9.9"]

        // 4. Unknown future ZZZ character ID (19999) with unknown weapon schema
        let futureCharacter: [String: Any] = [
            "Id": 19999,
            "Level": 60,
            "PromotionLevel": 6,
            "TalentLevel": 0,
            "CoreSkillEnhancement": 6,
            "Weapon": ["unexpectedShape": true],
            "EquippedList": [],
        ]

        // 5. Completely unrecognizable future avatar entry (still carries Id) and one without Id
        let unrecognizableWithID: [String: Any] = ["Id": 29999, "Level": "future-rank"]
        let unrecognizableNoID: [String: Any] = ["FutureObject": true]

        avatars = [miyabi, futureCharacter, unrecognizableWithID, unrecognizableNoID, secondKnown]
        showcaseDetail["AvatarList"] = avatars
        playerInfo["ShowcaseDetail"] = showcaseDetail
        json["PlayerInfo"] = playerInfo

        let body = try JSONSerialization.data(withJSONObject: json)
        let showcase = try EnkaShowcase(response: body, uid: EnkaFixtures.uid,
                                        calculator: StatCalculator(tables: .bundled), fetchedAt: EnkaTestClock.start)

        // Both known agents survive; unknown characters are listed in unresolvedAgents without failing decode.
        #expect(showcase.builds.map(\.agentID) == [AgentID(1091), AgentID(1371)])
        #expect(showcase.unresolvedAgents == [AgentID(19999), AgentID(29999)])

        let decodedMiyabi = try #require(showcase.builds.first { $0.agentID == AgentID(1091) })
        #expect(decodedMiyabi.engine == nil)
        // Slot 1 survived with 3 known substats (unknown substat 99999 dropped); slots 4, 5, 6 survived; slots 2 & 3 skipped.
        #expect(decodedMiyabi.discs.map(\.slot) == [.one, .four, .five, .six])
        #expect(decodedMiyabi.disc(in: .one)?.subs.count == 3)
        #expect(decodedMiyabi.stats.values.allSatisfy { $0.isFinite })
    }

    @Test func futureUnknownDiscSetIDNeverFailsKnownAgentBuild() throws {
        // Construct tables where disc set 31000 is missing from discSets (simulating a future disc set ID).
        let bundled = EnkaTables.bundled
        let tablesWithoutSet = EnkaTables(
            agents: bundled.agents,
            engines: bundled.engines,
            discs: bundled.discs,
            discSets: bundled.discSets.filter { $0.key != 31000 },
            engineLevelRates: bundled.engineLevelRates,
            engineStars: bundled.engineStars,
            discLevelRates: bundled.discLevelRates,
            statNames: bundled.statNames
        )
        let data = try Fixture.data("Enka/showcase-oracle.json")
        let showcase = try EnkaShowcase(response: data, uid: EnkaFixtures.uid,
                                        calculator: StatCalculator(tables: tablesWithoutSet),
                                        fetchedAt: EnkaTestClock.start)

        // Miyabi (1091) wears set 31000 discs in the fixture; skipping the unknown-set discs preserves her build!
        let miyabi = try #require(showcase.builds.first { $0.agentID == AgentID(1091) })
        #expect(miyabi.discs.allSatisfy { $0.setID != 31000 })
        #expect(miyabi.stats.values.allSatisfy { $0.isFinite })
        #expect(showcase.builds.count == 6)
    }

    @Test func clockSetBackInvalidatesCachedShowcaseAndRefetches() async throws {
        let server = try EnkaFixtures.server(serving: "showcase-oracle.json")
        let clock = EnkaTestClock()
        let client = EnkaZZZClient(session: server.session, tables: .bundled, now: { clock.now })

        let first = try await client.showcase(uid: EnkaFixtures.uid)
        #expect(server.requests.count == 1)
        #expect(first.refreshesAt == EnkaTestClock.start.addingTimeInterval(60))

        // Stepping the wall clock backward before fetchedAt must invalidate the cached entry instead of pinning it.
        clock.advance(seconds: -3600)
        let refetched = try await client.showcase(uid: EnkaFixtures.uid)
        #expect(server.requests.count == 2)
        #expect(refetched.refreshesAt == EnkaTestClock.start.addingTimeInterval(-3540))

        // Normal forward progress inside the new TTL serves from cache.
        clock.advance(seconds: 30)
        _ = try await client.showcase(uid: EnkaFixtures.uid)
        #expect(server.requests.count == 2)
    }

    @Test func cacheBoundsEntriesWithLRUEviction() async throws {
        let server = try EnkaFixtures.server(serving: "showcase-oracle.json")
        let client = EnkaZZZClient(session: server.session, tables: .bundled, now: { EnkaTestClock.start })

        let capacity = EnkaZZZClient.maxCacheEntries
        let uids = try (1...(capacity + 1)).map { index in
            try #require(GameUID(rawValue: String(1_000_000_000 + index)))
        }

        for uid in uids.prefix(capacity) {
            _ = try await client.showcase(uid: uid)
        }
        #expect(await client.cachedCount == capacity)
        #expect(server.requests.count == capacity)

        // Touch the first UID so the second UID becomes the least recently used entry.
        _ = try await client.showcase(uid: uids[0])
        #expect(server.requests.count == capacity)

        // Inserting one more UID evicts the LRU entry (uids[1]), keeping uids[0].
        _ = try await client.showcase(uid: uids[capacity])
        #expect(await client.cachedCount == capacity)
        #expect(server.requests.count == capacity + 1)

        _ = try await client.showcase(uid: uids[0])
        #expect(server.requests.count == capacity + 1)

        _ = try await client.showcase(uid: uids[1])
        #expect(server.requests.count == capacity + 2)
    }

    @Test func coalescesConcurrentRequestsForSameUIDIntoASingleNetworkFetch() async throws {
        let data = try Fixture.data("Enka/showcase-oracle.json")
        let entered = EnkaAsyncSignal()
        let release = EnkaBlockingGate()
        let server = StubServer { _ in
            entered.signal()
            release.wait()
            return .json(200, data)
        }
        defer { release.open() }

        let client = EnkaZZZClient(session: server.session, tables: .bundled, now: { EnkaTestClock.start },
                                   retryPolicy: .none)

        let firstTask = Task { try await client.showcase(uid: EnkaFixtures.uid) }
        await entered.wait()

        let secondTask = Task { try await client.showcase(uid: EnkaFixtures.uid) }
        while await client.inFlightWaiterCount(for: EnkaFixtures.uid) < 2 {
            await Task.yield()
        }

        release.open()
        let first = try await firstTask.value
        let second = try await secondTask.value
        #expect(first == second)
        #expect(first.player.nickname == "Proxy")
        #expect(server.requests.count == 1)
    }

    @Test func coalescesConcurrentRequestsForSameUIDAndIsolatesCallerCancellation() async throws {
        let data = try Fixture.data("Enka/showcase-oracle.json")
        let entered = EnkaAsyncSignal()
        let release = EnkaBlockingGate()
        let server = StubServer { _ in
            entered.signal()
            release.wait()
            return .json(200, data)
        }
        defer { release.open() }

        let client = EnkaZZZClient(session: server.session, tables: .bundled, now: { EnkaTestClock.start },
                                   retryPolicy: .none)

        let firstTask = Task { try await client.showcase(uid: EnkaFixtures.uid) }
        await entered.wait()

        let secondTask = Task { try await client.showcase(uid: EnkaFixtures.uid) }
        while await client.inFlightWaiterCount(for: EnkaFixtures.uid) < 2 {
            await Task.yield()
        }

        // Cancelling the first caller fails it promptly without cancelling the shared fetch for the second caller.
        firstTask.cancel()
        await #expect(throws: EnkaError.network(.cancelled)) {
            _ = try await firstTask.value
        }
        #expect(await client.inFlightWaiterCount(for: EnkaFixtures.uid) == 1)

        release.open()
        let showcase = try await secondTask.value
        #expect(showcase.player.nickname == "Proxy")
        #expect(server.requests.count == 1)
    }

    @Test func cancellingAllCoalescedWaitersCancelsInFlightFetchAndAllowsFreshRetry() async throws {
        let data = try Fixture.data("Enka/showcase-oracle.json")
        let entered = EnkaAsyncSignal()
        let release = EnkaBlockingGate()
        let requestNumber = Mutex(0)
        let server = StubServer { _ in
            let current = requestNumber.withLock { value -> Int in
                value += 1
                return value
            }
            if current == 1 {
                entered.signal()
                release.wait()
            }
            return .json(200, data)
        }
        defer { release.open() }

        let client = EnkaZZZClient(session: server.session, tables: .bundled, now: { EnkaTestClock.start },
                                   retryPolicy: .none)

        let cancelledTask = Task { try await client.showcase(uid: EnkaFixtures.uid) }
        await entered.wait()
        cancelledTask.cancel()

        await #expect(throws: EnkaError.network(.cancelled)) {
            _ = try await cancelledTask.value
        }
        release.open()

        let recovered = try await client.showcase(uid: EnkaFixtures.uid)
        #expect(recovered.player.nickname == "Proxy")
        #expect(server.requests.count == 2)
        #expect(await client.cachedCount == 1)
    }
}
