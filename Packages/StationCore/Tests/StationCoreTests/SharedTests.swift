import Foundation
import Testing
@testable import StationCore

struct ServerRegionTests {
    @Test(arguments: [
        ("1000000042", ServerRegion.america), ("1300000042", .asia), ("1500000042", .europe), ("1700000042", .twHKMO),
    ])
    func uidPrefixPicksRegion(uid: String, region: ServerRegion) throws {
        #expect(try #require(GameUID(rawValue: uid)).region == region)
    }

    @Test func rejectsNonNumericUIDs() {
        #expect(GameUID(rawValue: "10000x0042") == nil)
        #expect(GameUID(rawValue: "1234") == nil)
        #expect(GameUID(rawValue: "1900000042")?.region == nil)
    }

    @Test(arguments: [
        "10000042", "13000042", "15000042", "17000042", "1900000042", "1200000042", "10000000421",
    ])
    func rejectsCNAndUnsupportedGlobalUIDs(raw: String) {
        #expect(GameUID(rawValue: raw)?.region == nil)
        let result = GameUID.validateGlobal(raw)
        #expect(result == .failure(.unsupportedServer))
        if case .failure(let error) = result {
            #expect(error.message == "Global servers only (America, Europe, Asia, TW/HK/MO)")
        }
    }

    @Test(arguments: [
        ("1000000042", ServerRegion.america),
        (" 1300 0021 86 ", .asia),
        ("1500000042", .europe),
        ("1700000042", .twHKMO),
    ])
    func acceptsTenDigitGlobalUIDs(raw: String, expected: ServerRegion) throws {
        let uid = try GameUID.validateGlobal(raw).get()
        #expect(uid.region == expected)
    }

    @Test func offsetsAreFixedWithoutDaylightSaving() {
        #expect(ServerRegion.america.utcOffsetSeconds == -18_000)
        #expect(ServerRegion.europe.utcOffsetSeconds == 3_600)
        #expect(ServerRegion.asia.utcOffsetSeconds == 28_800)
        #expect(ServerRegion.twHKMO.utcOffsetSeconds == 28_800)
        let clock = ServerRegion.america.clock
        let july = clock.nextDailyReset(after: Date(timeIntervalSince1970: 1_783_000_000))
        let january = clock.nextDailyReset(after: Date(timeIntervalSince1970: 1_799_000_000))
        #expect(Int(july.timeIntervalSince1970) % 86_400 == 9 * 3600)
        #expect(Int(january.timeIntervalSince1970) % 86_400 == 9 * 3600)
    }
}

struct GameClockTests {
    let clock = ServerRegion.america.clock
    let fixtureNow = ISO8601DateFormatter().date(from: "2026-12-04T09:41:00-05:00")!

    @Test func fixtureMorningIsFridayDecember4() {
        let day = clock.day(containing: fixtureNow)
        #expect(day.description == "2026-12-04")
        #expect(day.weekdayFromMonday == 4)
    }

    @Test func dailyResetIsFourAMServerTime() {
        #expect(clock.nextDailyReset(after: fixtureNow) == ISO8601DateFormatter().date(from: "2026-12-05T04:00:00-05:00"))
        let beforeReset = ISO8601DateFormatter().date(from: "2026-12-05T03:59:59-05:00")!
        #expect(clock.day(containing: beforeReset).description == "2026-12-04")
    }

    @Test func weeklyResetIsMondayFourAM() {
        #expect(clock.nextWeeklyReset(after: fixtureNow) == ISO8601DateFormatter().date(from: "2026-12-07T04:00:00-05:00"))
        let mondayBeforeReset = ISO8601DateFormatter().date(from: "2026-12-07T03:59:00-05:00")!
        #expect(clock.week(containing: mondayBeforeReset).monday.description == "2026-11-30")
        let mondayAfterReset = ISO8601DateFormatter().date(from: "2026-12-07T04:00:00-05:00")!
        #expect(clock.week(containing: mondayAfterReset).monday.description == "2026-12-07")
    }

    @Test func gameDaysParseAndRejectImpossibleDates() throws {
        #expect(GameDay("2028-02-29")?.description == "2028-02-29")
        #expect(GameDay("2026-02-29") == nil)
        #expect(GameDay("1969-12-31")?.index == -1)
        let keyed = [try #require(GameDay("2026-12-04")): 3]
        let json = try JSONEncoder().encode(keyed)
        #expect(String(decoding: json, as: UTF8.self) == #"{"2026-12-04":3}"#)
        #expect(try JSONDecoder().decode([GameDay: Int].self, from: json) == keyed)
    }

    @Test func gameDayDecodingRejectsYearsOutsideTheCalendar() throws {
        for raw in ["10000-01-01", "-99999999999999999-01-01", "-0001-01-01", "0000-01-01"] {
            #expect(GameDay(raw) == nil)
            #expect(throws: DecodingError.self) {
                try JSONDecoder().decode(GameDay.self, from: JSONEncoder().encode(raw))
            }
        }
        #expect(GameDay("0001-01-01")?.description == "0001-01-01")
        #expect(GameDay("9999-12-31")?.description == "9999-12-31")
    }

