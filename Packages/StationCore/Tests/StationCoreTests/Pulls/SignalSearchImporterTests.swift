import Foundation
import Synchronization
import Testing
@testable import StationCore

enum SignalFixtures {
    static let link = try! Fixture.text("Pulls/signal-search-link.txt")
    static let authkey = "Zml4dHVyZS1hdXRoa2V5LW5vdC1hLXJlYWwta2V5+/+//g=="
    static let now = ISO8601DateFormatter().date(from: "2026-12-04T09:41:00-05:00")!
    static let exclusivePage2EndID = "1732150931000089742"

    static func reply(_ name: String) -> StubReply { .json(200, try! Fixture.data("Pulls/\(name).json")) }

    static let exclusive1 = reply("getGachaLog-exclusive-page1")
    static let exclusive2 = reply("getGachaLog-exclusive-page2")
    static let wEngine1 = reply("getGachaLog-wengine-page1")
    static let stable1 = reply("getGachaLog-stable-page1")
    static let empty = reply("getGachaLog-empty")

    static func history(_ request: RecordedRequest) -> StubReply {
        switch (request.query("real_gacha_type"), request.query("end_id")) {
        case ("2", "0"): exclusive1
        case ("2", exclusivePage2EndID): exclusive2
        case ("3", "0"): wEngine1
        case ("1", "0"): stable1
        default: empty
        }
    }
}

/// One agent channel of 55 pulls, ten minutes apart, with S-ranks at 5 and 45. HoYo serves it as pages of 20, 20 and 15.
enum PagedPulls {
    static func id(_ pull: Int) -> PullID { PullID(rawValue: 1_732_150_000_000_000_000 + UInt64(pull)) }

    private static func rows(_ pulls: [Int], asLycaon: Set<Int> = []) -> String {
        let rows = pulls.map { pull in
            let isS = pull == 5 || pull == 45
            let sRank = asLycaon.contains(pull) ? (id: "1141", name: "Lycaon") : (id: "1091", name: "Miyabi")
            return ["uid": "1000000042", "gacha_type": "2", "id": id(pull).description,
                    "item_id": isS ? sRank.id : "12001", "name": isS ? sRank.name : "[Lunar] Pleniluna",
                    "rank_type": isS ? "4" : "2", "time": String(format: "2026-11-20 %02d:%d0:00", pull / 6, pull % 6)]
        }
        return String(decoding: try! JSONEncoder().encode(rows), as: UTF8.self)
    }

    static func reply(_ request: RecordedRequest) -> StubReply {
        guard request.query("real_gacha_type") == "2", let size = request.query("size").flatMap({ Int($0) }),
              let end = request.query("end_id").flatMap({ PullID($0) }) else { return SignalFixtures.empty }
        let older = (1...55).reversed().filter { end.rawValue == 0 || id($0) < end }
        return .json(#"{"retcode":0,"data":{"list":\#(rows(Array(older.prefix(size))))}}"#)
    }

    /// The archive after importing a UIGF file that holds only these pulls. `asLycaon` names the S-ranks the file gives
    /// a different agent than HoYo does.
    static func history(fromFileWith pulls: [Int], asLycaon: Set<Int> = [],
                        archive: PullHistory = PullHistory()) throws -> PullHistory {
        let list = rows(pulls, asLycaon: asLycaon)
        let file = #"{"info":{"version":"v4.2"},"nap":[{"uid":"1000000042","timezone":-5,"list":\#(list)}]}"#
        return try UIGFPullImport.read(Data(file.utf8), selected: nil, archive: archive, now: SignalFixtures.now).history
    }
}

final class ImportProbe: Sendable {
    let server: StubServer
    private let states = Mutex<[SignalSearchImporter.State]>([])
    private let sleeps = Mutex<[Duration]>([])
    private let cancelOnSleep: Int?

    init(cancelOnSleep: Int? = nil, _ handler: @escaping @Sendable (RecordedRequest) -> StubReply) {
        server = StubServer(handler)
        self.cancelOnSleep = cancelOnSleep
    }

    var seen: [SignalSearchImporter.State] { states.withLock { $0 } }
    var slept: [Duration] { sleeps.withLock { $0 } }

    /// The cursors asked for on the agent channel, without the one-row account check.
    var agentCursors: [String?] {
        server.requests.dropFirst().filter { $0.query("real_gacha_type") == "2" }.map { $0.query("end_id") }
    }

    func run(_ link: String = SignalFixtures.link, archive: PullHistory = PullHistory(), archiveSyncedAt: Date? = nil,
             selectedUID: GameUID? = nil) async -> SignalSearchImporter.State {
        let importer = SignalSearchImporter(session: server.session, now: { SignalFixtures.now }, sleep: { duration in
            let count = self.sleeps.withLock { $0.append(duration); return $0.count }
            if count == self.cancelOnSleep { throw CancellationError() }
        })
        return await importer.run(link: link, archive: archive, archiveSyncedAt: archiveSyncedAt,
                                  selectedUID: selectedUID) { state in
            self.states.withLock { $0.append(state) }
        }
    }
}

struct SignalSearchLinkTests {
    @Test func parsesThePastedWebviewLink() throws {
        let link = try #require(SignalSearchLink(pasted: "  \(SignalFixtures.link)\n"))
        #expect(link.authkey == SignalFixtures.authkey)
        #expect(link.region == .america)
        #expect(link.lang == "en")
        #expect(link.authAppID == "webview_gacha")
    }

