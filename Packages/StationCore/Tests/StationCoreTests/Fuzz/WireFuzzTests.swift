import Foundation
import Testing
@testable import StationCore

struct WireFuzzTests {
    let role = HoYoLABFixtures.america

    @Test func nonfiniteLedgerPercentagesNeverReachTheMonth() async throws {
        let fixture = try Fixture.text("HoYoLAB/ledger-month-info.json")
        for text in ["NaN", "-Inf", "+Infinity", "1e999"] {
            let body = fixture.replacingOccurrences(of: "31.21", with: text)
            let client = HoYoLABFixtures.client(StubServer { _ in .json(body) })
            let ledger = await client.polychromeLedger(for: role)
            #expect(ledger == .unavailable(.noData), "percent = \(text)")
        }
    }

    @Test func impossibleEndgameHoursDoNotMoveTheStartIntoAnotherDay() async throws {
        let fixture = try Fixture.text("HoYoLAB/hadal-info-v2.json")
        let pattern = #""hour"\s*:\s*\d+"#
        for hour in [-1, 24, 300] {
            let body = fixture.replacingOccurrences(of: pattern, with: #""hour":\#(hour)"#, options: .regularExpression)
            let client = HoYoLABFixtures.client(StubServer { _ in .json(body) })
            #expect(try await client.shiyuCycle(for: role) == nil)
        }
    }

    @Test func signalImporterRejectsMalformedClockFields() async {
        for time in ["12:bad:30:59", "12::30:59", "24:00:00", "23:59:60"] {
            let row = #"{"uid":"1000000042","id":"100","item_id":"1121","name":"Agent","rank_type":"4","time":"2028-02-29 \#(time)"}"#
            let reply = StubReply.json(#"{"retcode":0,"data":{"list":[\#(row)]}}"#)
            let result = await ImportProbe { _ in reply }.run()
            #expect(result == .failed(.unexpectedResponse(retcode: 0)), "time = \(time)")
        }
    }
}

extension WireFuzzTests {
    @Test func damagedResponsesUseEachClientsTypedFailure() async throws {
        var corpus = SplitMix64(seed: 0xBAD_C0DE)
        let code = StoreFixtures.code("ZZZ34GIFT")
        let bytes = try Fixture.data("HoYoLAB/note.json")
        let malformed = corpus.truncated(bytes) + [Data([0xff, 0x00]), Data(#"{"retcode":"0"}"#.utf8)]
        for data in malformed {
            let server = StubServer { _ in .json(200, data) }
            let client = HoYoLABFixtures.client(server)
            await #expect(throws: HoYoLABError.decodeError) { try await client.today(for: role) }
            await #expect(throws: HoYoLABError.decodeError) { try await client.shiyuCycle(for: role) }
            await #expect(throws: HoYoLABError.decodeError) { try await client.assaultCycle(for: role) }
            await #expect(throws: HoYoLABError.decodeError) { try await client.agents(for: role) }
            await #expect(throws: HoYoLABError.decodeError) { try await client.checkIn() }
            #expect(await client.polychromeLedger(for: role) == .unavailable(.request(.decodeError)))
            #expect(await client.redeem(code, for: role) == .failed(.decodeError))
            let enka = EnkaZZZClient(session: server.session, tables: .bundled, now: { StoreFixtures.now })
            await #expect(throws: EnkaError.malformedResponse) { try await enka.showcase(uid: role.uid) }
        }
    }

    @Test func unknownReturnCodesAndPayloadTypesHaveStableMeanings() async throws {
        var corpus = SplitMix64(seed: 0xA110)
        for code in [Int.min, Int.max] + (0..<6).map({ _ in 100_000 + corpus.index(100_000) }) {
            let client = HoYoLABFixtures.client(StubServer { _ in HoYoLABFixtures.retcode(code) })
            #expect(await client.polychromeLedger(for: role) == .unavailable(.notOffered(retcode: code)))
            #expect(await client.redeem(StoreFixtures.code("ZZZ34GIFT"), for: role) == .failed(.decodeError))
            await #expect(throws: HoYoLABError.decodeError) { try await client.checkIn() }
            await #expect(throws: HoYoLABError.decodeError) { try await client.today(for: role) }
        }
        for field in ["[]", "42", "true", #""""#, #"{"hadal_ver":"v999"}"#] {
            let client = HoYoLABFixtures.client(StubServer { _ in .json(#"{"retcode":0,"data":\#(field)}"#) })
            await #expect(throws: HoYoLABError.decodeError) { try await client.assaultCycle(for: role) }
            await #expect(throws: HoYoLABError.decodeError) { try await client.shiyuCycle(for: role) }
            await #expect(throws: HoYoLABError.decodeError) { try await client.agents(for: role) }
            await #expect(throws: HoYoLABError.decodeError) { try await client.checkIn() }
            #expect(await client.polychromeLedger(for: role) == .unavailable(.noData))
        }
    }

    @Test func unknownRosterCodesPreserveNamesAndForwardCompatibleIDs() async throws {
        for (id, name) in [(Int.min, ""), (Int.max, String(repeating: "界", count: 8192))] {
            let row = #"{"id":\#(id),"level":60,"name_mi18n":"\#(name)","rank":0,"rarity":"?","element_type":-7,"avatar_profession":99}"#
            let client = HoYoLABFixtures.client(StubServer { _ in .json(#"{"retcode":0,"data":{"avatar_list":[\#(row)]}}"#) })
            let agents = try await client.agents(for: role)
            #expect(agents.map(\.id) == [AgentID(id)])
            #expect(agents[0].name == name)
            #expect(agents[0].rarity == nil && agents[0].attribute == nil && agents[0].specialty == nil)
        }
    }

    @Test func checkInRejectsNegativeDayCountsBeforeRewardLookup() async throws {
        for total in [-1, Int.min] {
            let client = HoYoLABFixtures.client(StubServer { _ in
                .json(#"{"retcode":0,"data":{"total_sign_day":\#(total),"is_sign":true}}"#)
            })
            await #expect(throws: HoYoLABError.decodeError) { try await client.checkIn() }
        }
    }

    @Test func invalidBatteryCapacityIsRejectedAtTheNoteBoundary() async throws {
        let fixture = try Fixture.text("HoYoLAB/note.json")
        for value in [0, -1, Int.min] {
            let body = fixture.replacingOccurrences(of: #""max":240"#, with: #""max":\#(value)"#)
            let client = HoYoLABFixtures.client(StubServer { _ in .json(body) })
            await #expect(throws: HoYoLABError.decodeError) { try await client.today(for: role) }
        }
    }

    @Test func impossibleEnkaPropertiesLeaveOnlyTheAffectedBuildUnresolved() async throws {
        let fixture = try Fixture.text("Enka/showcase-constructed.json")
        for (field, replacement, rejected) in [
            (#""PropertyValue": 46"#, #""PropertyValue": -1"#, 1121),
            (#""PropertyLevel": 2"#, #""PropertyLevel": -1"#, 1121),
            (#""Index": 0, "Level": 1"#, #""Index": 0, "Level": -1"#, 1371),
            (#""PropertyValue": 46"#, #""PropertyValue": \#(Int.max)"#, 1121),
            (#""PropertyLevel": 2"#, #""PropertyLevel": \#(Int.max)"#, 1121),
            (#""Index": 0, "Level": 1"#, #""Index": 0, "Level": \#(Int.max)"#, 1371),
        ] {
            let body = fixture.replacingOccurrences(of: field, with: replacement)
            let server = StubServer { _ in .json(body) }
            let client = EnkaZZZClient(session: server.session, tables: .bundled, now: { StoreFixtures.now })
            let showcase = try await client.showcase(uid: role.uid)
            #expect(showcase.builds.map(\.agentID) == [AgentID(rejected == 1121 ? 1371 : 1121)])
            #expect(showcase.unresolvedAgents == [AgentID(rejected), AgentID(9999)])
            #expect(showcase.builds.allSatisfy { $0.stats.values.allSatisfy(\.isFinite) })
        }
    }
}

extension WireFuzzTests {
    @Test func buildStatsAndWeaponLevelsAreSafeToDisplay() async throws {
        let fixture = try Fixture.text("HoYoLAB/avatar-info-1261.json")
        for token in ["NaN", "Infinity", "-Inf", "1e999", "1e300", "-1e300"] {
            let body = fixture.replacingOccurrences(of: #""final": "10324""#, with: #""final": "\#(token)""#)
            let client = HoYoLABFixtures.client(StubServer { _ in .json(body) })
            let build = try await client.agentBuild(AgentID(1261), for: role)
            #expect(build.stats[.hp] == nil)
            #expect(build.stats[.atk] == 2616)
        }
        let body = fixture.replacingOccurrences(of: #""level": 60,\s*"name": "Sharpened Stinger""#,
                                               with: #""level": \#(Int.min), "name": "Sharpened Stinger""#,
                                               options: .regularExpression)
        let client = HoYoLABFixtures.client(StubServer { _ in .json(body) })
        let build = try await client.agentBuild(AgentID(1261), for: role)
        #expect(build.engine == nil)
        #expect(build.stats[.hp] == 10_324)
    }

    @Test func extremeNoteDurationsCannotEscapeTheGameCalendar() async throws {
        let fixture = try Fixture.text("HoYoLAB/note.json")
        for field in ["1592340", "20880", "238740"] {
            for seconds in [Int.min, Int.max] {
                if field == "1592340" && seconds < 0 { continue } // A closed or expired pass is inactive.
                let body = fixture.replacingOccurrences(of: field, with: String(seconds))
                let client = HoYoLABFixtures.client(StubServer { _ in .json(body) })
                await #expect(throws: HoYoLABError.decodeError) { try await client.today(for: role) }
            }
        }
    }
}

extension WireFuzzTests {
    @Test func seededNestedPayloadMutationsRemainUsableOrReturnTheBoundaryError() async throws {
        var corpus = SplitMix64(seed: 0xB01D)
        enum Endpoint: String, CaseIterable {
            case note, shiyu = "hadal-info-v2", assault = "hadal-mem-detail-v2", roster = "avatar-basic"
            case checkIn = "checkin-info", rewards = "checkin-home", ledger = "ledger-month-info"
            case build = "avatar-info-1261", enka = "showcase-constructed"
        }
        for endpoint in Endpoint.allCases {
            let path = endpoint == .enka ? "Enka" : "HoYoLAB"
            let fixture = try Fixture.data("\(path)/\(endpoint.rawValue).json")
            let inputs = try [fixture] + corpus.mutations(of: fixture, payload: endpoint == .enka ? "PlayerInfo" : "data")
            for (i, data) in inputs.enumerated() {
                let server = StubServer { request in
                    if endpoint == .rewards && request.url.lastPathComponent != "home" { return HoYoLABFixtures.json("checkin-info") }
                    if endpoint == .checkIn && request.url.lastPathComponent == "home" { return HoYoLABFixtures.json("checkin-home") }
                    return .json(200, data)
                }
                let client = HoYoLABFixtures.client(server)
                do {
                    switch endpoint {
                    case .note:
                        let note = try await client.today(for: role)
                        #expect(note.uid == role.uid)
                        #expect(note.battery.estimated(at: note.readAt).current >= note.battery.current)
                        try roundTrip(note)
                    case .shiyu:
                        let cycle = try await client.shiyuCycle(for: role)
                        if i == 0 { #expect(cycle?.id == 62031) }
                        try roundTrip(cycle)
                    case .assault:
                        let cycle = try await client.assaultCycle(for: role)
                        if i == 0 { #expect(cycle?.id == 1023) }
                        try roundTrip(cycle)
                    case .roster:
                        let roster = try await client.agents(for: role)
                        if i == 0 { #expect(roster.first?.id == AgentID(1261)) }
                        try roundTrip(roster)
                    case .checkIn, .rewards:
                        let result = try await client.checkIn()
                        if i == 0 { #expect(result.totalDays == 3 && result.todaysReward != nil) }
                        #expect(result.todaysReward.map { result.rewards.contains($0) } ?? true)
                    case .ledger:
                        let ledger = await client.polychromeLedger(for: role)
                        if case let .available(month) = ledger {
                            #expect(month.sources.allSatisfy { $0.percent.isFinite })
                        } else if i == 0 { Issue.record("Valid month was rejected") }
                        try roundTrip(ledger)
                    case .build:
                        let build = try await client.agentBuild(AgentID(1261), for: role)
                        #expect(build.agentID == AgentID(1261) && build.stats.values.allSatisfy(\.isFinite))
                        try roundTrip(build)
                    case .enka:
                        let enka = EnkaZZZClient(session: server.session, tables: .bundled, now: { StoreFixtures.now })
                        let result = try await enka.showcase(uid: role.uid)
                        #expect(result.player.uid == role.uid)
                        try roundTrip(result)
                    }
                } catch let error as HoYoLABError {
                    #expect(i != 0 && error == .decodeError, "\(endpoint) case \(i)")
                } catch let error as EnkaError {
                    #expect(i != 0 && error == .malformedResponse, "\(endpoint) case \(i)")
                }
            }
        }
    }

    private func roundTrip<T: Codable & Equatable>(_ value: T) throws {
        let bytes = try JSONEncoder().encode(value)
        #expect(try JSONDecoder().decode(T.self, from: bytes) == value)
    }
}

extension WireFuzzTests {
    /// The archive holds years 1 to 9999 in UTC. A server time at either end can fall outside them, and one such date
    /// would fail the save of everything read with it.
    @Test(arguments: [
        (ServerRegion.america, #"{"year":9999,"month":12,"day":31,"hour":23,"minute":59,"second":59}"#),
        (.asia, #"{"year":1,"month":1,"day":1,"hour":0,"minute":0,"second":0}"#),
    ])
    func endgameTimesTheArchiveCannotHoldAreLeftOut(region: ServerRegion, time: String) async throws {
        let fixture = try Fixture.text("HoYoLAB/hadal-info-v2.json")
        let role = GameRole(uid: StoreFixtures.uid, region: region, nickname: "Proxy", level: 60)
        func cycle(replacing field: String) async throws -> ShiyuCycle? {
            let body = fixture.replacingOccurrences(of: #""\#(field)"\s*:\s*\{[^}]*\}"#, with: #""\#(field)":\#(time)"#,
                                                    options: .regularExpression)
            return try await HoYoLABFixtures.client(StubServer { _ in .json(body) }).shiyuCycle(for: role)
        }
        #expect(try await cycle(replacing: "hadal_begin_time") == nil)

        let cleared = try #require(try await cycle(replacing: "challenge_time"))
        let saved = try await reopened { archive in
            archive.profiles.upsert(role, linkedAccount: nil)
            archive.endgame.recordShiyuRead([cleared], for: role.uid, readAt: StoreFixtures.now)
        }
        #expect(saved.endgame.shiyuCycles(of: role.uid).map(\.cycle.id) == [62031])
        #expect(cleared.frontiers.map(\.clearedAt) == [nil, nil])
    }

    /// The time a showcase may be read again is saved with it, and it holds back even a refresh you ask for.
    @Test(arguments: [86_400 * 365, 1_000_000_000_000, Int.max])
    func aShowcaseWithAHugeTTLStillSavesAndCanBeReadAgainWithinADay(ttl: Int) async throws {
        let body = try Fixture.text("Enka/showcase-constructed.json")
            .replacingOccurrences(of: #""ttl": 120"#, with: #""ttl": \#(ttl)"#)
        let client = EnkaZZZClient(session: StubServer { _ in .json(body) }.session, tables: .bundled,
                                   now: { StoreFixtures.now })
        let showcase = try await client.showcase(uid: role.uid)
        #expect(showcase.refreshesAt <= StoreFixtures.now.addingTimeInterval(86_400))

        let saved = try await reopened { archive in
            archive.profiles.upsert(HoYoLABFixtures.america, linkedAccount: nil)
            archive.recordShowcase(showcase, for: StoreFixtures.uid, readAt: StoreFixtures.now)
        }
        #expect(saved.roster[role.uid].showcase?.player == showcase.player)
        #expect(saved.roster[role.uid].showcase?.refreshesAt == showcase.refreshesAt)
    }

    private func reopened(after change: @escaping @Sendable (inout PublicArchive) -> Void) async throws
        -> PublicArchive {
        let folder = TemporaryFolder()
        try await StationPublicStore(folder: folder.url).update { change(&$0) }
        return try await StationPublicStore(folder: folder.url).archive
    }

    #if os(macOS)
    /// Saving a build writes its disc values as whole numbers. One too large crashed inside the save, and again
    /// on every later read of the same agent.
    @Test func aDiscValueNoWholeNumberHoldsCannotCrashTheSave() async {
        await #expect(processExitsWith: .success) {
            let body = try Fixture.text("HoYoLAB/avatar-info-1261.json")
                .replacingOccurrences(of: #""base": "2200""#, with: #""base": "1e300""#)
            let client = HoYoLABFixtures.client(StubServer { _ in .json(body) })
            let build = try await client.agentBuild(AgentID(1261), for: HoYoLABFixtures.america)
            var archive = StoreFixtures.archiveWithProfile()
            archive.recordBuilds([build], for: StoreFixtures.uid, readAt: StoreFixtures.now)
            let slots = archive.roster[StoreFixtures.uid].build(of: AgentID(1261))?.value.discs.map(\.slot)
            if slots != [.two, .three, .four, .five, .six] { exit(1) }
        }
    }
    #endif
}