    @Test func gameDayCivilConversionHandlesExtremeIndices() {
        #expect(GameDay(index: Int.max).year == 25_252_734_927_768_524)
        #expect(GameDay(index: Int.min).year == -25_252_734_927_764_585)
    }
}

struct BuildModelTests {
    func disc(_ slot: DiscSlot, main: StatAmount, subs: [StatKind] = [.critRate, .critDMG, .atkPercent, .pen])
        -> DriveDisc? {
        DriveDisc(slot: slot, setID: 31000, rarity: .s, level: 15, main: main,
                  subs: subs.map { DiscSubstat(StatAmount($0, 1), rolls: .exact(1)) })
    }

    @Test func discRejectsIllegalShapes() {
        #expect(disc(.one, main: StatAmount(.atkPercent, 30)) == nil)
        #expect(disc(.four, main: StatAmount(.critRate, 24)) == nil)
        #expect(disc(.four, main: StatAmount(.critDMG, 48), subs: [.critRate, .atkPercent]) != nil)
        #expect(disc(.five, main: StatAmount(.penRatio, 24),
                     subs: [.critRate, .critDMG, .atkPercent, .pen, .flatATK]) == nil)
        #expect(disc(.six, main: StatAmount(.impactPercent, 18), subs: [.critRate, .critRate]) == nil)
        #expect(disc(.five, main: StatAmount(.windDMG, 30)) != nil)
        #expect(disc(.four, main: StatAmount(.windDMG, 30)) == nil)
    }

    @Test func buildRejectsTwoDiscsInOneSlotAndRoundTrips() throws {
        let one = try #require(disc(.one, main: StatAmount(.flatHP, 2200)))
        let duplicate = AgentBuild(agentID: AgentID(1091), source: .enka, level: 60, mindscape: 0, engine: nil,
                                   discs: [one, one], skills: [:], stats: [:])
        #expect(duplicate == nil)
        let build = try #require(AgentBuild(agentID: AgentID(1091), source: .enka, level: 60, mindscape: 0,
                                            engine: EquippedEngine(id: 14109, rarity: .s, level: 60, modification: 5,
                                                                   refinement: 1),
                                            discs: [one], skills: [.basic: 12], stats: [.atk: 2474]))
        let decoded = try JSONDecoder().decode(AgentBuild.self, from: JSONEncoder().encode(build))
        #expect(decoded == build)
        #expect(decoded.disc(in: .one)?.subs.first?.rolls == .exact(1))
    }

    @Test func statKindsMapPropertyIDsBothWays() {
        #expect(StatKind(propertyID: 20103) == .critRate)
        #expect(StatKind(propertyID: 20101) == .critRate)
        #expect(StatKind(propertyID: 31203) == .anomalyProficiency)
        #expect(StatKind(propertyID: 99999) == nil)
        #expect(StatKind.critRate.value(fromRaw: 720) == 7.2)
        #expect(StatKind.energyRegen.value(fromRaw: 120) == 1.2)
        #expect(StatKind.flatHP.value(fromRaw: 2200) == 2200)
    }
}

struct StubServerTests {
    @Test func routesEachSessionToItsOwnHandler() async throws {
        let first = StubServer { _ in .json(#"{"who":"first"}"#) }
        let second = StubServer { _ in .json(#"{"who":"second"}"#) }
        async let a = first.session.httpData(for: URLRequest(url: URL(string: "https://example.test/a")!))
        async let b = second.session.httpData(for: URLRequest(url: URL(string: "https://example.test/b")!))
        let (answerA, answerB) = try await (a, b)
        #expect(String(decoding: answerA.0, as: UTF8.self) == #"{"who":"first"}"#)
        #expect(String(decoding: answerB.0, as: UTF8.self) == #"{"who":"second"}"#)
        #expect(first.requests.map(\.url.path) == ["/a"])
    }

    @Test func offlineFailuresSurfaceAsURLErrors() async {
        let server = StubServer { _ in .failure(.notConnectedToInternet) }
        await #expect(throws: URLError.self) {
            try await server.session.httpData(for: URLRequest(url: URL(string: "https://example.test")!))
        }
    }
}