    @Test(arguments: [
        "not a link",
        "http://gs.hoyoverse.com/nap/event/e20230424gacha/index.html?authkey_ver=1&sign_type=2&authkey=Zml4dA%3D%3D&region=prod_gf_us&game_biz=nap_global",
        "https://gs.hoyoverse.com.example.test/x?authkey_ver=1&sign_type=2&authkey=Zml4dA%3D%3D&region=prod_gf_us&game_biz=nap_global",
        "https://gs.hoyoverse.com/x?authkey_ver=1&sign_type=2&region=prod_gf_us&game_biz=nap_global",
        "https://gs.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=not%20base64!&region=prod_gf_us&game_biz=nap_global",
        "https://gs.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=Zml4dA%3D%3D&region=prod_gf_cn&game_biz=nap_global",
        "https://gs.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=Zml4dA%3D%3D&region=prod_gf_us&game_biz=hk4e_global",
        "https://gs.hoyoverse.com/x?sign_type=2&authkey=Zml4dA%3D%3D&region=prod_gf_us&game_biz=nap_global",
    ])
    func rejectsLinksThatCannotReadSignalSearch(text: String) {
        #expect(SignalSearchLink(pasted: text) == nil)
    }

    @Test func pageRequestCarriesTheRealQueryShape() throws {
        let link = try #require(SignalSearchLink(pasted: SignalFixtures.link))
        let url = try #require(link.request(channel: .wEngine, page: 3, size: 20,
                                            endID: PullID("1732064531000205100")).url)
        #expect(url.absoluteString == "https://public-operation-nap-sg.hoyoverse.com/common/gacha_record/api/getGachaLog"
            + "?authkey_ver=1&sign_type=2&auth_appid=webview_gacha"
            + "&authkey=Zml4dHVyZS1hdXRoa2V5LW5vdC1hLXJlYWwta2V5%2B%2F%2B%2F%2Fg%3D%3D&lang=en&region=prod_gf_us"
            + "&game_biz=nap_global&gacha_type=3&real_gacha_type=3&page=3&size=20&end_id=1732064531000205100")
    }
}

struct SignalSearchImporterTests {
    @Test func importsEveryChannelPolitelyAndArchivesTheRecords() async throws {
        let probe = ImportProbe(SignalFixtures.history)
        let final = await probe.run()
        guard case .completed(let summary) = final else {
            Issue.record("Expected completed, got \(final)")
            return
        }
        #expect(probe.seen.dropLast() == [
            .validating,
            .fetching(channel: .exclusive, page: 1, importedCount: 0),
            .fetching(channel: .exclusive, page: 2, importedCount: 20),
            .fetching(channel: .wEngine, page: 1, importedCount: 25),
            .fetching(channel: .stable, page: 1, importedCount: 28),
            .fetching(channel: .bangboo, page: 1, importedCount: 32),
        ])
        #expect(summary.uid == GameUID(rawValue: "1000000042"))
        #expect(summary.importedAt == SignalFixtures.now)
        #expect(summary.added == [.exclusive: 25, .wEngine: 3, .stable: 4, .bangboo: 0])
        #expect(summary.truncatedChannels.isEmpty)
        #expect(summary.history.records.count == 32)
        let requests = probe.server.requests
        #expect(requests.map { $0.query("real_gacha_type") ?? "" } == ["2", "2", "2", "3", "1", "5"])
        #expect(requests.map { $0.query("size") ?? "" } == ["1", "20", "20", "20", "20", "20"])
        #expect(requests[2].query("end_id") == SignalFixtures.exclusivePage2EndID)
        #expect(requests.allSatisfy { $0.query("authkey") == SignalFixtures.authkey })
        #expect(requests.allSatisfy { $0.header("Cache-Control") == "no-store" })
        #expect(probe.slept == Array(repeating: .milliseconds(400), count: 5))
    }

    @Test func mapsWireRowsToRecordsAtTheServerInstant() async throws {
        let final = await ImportProbe(SignalFixtures.history).run()
        guard case .completed(let summary) = final else {
            Issue.record("Expected completed, got \(final)")
            return
        }
        let miyabi = try #require(summary.history.records.first { $0.itemID == 1091 })
        #expect(miyabi == PullRecord(id: PullID(rawValue: 1_732_150_931_000_097_742), channel: .exclusive, itemID: 1091,
                                     name: "Miyabi", kind: .agent, rarity: .s,
                                     time: ISO8601DateFormatter().date(from: "2026-11-20T18:48:11-05:00")!))
        let wEngineNames = summary.history.records(on: .wEngine).map(\.name)
        #expect(wEngineNames == ["[Lunar] Pleniluna", "Hailstorm Shrine", "Street Superstar"])
        #expect(summary.history.summary(of: .exclusive, standardPool: []).pity == 11)
    }

    @Test func reimportStopsAtTheArchiveAndAddsNothing() async throws {
        guard case .completed(let first) = await ImportProbe(SignalFixtures.history).run() else {
            Issue.record("First import failed")
            return
        }
        let probe = ImportProbe(SignalFixtures.history)
        guard case .completed(let second) = await probe.run(archive: first.history, archiveSyncedAt: first.importedAt) else {
            Issue.record("Second import failed: \(probe.seen)")
            return
        }
        #expect(second.addedCount == 0)
        #expect(second.history == first.history)
        #expect(!probe.server.requests.contains { $0.query("end_id") == SignalFixtures.exclusivePage2EndID })
        #expect(probe.seen.contains(.fetching(channel: .wEngine, page: 1, importedCount: 0)))
    }

    @Test func theFirstServerReadFillsWhatAnIncompleteFileMissed() async throws {
        let file = try PagedPulls.history(fromFileWith: Array(1...5) + Array(36...55))
        #expect(file.summary(of: .exclusive, standardPool: []).pullsPerS == [5, 10])

        let probe = ImportProbe(PagedPulls.reply)
        guard case .completed(let summary) = await probe.run(archive: file) else {
            Issue.record("Expected completed, got \(probe.seen)")
            return
        }
        #expect(probe.agentCursors == ["0", PagedPulls.id(36).description, PagedPulls.id(16).description])
        #expect(summary.newRecords.map(\.id) == (6...35).map(PagedPulls.id))
        #expect(summary.history.summary(of: .exclusive, standardPool: []).pullsPerS == [5, 40])

        let uid = try #require(summary.uid)
        var store = PullHistoryStore()
        store.merge(summary.history.records, for: uid)
        store.recordImport(for: uid, at: summary.importedAt, pityEvidence: summary.pityEvidence)
        let pool = StandardPool(agents: [AgentID(1141)], wEngines: [])
        #expect(store.verifiedPity(on: .exclusive, for: uid, standardPool: pool) == GachaPity(pulls: 10, guaranteed: false))

        let again = ImportProbe(PagedPulls.reply)
        guard case .completed(let second) = await again.run(archive: store.history(of: uid),
                                                            archiveSyncedAt: store.lastSyncedAt(for: uid)) else {
            Issue.record("Expected completed, got \(again.seen)")
            return
        }
        #expect(second.addedCount == 0)
        #expect(again.agentCursors == ["0"])
    }

    /// The clock ran ahead when the last sync was saved, so its date can't say which pulls that read covered.
    @Test func aSyncDatedAheadOfTheClockDoesNotHideMissingPulls() async throws {
        let file = try PagedPulls.history(fromFileWith: Array(1...5) + Array(36...55))
        let probe = ImportProbe(PagedPulls.reply)
        let ahead = SignalFixtures.now.addingTimeInterval(3 * 86_400)
        guard case .completed(let summary) = await probe.run(archive: file, archiveSyncedAt: ahead) else {
            Issue.record("Expected completed, got \(probe.seen)")
            return
        }
        #expect(summary.newRecords.map(\.id) == (6...35).map(PagedPulls.id))
    }

    @Test(arguments: [(45, false), (5, true)])
    func anSRankSavedAsAnotherAgentIsKeptButNeverVerifiesTheGuarantee(pull: Int, isVerified: Bool) async throws {
        let file = try PagedPulls.history(fromFileWith: Array(1...5) + Array(36...55), asLycaon: [pull])
        let probe = ImportProbe(PagedPulls.reply)
        guard case .completed(let summary) = await probe.run(archive: file) else {
            Issue.record("Expected completed, got \(probe.seen)")
            return
        }
        let uid = try #require(summary.uid)
        var store = PullHistoryStore()
        store.merge(file.records, for: uid)
        store.merge(summary.newRecords, for: uid)
        store.recordImport(for: uid, at: summary.importedAt, pityEvidence: summary.pityEvidence)

        let saved = store.history(of: uid).records
        #expect(saved.map(\.id) == (1...55).map(PagedPulls.id))
        #expect(saved.first { $0.id == PagedPulls.id(pull) }?.itemID == 1141)
        #expect(store.lastSyncedAt(for: uid) == SignalFixtures.now)
        let pool = StandardPool(agents: [AgentID(1141)], wEngines: [])
        #expect(store.verifiedPity(on: .exclusive, for: uid, standardPool: pool)
            == (isVerified ? GachaPity(pulls: 10, guaranteed: false) : nil))
    }

    @Test func aBackupCannotVerifyADifferentAgentWithTheSamePullID() async throws {
        let probe = ImportProbe(PagedPulls.reply)
        guard case .completed(let summary) = await probe.run() else {
            Issue.record("Expected a completed import")
            return
        }
        let uid = try #require(summary.uid)
        let pool = StandardPool(agents: [AgentID(1141)], wEngines: [])
        var server = PullHistoryStore()
        server.merge(summary.newRecords, for: uid)
        server.recordImport(for: uid, at: summary.importedAt, pityEvidence: summary.pityEvidence)
        let restored = try JSONDecoder().decode(PullHistoryStore.self, from: JSONEncoder().encode(server))
        #expect(restored.verifiedPity(on: .exclusive, for: uid, standardPool: pool) == GachaPity(pulls: 10, guaranteed: false))

        let file = try PagedPulls.history(fromFileWith: Array(36...55), asLycaon: [45])
        var local = PullHistoryStore()
        local.merge(file.records, for: uid)
        let merged = local.merging(restored)
        #expect(merged.history(of: uid).records.count == 55)
        #expect(merged.verifiedPity(on: .exclusive, for: uid, standardPool: pool) == nil)
    }

    @Test func anIncompleteFileAddedAfterASyncIsReadBackToTheSyncedPulls() async throws {
        let synced = try PagedPulls.history(fromFileWith: Array(1...20))
        let archive = try PagedPulls.history(fromFileWith: Array(36...55), archive: synced)
        let probe = ImportProbe(PagedPulls.reply)
        let syncedAt = try #require(synced.records.last?.time.addingTimeInterval(3600))
        guard case .completed(let summary) = await probe.run(archive: archive, archiveSyncedAt: syncedAt) else {
            Issue.record("Expected completed, got \(probe.seen)")
            return
        }
        #expect(probe.agentCursors == ["0", PagedPulls.id(36).description])
        #expect(summary.newRecords.map(\.id) == (21...35).map(PagedPulls.id))
    }

    @Test func reportsWhatItReadAndWhatIsNew() async throws {
        let progress = Mutex<[SignalSearchImporter.Progress]>([])
        let importer = SignalSearchImporter(session: StubServer(SignalFixtures.history).session,
                                            now: { SignalFixtures.now }, sleep: { _ in })
        let final = await importer.run(link: SignalFixtures.link, onProgress: { seen in
            progress.withLock { $0.append(seen) }
        })
        guard case .completed(let summary) = final else {
            Issue.record("Expected completed, got \(final)")
            return
        }
        let times = summary.history.records.map(\.time)
        #expect(summary.progress.read == 32)
        #expect(summary.progress.newest == times.max())
        #expect(summary.progress.oldest == times.min())
        #expect(progress.withLock { $0.map(\.read) } == [20, 25, 28, 32])
        #expect(summary.newRecords.count == 32)
        #expect(summary.newRecords.map(\.id) == summary.newRecords.map(\.id).sorted())

        let again = await importer.run(link: SignalFixtures.link, archive: summary.history)
        guard case .completed(let second) = again else {
            Issue.record("Expected completed, got \(again)")
            return
        }
        #expect(second.newRecords.isEmpty)
        #expect(second.progress.read > 0)
    }

    @Test func keepsSixMonthsInTheServerZone() {
        #expect(SignalSearchImporter.keptSince(SignalFixtures.now, on: .america)
            == ISO8601DateFormatter().date(from: "2026-06-04T09:41:00-05:00"))
        #expect(SignalSearchImporter.keptSince(ISO8601DateFormatter().date(from: "2026-08-31T12:00:00Z")!, on: .asia)
            == ISO8601DateFormatter().date(from: "2026-02-28T12:00:00Z"))
    }

    @Test func archiveKeepsPullsTheServerHasPurged() async throws {
        let purged = PullRecord(id: PullID(rawValue: 1_690_000_000_000_000_001), channel: .exclusive, itemID: 1261,
                                name: "\u{4a}ane", kind: .agent, rarity: .s, time: Date(timeIntervalSince1970: 1_690_000_000))
        let probe = ImportProbe { _ in SignalFixtures.empty }
        guard case .completed(let summary) = await probe.run(archive: PullHistory(records: [purged])) else {
            Issue.record("Expected completed, got \(probe.seen)")
            return
        }
        #expect(summary.history.records == [purged])
        #expect(summary.addedCount == 0)
    }

    @Test func noRowsAnywhereIsAnEmptyHistory() async {
        let probe = ImportProbe { _ in SignalFixtures.empty }
        #expect(await probe.run() == .failed(.emptyHistory))
        #expect(probe.server.requests.count == 5)
    }

    @Test func mainlandUIDCannotBeImportedThroughAGlobalLink() async {
        let probe = ImportProbe { _ in
            .json(200, Data("""
            {"retcode":0,"data":{"list":[
                {"uid":"10000042","id":"1732150931000089742","item_id":"1091",
                 "name":"Miyabi","rank_type":"4","time":"2026-11-20 18:48:11"}
            ]}}
            """.utf8))
        }
        #expect(await probe.run() == .failed(.unsupportedServer))
        #expect(probe.server.requests.count == 1)
    }

    @Test func expiredAuthkeyFailsDuringValidation() async {
        let probe = ImportProbe { _ in SignalFixtures.reply("retcode-authkey-timeout") }
        #expect(await probe.run() == .failed(.expiredAuthkey))
        #expect(probe.seen == [.validating, .failed(.expiredAuthkey)])
        #expect(probe.server.requests.count == 1)
    }

    @Test func differentAccountStopsAfterTheFirstIdentityCheck() async throws {
        let probe = ImportProbe(SignalFixtures.history)
        let selected = try #require(GameUID(rawValue: "1300000001"))
        let imported = try #require(GameUID(rawValue: "1000000042"))
        #expect(await probe.run(selectedUID: selected) == .failed(.differentAccount(imported)))
        #expect(probe.server.requests.count == 1)
    }

    @Test func oversizedServerPagesAreRejectedBeforePaging() async throws {
        let row = """
        {"uid":"\(StoreFixtures.uid.rawValue)","id":"1732150931000089742","item_id":"12001",
         "name":"Lunar","rank_type":"2","time":"2026-11-20 18:48:11"}
        """
        let rows = Array(repeating: row, count: SignalSearchImporter.pageSize + 1).joined(separator: ",")
        let probe = ImportProbe { _ in .json(#"{"retcode":0,"data":{"list":[\#(rows)]}}"#) }
        #expect(await probe.run() == .failed(.unexpectedResponse(retcode: nil)))
        #expect(probe.server.requests.count == 1)
    }

    @Test func aMultiPullRowCannotBeCountedAsOneTowardsPity() async {
        let probe = ImportProbe { request in
            guard request.query("real_gacha_type") == "2" else { return SignalFixtures.empty }
            return .json("""
                {"retcode":0,"data":{"list":[
                    {"uid":"1000000042","id":"1732150931000089742","item_id":"12001","count":"10",
                     "name":"Lunar","rank_type":"2","time":"2026-11-20 18:48:11"}
                ]}}
                """)
        }
        #expect(await probe.run() == .failed(.unexpectedResponse(retcode: 0)))
    }

    @Test func rateLimitsDoNotRequireASuccessfulLogPayload() async {
        let http = ImportProbe { _ in .json("{}", status: 429) }
        let api = ImportProbe { _ in .json(#"{"retcode":-110,"data":{}}"#) }
        #expect(await http.run() == .failed(.rateLimited))
        #expect(await api.run() == .failed(.rateLimited))
    }

    @Test func rateLimitMidImportFailsWithoutMergingHalfAChannel() async {
        let probe = ImportProbe { request in
            request.query("end_id") == SignalFixtures.exclusivePage2EndID
                ? SignalFixtures.reply("retcode-visit-too-frequently") : SignalFixtures.history(request)
        }
        #expect(await probe.run() == .failed(.rateLimited))
        #expect(probe.seen.suffix(2) == [.fetching(channel: .exclusive, page: 2, importedCount: 20), .failed(.rateLimited)])
    }

    @Test func invalidAuthkeyReadsAsAnInvalidLink() async {
        let probe = ImportProbe { _ in SignalFixtures.reply("retcode-authkey-error") }
        #expect(await probe.run() == .failed(.invalidURL))
    }

    @Test func badLinkFailsWithoutAnyRequest() async {
        let probe = ImportProbe(SignalFixtures.history)
        #expect(await probe.run("https://example.test/?authkey=abc") == .failed(.invalidURL))
        #expect(probe.seen == [.failed(.invalidURL)])
        #expect(probe.server.requests.isEmpty)
    }

    @Test func offlineIsANetworkFailure() async {
        let probe = ImportProbe { request in
            request.query("real_gacha_type") == "3" ? .failure(.notConnectedToInternet) : SignalFixtures.history(request)
        }
        #expect(await probe.run() == .failed(.network))
    }

    @Test func unknownRetcodesAndBrokenBodiesStayDistinct() async {
        let unknown = ImportProbe { _ in .json(#"{"retcode":-1,"message":"system busy","data":null}"#) }
        #expect(await unknown.run() == .failed(.unexpectedResponse(retcode: -1)))
        let serverError = ImportProbe { _ in .json("<html>", status: 502) }
        #expect(await serverError.run() == .failed(.unexpectedResponse(retcode: nil)))
    }

    @Test func cancellingWhileWaitingReturnsToIdle() async {
        let probe = ImportProbe(cancelOnSleep: 2, SignalFixtures.history)
        #expect(await probe.run() == .idle)
        #expect(probe.seen.suffix(2) == [.fetching(channel: .exclusive, page: 2, importedCount: 20), .idle])
        #expect(probe.server.requests.count == 2)
    }
}

struct SignalImportRunTests {
    static let link = SignalSearchLink(pasted: SignalFixtures.link)!

    static func page(_ count: Int, startingAt first: UInt64, on channel: SignalChannel = .exclusive) -> SignalLogPage {
        let records = (0..<UInt64(count)).map { offset in
            PullRecord(id: PullID(rawValue: first - offset), channel: channel, itemID: 12001, name: "W", kind: .wEngine,
                       rarity: .b, time: SignalFixtures.now)
        }
        return SignalLogPage(uid: GameUID(rawValue: "1000000042"), records: records, receivedAt: SignalFixtures.now)
    }

    func fetching(_ channel: SignalChannel, page: Int = 1, count: Int = 0, archive: PullHistory = PullHistory(),
                  archiveSyncedAt: Date? = nil) -> SignalImportRun {
        var run = SignalImportRun(archive: archive, archiveSyncedAt: archiveSyncedAt)
            .applying(.youPasteLink(Self.link)).applying(.linkAccepted(nil))
        for next in SignalChannel.importOrder.prefix(while: { $0 != channel }) {
            run = run.applying(.pageArrived(Self.page(0, startingAt: 1, on: next)))
        }
        return run
    }

    @Test func pastingMovesIdleToValidatingOrFailure() {
        let idle = SignalImportRun(archive: PullHistory())
        #expect(idle.applying(.youPasteLink(Self.link)).state == .validating)
        #expect(idle.applying(.youPasteBadLink).state == .failed(.invalidURL))
    }

    @Test func acceptedLinkStartsAtTheFirstExclusivePage() {
        let validating = SignalImportRun(archive: PullHistory()).applying(.youPasteLink(Self.link))
        #expect(validating.applying(.linkAccepted(nil)).state == .fetching(channel: .exclusive, page: 1, importedCount: 0))
    }

    @Test(arguments: [SignalSearchImporter.ImportError.invalidURL, .expiredAuthkey, .rateLimited, .network])
    func refusalsFailFromValidatingAndFetching(error: SignalSearchImporter.ImportError) {
        let validating = SignalImportRun(archive: PullHistory()).applying(.youPasteLink(Self.link))
        #expect(validating.applying(.serverRefused(error)).state == .failed(error))
        #expect(fetching(.stable).applying(.serverRefused(error)).state == .failed(error))
    }

    @Test func cancelReturnsToIdleFromValidatingAndFetching() {
        let validating = SignalImportRun(archive: PullHistory()).applying(.youPasteLink(Self.link))
        #expect(validating.applying(.youCancel).state == .idle)
        let mid = fetching(.exclusive).applying(.pageArrived(Self.page(20, startingAt: 900)))
        let cancelled = mid.applying(.youCancel)
        #expect(cancelled.state == .idle)
        #expect(cancelled.cursor == nil)
    }

    @Test func fullPageAsksForTheNextPageFromItsLastID() {
        let run = fetching(.exclusive).applying(.pageArrived(Self.page(20, startingAt: 900)))
        #expect(run.state == .fetching(channel: .exclusive, page: 2, importedCount: 20))
        #expect(run.cursor == PullID(rawValue: 881))
    }

    @Test func repeatingAnIdenticalPageAdvancesToTheNextChannel() async throws {
        let probe = ImportProbe(cancelOnSleep: 8) { request in
            request.query("real_gacha_type") == "2" ? SignalFixtures.exclusive1 : SignalFixtures.history(request)
        }
        guard case .completed(let summary) = await probe.run() else {
            Issue.record("Repeating the exclusive page prevented completion: \(probe.seen)")
            return
        }
        #expect(summary.added[.exclusive] == 20)
        #expect(summary.added[.wEngine] == 3)
        #expect(summary.added[.stable] == 4)
        #expect(summary.truncatedChannels == [.exclusive])
    }

    @Test func aCursorCycleKeepsFreshRowsAndResetsForTheNextChannel() {
        let run = fetching(.exclusive)
            .applying(.pageArrived(Self.page(20, startingAt: 900)))
            .applying(.pageArrived(Self.page(20, startingAt: 880)))
        let fresh = Self.page(19, startingAt: 860)
        let repeatCursor = Self.page(1, startingAt: 881)
        let cycle = SignalLogPage(uid: fresh.uid, records: fresh.records + repeatCursor.records,
                                  receivedAt: fresh.receivedAt)

        let next = run.applying(.pageArrived(cycle))
        #expect(next.state == .fetching(channel: .wEngine, page: 1, importedCount: 59))
        #expect(next.cursor == nil)
        let secondChannel = Self.page(20, startingAt: 919, on: .wEngine)
        let repeatedID = Self.page(1, startingAt: 881, on: .wEngine)
        let page = SignalLogPage(uid: secondChannel.uid, records: Array(secondChannel.records.prefix(19)) + repeatedID.records,
                                 receivedAt: secondChannel.receivedAt)
        let advanced = next.applying(.pageArrived(page))
        #expect(advanced.state == .fetching(channel: .wEngine, page: 2, importedCount: 78))
        #expect(advanced.cursor == PullID(rawValue: 881))

        let completed = advanced
            .applying(.pageArrived(Self.page(0, startingAt: 1, on: .wEngine)))
            .applying(.pageArrived(Self.page(0, startingAt: 1, on: .stable)))
            .applying(.pageArrived(Self.page(0, startingAt: 1, on: .bangboo)))
        guard case .completed(let summary) = completed.state else {
            Issue.record("Expected completed, got \(completed.state)")
            return
        }
        #expect(summary.truncatedChannels == [.exclusive])
    }

    @Test func continuouslyChangingCursorsStillEndAtTheChannelPageLimit() {
        var run = fetching(.exclusive)
        for page in 0..<500 {
            run = run.applying(.pageArrived(Self.page(20, startingAt: 10_000 - UInt64(page * 20))))
        }
        #expect(run.state == .fetching(channel: .wEngine, page: 1, importedCount: 10_000))
        #expect(run.cursor == nil)

        for channel in SignalChannel.importOrder.dropFirst() {
            run = run.applying(.pageArrived(Self.page(0, startingAt: 1, on: channel)))
        }
        guard case .completed(let summary) = run.state else {
            Issue.record("Expected completed, got \(run.state)")
            return
        }
        #expect(summary.truncatedChannels == [.exclusive])
    }

    @Test func endingOnPage500WithAShortOrSyncedPageIsNotTruncated() {
        var shortEnding = fetching(.exclusive)
        for page in 0..<499 {
            shortEnding = shortEnding.applying(.pageArrived(Self.page(20, startingAt: 10_000 - UInt64(page * 20))))
        }
        shortEnding = shortEnding.applying(.pageArrived(Self.page(19, startingAt: 20)))
        for channel in SignalChannel.importOrder.dropFirst() {
            shortEnding = shortEnding.applying(.pageArrived(Self.page(0, startingAt: 1, on: channel)))
        }
        guard case .completed(let shortSummary) = shortEnding.state else {
            Issue.record("Expected completed, got \(shortEnding.state)")
            return
        }
        #expect(shortSummary.truncatedChannels.isEmpty)

        let syncedRecord = PullRecord(id: PullID(rawValue: 1), channel: .exclusive, itemID: 12001, name: "W",
                                      kind: .wEngine, rarity: .b, time: SignalFixtures.now)
        let sRank = PullRecord(id: PullID(rawValue: 10_000), channel: .exclusive, itemID: 1141, name: "Lycaon",
                               kind: .agent, rarity: .s, time: SignalFixtures.now)
        let firstRest = Self.page(19, startingAt: 9_999)
        let firstPage = SignalLogPage(uid: firstRest.uid, records: [sRank] + firstRest.records,
                                      receivedAt: firstRest.receivedAt)
        var syncedEnding = fetching(.exclusive, archive: PullHistory(records: [syncedRecord]),
                                    archiveSyncedAt: SignalFixtures.now.addingTimeInterval(3600))
            .applying(.pageArrived(firstPage))
        for page in 1..<499 {
            syncedEnding = syncedEnding.applying(.pageArrived(Self.page(20, startingAt: 10_000 - UInt64(page * 20))))
        }
        let finalPage = Self.page(20, startingAt: 20)
        syncedEnding = syncedEnding.applying(.pageArrived(finalPage))
        for channel in SignalChannel.importOrder.dropFirst() {
            syncedEnding = syncedEnding.applying(.pageArrived(Self.page(0, startingAt: 1, on: channel)))
        }
        guard case .completed(let syncedSummary) = syncedEnding.state else {
            Issue.record("Expected completed, got \(syncedEnding.state)")
            return
        }
        #expect(syncedSummary.truncatedChannels.isEmpty)
    }

    @Test func contradictoryRowsCannotVerifyAnSRank() {
        let page = Self.page(1, startingAt: 900)
        let reset = PullRecord(id: PullID(rawValue: 900), channel: .exclusive, itemID: 1141, name: "Lycaon",
                               kind: .agent, rarity: .s, time: page.receivedAt)
        let conflict = SignalLogPage(uid: page.uid, records: [reset] + page.records, receivedAt: page.receivedAt)
        let run = fetching(.exclusive).applying(.pageArrived(conflict))
        #expect(run.state == .failed(.unexpectedResponse(retcode: 0)))
    }

    @Test func shortPageEndsTheChannel() {
        let run = fetching(.exclusive).applying(.pageArrived(Self.page(7, startingAt: 900)))
        #expect(run.state == .fetching(channel: .wEngine, page: 1, importedCount: 7))
        #expect(run.cursor == nil)
    }

    @Test(arguments: [(3599.0, SignalSearchImporter.State.fetching(channel: .exclusive, page: 2, importedCount: 0)),
                      (3600.0, .fetching(channel: .wEngine, page: 1, importedCount: 0))])
    func aSavedPullEndsTheChannelOnlyAnHourBeforeTheLastSync(age: TimeInterval, next: SignalSearchImporter.State) {
        let sRank = PullRecord(id: PullID(rawValue: 901), channel: .exclusive, itemID: 1141, name: "Lycaon",
                               kind: .agent, rarity: .s, time: SignalFixtures.now)
        let rest = Self.page(19, startingAt: 900)
        let page = SignalLogPage(uid: rest.uid, records: [sRank] + rest.records, receivedAt: rest.receivedAt)
        let run = fetching(.exclusive, archive: PullHistory(records: page.records),
                           archiveSyncedAt: SignalFixtures.now.addingTimeInterval(age))
        #expect(run.applying(.pageArrived(page)).state == next)
    }

    @Test func overlapDoesNotEndTheReadBeforePityCanBeVerified() throws {
        let first = Self.page(20, startingAt: 900)
        let last = PullRecord(id: PullID(rawValue: 880), channel: .exclusive, itemID: 1141, name: "Lycaon",
                              kind: .agent, rarity: .s, time: SignalFixtures.now)
        let archive = PullHistory(records: Array(first.records.suffix(5)) + [last])
        var run = fetching(.exclusive, archive: archive, archiveSyncedAt: SignalFixtures.now.addingTimeInterval(3600))
            .applying(.pageArrived(first))
        #expect(run.state == .fetching(channel: .exclusive, page: 2, importedCount: 15))
        let second = SignalLogPage(uid: first.uid, records: [last], receivedAt: SignalFixtures.now)
        run = run.applying(.pageArrived(second))
        for channel in SignalChannel.importOrder.dropFirst() {
            run = run.applying(.pageArrived(Self.page(0, startingAt: 1, on: channel)))
        }
        guard case .completed(let summary) = run.state else {
            Issue.record("Expected a completed import")
            return
        }
        let uid = try #require(summary.uid)
        var store = PullHistoryStore()
        store.merge(summary.history.records, for: uid)
        let pool = StandardPool(agents: [AgentID(1141)], wEngines: [])
        #expect(store.verifiedPity(on: .exclusive, for: uid, standardPool: pool) == nil)
        store.recordImport(for: uid, at: summary.importedAt, pityEvidence: summary.pityEvidence)
        #expect(store.verifiedPity(on: .exclusive, for: uid, standardPool: pool) == GachaPity(pulls: 20, guaranteed: true))
        #expect(store.verifiedPity(on: .exclusive, for: uid, standardPool: .none) == nil)
        #expect(store.verifiedPity(on: .stable, for: uid, standardPool: pool) == nil)
        store.merge(Self.page(1, startingAt: 901).records, for: uid)
        #expect(store.verifiedPity(on: .exclusive, for: uid, standardPool: pool) == nil)
    }

    @Test(arguments: [(12001, 3600.0, true), (12002, 0.0, false)])
    func aPullSavedDifferentlyLeavesOnlyItsOwnChannelUnverified(savedItem: Int, timeShift: TimeInterval,
                                                                isVerified: Bool) throws {
        let saved = PullRecord(id: PullID(rawValue: 890), channel: .exclusive, itemID: savedItem, name: "W",
                               kind: .wEngine, rarity: .b, time: SignalFixtures.now.addingTimeInterval(timeShift))
        func sRank(_ id: UInt64, _ item: Int, _ kind: PullItemKind, on channel: SignalChannel) -> SignalLogPage {
            let record = PullRecord(id: PullID(rawValue: id), channel: channel, itemID: item, name: "S", kind: kind,
                                    rarity: .s, time: SignalFixtures.now)
            return SignalLogPage(uid: GameUID(rawValue: "1000000042"), records: [record], receivedAt: SignalFixtures.now)
        }
        let run = fetching(.exclusive, archive: PullHistory(records: [saved]))
            .applying(.pageArrived(Self.page(20, startingAt: 900)))
            .applying(.pageArrived(sRank(880, 1141, .agent, on: .exclusive)))
            .applying(.pageArrived(sRank(700, 14102, .wEngine, on: .wEngine)))
            .applying(.pageArrived(Self.page(0, startingAt: 1, on: .stable)))
            .applying(.pageArrived(Self.page(0, startingAt: 1, on: .bangboo)))
        guard case .completed(let summary) = run.state else {
            Issue.record("Expected a completed import, got \(run.state)")
            return
        }
        let uid = try #require(summary.uid)
        var store = PullHistoryStore()
        store.merge(summary.history.records, for: uid)
        store.recordImport(for: uid, at: summary.importedAt, pityEvidence: summary.pityEvidence)
        let pool = StandardPool(agents: [AgentID(1141)], wEngines: [14102])
        #expect(store.verifiedPity(on: .exclusive, for: uid, standardPool: pool)
            == (isVerified ? GachaPity(pulls: 20, guaranteed: true) : nil))
        #expect(store.verifiedPity(on: .wEngine, for: uid, standardPool: pool) == GachaPity(pulls: 0, guaranteed: true))
    }

    /// HoYo serves six months of pulls, so the S-rank that opened a quiet channel's streak ages out between imports.
    @Test(arguments: [(150, true), (200, false)])
    func aQuietChannelStaysVerifiedWhileImportsOverlap(daysLater: Int, isVerified: Bool) throws {
        let uid = StoreFixtures.uid
        let sRank = PullRecord(id: PullID(rawValue: 880), channel: .wEngine, itemID: 14102, name: "S", kind: .wEngine,
                               rarity: .s, time: SignalFixtures.now)
        let streak = Self.page(3, startingAt: 890, on: .wEngine).records + [sRank]
        var store = PullHistoryStore()
        for (rows, days) in [(streak, 0), ([], daysLater)] {
            let page = SignalLogPage(uid: uid, records: rows,
                                     receivedAt: SignalFixtures.now.addingTimeInterval(Double(days) * 86_400))
            let end = SignalLogPage(uid: uid, records: [], receivedAt: page.receivedAt)
            let run = fetching(.wEngine, archive: store.history(of: uid), archiveSyncedAt: store.lastSyncedAt(for: uid))
                .applying(.pageArrived(page)).applying(.pageArrived(end)).applying(.pageArrived(end))
            guard case .completed(let summary) = run.state else {
                Issue.record("Expected a completed import, got \(run.state)")
                return
            }
            store.merge(summary.newRecords, for: uid)
            store.recordImport(for: uid, at: summary.importedAt, pityEvidence: summary.pityEvidence)
        }

        #expect(store.history(of: uid).records.count == 4)
        let pool = StandardPool(agents: [], wEngines: [14102])
        #expect(store.verifiedPity(on: .wEngine, for: uid, standardPool: pool)
            == (isVerified ? GachaPity(pulls: 3, guaranteed: true) : nil))
        let extra = Self.page(1, startingAt: 885, on: .wEngine).records
        #expect(store.conflicts(with: extra, for: uid) == isVerified)
    }

    @Test func lastChannelEndingCompletesOrReportsEmpty() {
        let empty = fetching(.bangboo).applying(.pageArrived(Self.page(0, startingAt: 1, on: .bangboo)))
        #expect(empty.state == .failed(.emptyHistory))
        let some = fetching(.bangboo).applying(.pageArrived(Self.page(2, startingAt: 50, on: .bangboo)))
        guard case .completed(let summary) = some.state else {
            Issue.record("Expected completed, got \(some.state)")
            return
        }
        #expect(summary.added == [.exclusive: 0, .wEngine: 0, .stable: 0, .bangboo: 2])
        #expect(summary.history.records.map(\.id.rawValue) == [49, 50])
    }

    @Test func eventsOutsideTheirStateChangeNothing() {
        let idle = SignalImportRun(archive: PullHistory())
        #expect(idle.applying(.linkAccepted(nil)).state == .idle)
        #expect(idle.applying(.pageArrived(Self.page(3, startingAt: 10))).state == .idle)
        let failed = idle.applying(.youPasteBadLink)
        #expect(failed.applying(.youPasteLink(Self.link)).state == .failed(.invalidURL))
        #expect(failed.applying(.youCancel).state == .failed(.invalidURL))
    }
}
