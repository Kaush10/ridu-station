import Foundation
import Testing
@testable import StationCore

struct UIGFPullImportTests {
    private static let now = instant("2026-12-04T14:41:00Z")
    private static let america = GameUID(rawValue: "1000000042")!
    private static let europe = GameUID(rawValue: "1500000042")!
    private static let pullID = "1795218491000097742"

    private static func instant(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    private static func row(_ changes: [String: Any] = [:], without missing: String? = nil) -> [String: Any] {
        var row: [String: Any] = ["id": pullID, "gacha_id": "0", "gacha_type": "2", "item_id": "1091", "count": "1",
                                  "time": "2026-11-20 18:48:11", "name": "Miyabi", "item_type": "Agents",
                                  "rank_type": "4"]
        row.merge(changes) { $1 }
        if let missing { row[missing] = nil }
        return row
    }

    private static func account(uid: Any = "1000000042", timezone: Any = -5,
                                _ rows: [[String: Any]]) -> [String: Any] {
        ["uid": uid, "timezone": timezone, "lang": "en-us", "list": rows]
    }

    private static func file(version: String = "v4.0", _ accounts: [[String: Any]]) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "info": ["export_timestamp": "1796400000", "export_app": "Test", "export_app_version": "1", "version": version],
            "nap": accounts,
        ])
    }

    private static func read(_ data: Data, selected: GameUID? = nil,
                             archive: PullHistory = PullHistory()) throws -> SignalSearchImporter.Summary {
        try UIGFPullImport.read(data, selected: selected, archive: archive, now: now)
    }

    private static func failure(_ data: Data, selected: GameUID? = nil,
                                archive: PullHistory = PullHistory()) -> UIGFPullImport.ImportError? {
        #expect(throws: UIGFPullImport.ImportError.self) {
            try read(data, selected: selected, archive: archive)
        }
    }

    @Test func malformedMetadataCannotSlipThroughLargeExports() throws {
        let file = try Self.file([Self.account([Self.row()])])
        let body = String(decoding: file.dropLast(), as: UTF8.self)
        let broken = Data((body + #","extra":[true,broken]}"#).utf8)
        #expect(Self.failure(broken) == .unreadable)
        #expect(Self.failure(broken + Data(repeating: 0x20, count: 1024)) == .unreadable)
    }

    @Test func anOlderClockDiscrepancyDoesNotBlockAnUnrelatedChannel() throws {
        let older = try Self.read(Self.file([Self.account([Self.row()])]))
        let next = Self.row(["id": "1795218491000097743", "time": "2026-11-20 18:48:10"])
        let newer = try Self.read(Self.file([Self.account([next])]))
        let saved = older.history.merging(newer.newRecords)
        let stable = Self.row(["id": "1795218491000097744", "gacha_type": "1"])
        let result = try Self.read(Self.file([Self.account([stable])]), archive: saved)
        #expect(result.newRecords.map(\.channel) == [.stable])
    }

    @Test func aSaveDuringPreviewCanIntroduceAChronologyConflict() throws {
        let preview = try Self.read(Self.file([Self.account([Self.row()])]))
        let laterID = Self.row(["id": "1795218491000097743", "time": "2026-11-20 18:48:10"])
        var store = PullHistoryStore()
        store.merge(try Self.read(Self.file([Self.account([laterID])])).newRecords, for: Self.america)
        #expect(store.conflicts(with: preview.newRecords, for: Self.america))
    }

    @Test func aBackfillCannotReverseTheSavedChannelClock() throws {
        let saved = try Self.read(Self.file([Self.account([Self.row()])])).history
        let next = Self.row(["id": "1795218491000097743", "time": "2026-11-20 18:48:10"])
        let data = try Self.file([Self.account([next])])
        #expect(Self.failure(data, archive: saved) == .conflictsWithSavedPulls)
    }

    @Test(arguments: [("rank_type", "04", UIGFPullImport.ImportError.damagedPulls),
                      ("gacha_type", "0102", .unsupportedChannel)])
    func largeExportsKeepTheSameWireCodesAsSmallExports(key: String, code: String,
                                                        expected: UIGFPullImport.ImportError) throws {
        let data = try Self.file([Self.account([Self.row(), Self.row([key: code, "id": "1795218491000097743"])])])
        #expect(Self.failure(data) == expected)
        #expect(Self.failure(data + Data(repeating: 0x20, count: 1024)) == expected)
    }

    @Test func repeatedAccountFieldsCannotShiftPullsToAnotherTimeZone() throws {
        let list = try JSONSerialization.data(withJSONObject: [Self.row()])
        let data = Data("""
        {"info":{"version":"v4.0"},"nap":[{"uid":"1000000042","timezone":-5,"timezone":8,
         "list":\(String(decoding: list, as: UTF8.self))}]}
        """.utf8)
        let large = data + Data(repeating: 0x20, count: 1024)
        #expect(try Self.read(large).newRecords == Self.read(data).newRecords)
    }

    @Test func readsAStarwardExportAcrossEveryChannel() throws {
        let summary = try Self.read(Fixture.data("Pulls/uigf-v4-starward.json"), selected: Self.america)
        #expect(summary.uid == Self.america)
        #expect(summary.importedAt == Self.now)
        #expect(summary.added == [.exclusive: 3, .wEngine: 3, .stable: 1, .bangboo: 1])
        #expect(summary.history.records == summary.newRecords)
        #expect(summary.newRecords.map(\.rarity) == [.b, .s, .a, .b, .s, .a, .b, .a])
        #expect(summary.newRecords.map(\.kind)
            == [.wEngine, .wEngine, .wEngine, .wEngine, .agent, .wEngine, .wEngine, .bangboo])
        // Starward writes time zone 0, but 18:48 is America server time.
        #expect(summary.newRecords[4] == PullRecord(id: PullID(rawValue: 1_795_218_491_000_097_742), channel: .exclusive,
                                                    itemID: 1091, name: "Miyabi", kind: .agent, rarity: .s,
                                                    time: Self.instant("2026-11-20T23:48:11Z")))
        #expect(summary.progress.read == 8)
        #expect(summary.progress.oldest == Self.instant("2026-11-20T02:28:45Z"))
        #expect(summary.progress.newest == Self.instant("2026-11-22T13:16:04Z"))
    }

    @Test func aFileNeverVerifiesPity() throws {
        let summary = try Self.read(Fixture.data("Pulls/uigf-v4-starward.json"))
        #expect(summary.pityEvidence.isEmpty)
        var store = PullHistoryStore()
        store.merge(summary.newRecords, for: Self.america)
        let pool = StandardPool(agents: [AgentID(1021)], wEngines: [14102])
        for channel in SignalChannel.allCases {
            #expect(store.verifiedPity(on: channel, for: Self.america, standardPool: pool) == nil)
        }
    }

    /// An off-banner S-rank and ten pulls after it, read from HoYo one second apart.
    private static func servedStore() throws -> PullHistoryStore {
        let sRank = PullRecord(id: PullID(pullID)!, channel: .exclusive, itemID: 1021, name: "Nekomata", kind: .agent,
                               rarity: .s, time: instant("2026-11-20T23:48:11Z"))
        let later = (1...10).map { offset in
            PullRecord(id: PullID(rawValue: sRank.id.rawValue + UInt64(offset) * 1000), channel: .exclusive,
                       itemID: 12001, name: "Lunar", kind: .wEngine, rarity: .b,
                       time: sRank.time.addingTimeInterval(Double(offset)))
        }
        var run = SignalImportRun(archive: PullHistory()).applying(.youPasteLink(SignalImportRunTests.link))
            .applying(.linkAccepted(america))
            .applying(.pageArrived(SignalLogPage(uid: america, records: Array(([sRank] + later).reversed()),
                                                 receivedAt: now)))
        for channel in SignalChannel.importOrder.dropFirst() {
            run = run.applying(.pageArrived(SignalImportRunTests.page(0, startingAt: 1, on: channel)))
        }
        guard case .completed(let summary) = run.state else { throw UIGFPullImport.ImportError.unreadable }
        var store = PullHistoryStore()
        store.merge(summary.newRecords, for: america)
        store.recordImport(for: america, at: summary.importedAt, pityEvidence: summary.pityEvidence)
        return store
    }

    @Test(arguments: [("1795218491000097743", "12001", "2"), ("1795218491000103242", "1091", "4"),
                      ("1795218491000107741", "12001", "2")])
    func aPullInsideAServedStreakConflicts(id: String, itemID: String, rank: String) throws {
        let store = try Self.servedStore()
        let older = Self.row(["id": "1795218491000096742", "item_id": "12001", "rank_type": "2",
                              "time": "2026-11-20 18:48:10"])
        // Keep the extra row between its neighbors in time so only the verified streak rules it out.
        let offset = (try #require(UInt64(id)) - UInt64(Self.pullID)!) / 1000
        let extra = Self.row(["id": id, "item_id": itemID, "rank_type": rank, "time": "2026-11-20 18:48:\(11 + offset)"])
        let summary = try Self.read(Self.file([Self.account([older, extra])]), archive: store.history(of: Self.america))
        #expect(store.conflicts(with: summary.newRecords, for: Self.america))
        #expect(!store.conflicts(with: summary.newRecords, for: Self.europe))
    }

    @Test func pullsOutsideAServedStreakAreKept() throws {
        var store = try Self.servedStore()
        let pool = StandardPool(agents: [AgentID(1021)], wEngines: [])
        let verified = GachaPity(pulls: 10, guaranteed: true)
        #expect(store.verifiedPity(on: .exclusive, for: Self.america, standardPool: pool) == verified)
        let lunar: [String: Any] = ["item_id": "12001", "rank_type": "2"]
        func add(_ changes: [String: Any]) throws -> Int {
            let data = try Self.file([Self.account([Self.row(lunar.merging(changes) { $1 })])])
            let summary = try Self.read(data, archive: store.history(of: Self.america))
            #expect(!store.conflicts(with: summary.newRecords, for: Self.america))
            return store.merge(summary.newRecords, for: Self.america)
        }

        let older = try add(["id": "1795218491000096742", "time": "2026-11-20 18:48:10"])
        let otherChannel = try add(["id": "1795218491000103242", "gacha_type": "3", "time": "2026-11-20 18:48:16"])
        #expect(older == 1 && otherChannel == 1)
        #expect(store.verifiedPity(on: .exclusive, for: Self.america, standardPool: pool) == verified)
        let newer = try add(["id": "1795218491000117742", "time": "2026-11-20 18:48:31"])
        #expect(newer == 1)
        #expect(store.verifiedPity(on: .exclusive, for: Self.america, standardPool: pool) == nil)
    }

    @Test func savedPullsConflictOnlyWhenTheyDisagree() throws {
        let store = try Self.servedStore()
        let same = try Self.read(Self.file([Self.account([Self.row(["item_id": "1021"])])])).newRecords
        let changed = try Self.read(Self.file([Self.account([Self.row()])])).newRecords
        #expect(!store.conflicts(with: same, for: Self.america))
        #expect(store.conflicts(with: changed, for: Self.america))
    }

    @Test func importingTheSameFileAgainAddsNothing() throws {
        let data = try Fixture.data("Pulls/uigf-v4-starward.json")
        let first = try Self.read(data)
        let second = try Self.read(data, archive: first.history)
        #expect(second.addedCount == 0)
        #expect(second.newRecords.isEmpty)
        #expect(second.history == first.history)
        #expect(second.progress.read == 8)
    }

    @Test func keepsSavedPullsTheFileLacksAndTheirNames() throws {
        let older = PullRecord(id: PullID(rawValue: 1_790_000_000_000_000_001), channel: .exclusive, itemID: 1261,
                               name: "Saved", kind: .agent, rarity: .s, time: Date(timeIntervalSince1970: 1_790_000_000))
        let same = PullRecord(id: PullID(Self.pullID)!, channel: .exclusive, itemID: 1091, name: "星見雅", kind: .agent,
                              rarity: .s, time: Self.instant("2026-11-20T23:48:11Z"))
        let next = Self.row(["id": "1795218491000098742", "item_id": "12001", "rank_type": "2", "name": "Lunar"])
        let summary = try Self.read(Self.file([Self.account([Self.row(), next])]),
                                    archive: PullHistory(records: [older, same]))
        #expect(summary.history.records.map(\.name) == ["Saved", "星見雅", "Lunar"])
        #expect(summary.newRecords.map(\.name) == ["Lunar"])
        #expect(summary.added == [.exclusive: 1, .wEngine: 0, .stable: 0, .bangboo: 0])
    }

    private static func backfill() throws -> (store: PullHistoryStore, file: Data, base: UInt64) {
        let base = PullID(pullID)!.rawValue
        let start = instant("2026-11-20T23:48:11Z")
        let saved = [1, 3, 4].map { (step: UInt64) in
            PullRecord(id: PullID(rawValue: base + step * 1000), channel: .exclusive, itemID: 12001, name: "月相",
                       kind: .wEngine, rarity: .b, time: start.addingTimeInterval(Double(step)))
        }
        let rows = [5, 0, 3, 2].map { (step: UInt64) in
            row(["id": String(base + step * 1000), "item_id": "12001", "rank_type": "2", "name": "Lunar",
                 "time": "2026-11-20 18:48:\(11 + step)"])
        }
        var store = PullHistoryStore()
        store.merge(saved, for: america)
        let data = try file([account(rows)])
        return (store, data, base)
    }

    @Test func backfillsBetweenSavedPullsAndKeepsTheirNames() throws {
        let (saved, data, base) = try Self.backfill()
        let summary = try Self.read(data, archive: saved.history(of: Self.america))
        let newIDs: [UInt64] = [base, base + 2000, base + 5000]
        let ids: [UInt64] = [base, base + 1000, base + 2000, base + 3000, base + 4000, base + 5000]
        #expect(summary.newRecords.map(\.id.rawValue) == newIDs)
        #expect(summary.history.records.map(\.id.rawValue) == ids)
        #expect(summary.history.records.map(\.name) == ["Lunar", "月相", "Lunar", "月相", "月相", "Lunar"])
        #expect(summary.added == [.exclusive: 3, .wEngine: 0, .stable: 0, .bangboo: 0])

        var store = saved
        #expect(!store.conflicts(with: summary.newRecords, for: Self.america))
        let added = store.merge(summary.newRecords, for: Self.america)
        #expect(added == 3)
        #expect(store.history(of: Self.america) == summary.history)
        #expect(store.history(of: Self.europe).isEmpty)
    }

    @Test func importingTheBackfillAgainAddsNothing() throws {
        let (saved, data, _) = try Self.backfill()
        let first = try Self.read(data, archive: saved.history(of: Self.america))
        var store = saved
        store.merge(first.newRecords, for: Self.america)
        let again = try Self.read(data, archive: store.history(of: Self.america))
        #expect(again.addedCount == 0)
        #expect(again.newRecords.isEmpty)
        #expect(again.history == store.history(of: Self.america))

        let before = store
        let added = store.merge(again.newRecords, for: Self.america)
        let renamed = before.history(of: Self.america).records.reversed().map {
            PullRecord(id: $0.id, channel: $0.channel, itemID: $0.itemID, name: "Lunar", kind: $0.kind,
                       rarity: $0.rarity, time: $0.time)
        }
        let addedAgain = store.merge(renamed, for: Self.america)
        #expect(added == 0)
        #expect(addedAgain == 0)
        #expect(store == before)
    }

    @Test func aSaveBetweenPreviewAndCommitIsKept() throws {
        let (saved, data, base) = try Self.backfill()
        let preview = try Self.read(data, archive: saved.history(of: Self.america))
        let time = Self.instant("2026-11-20T23:48:13Z")
        let localized = PullRecord(id: PullID(rawValue: base + 2000), channel: .exclusive, itemID: 12001,
                                   name: "月相", kind: .wEngine, rarity: .b, time: time)
        let unseen = PullRecord(id: PullID(rawValue: base + 2500), channel: .exclusive, itemID: 12001, name: "月相",
                                kind: .wEngine, rarity: .b, time: time)
        var store = saved
        store.merge([localized, unseen], for: Self.america)
        #expect(!store.conflicts(with: preview.newRecords, for: Self.america))
        let added = store.merge(preview.newRecords, for: Self.america)
        #expect(added == 2)
        let history = store.history(of: Self.america)
        let ids: [UInt64] = [base, base + 1000, base + 2000, base + 2500, base + 3000, base + 4000, base + 5000]
        #expect(history.records.map(\.id.rawValue) == ids)
        #expect(history.records[2].name == "月相")
        #expect(history != preview.history)

        var changed = saved
        changed.merge([PullRecord(id: localized.id, channel: .exclusive, itemID: 1091, name: "Miyabi", kind: .agent,
                                  rarity: .s, time: time)], for: Self.america)
        #expect(changed.conflicts(with: preview.newRecords, for: Self.america))
    }

    @Test(arguments: [(-5, "2026-11-20T23:48:11Z"), (0, "2026-11-20T23:48:11Z"), (8, "2026-11-20T10:48:11Z")])
    func readsTimesInTheFilesTimeZone(timezone: Int, expected: String) throws {
        let summary = try Self.read(Self.file([Self.account(timezone: timezone, [Self.row()])]))
        #expect(summary.newRecords.map(\.time) == [Self.instant(expected)])
    }

    @Test(arguments: [("1", SignalChannel.stable), ("2", .exclusive), ("3", .wEngine), ("5", .bangboo), ("1001", .stable),
                      ("2001", .exclusive), ("3001", .wEngine), ("5001", .bangboo)])
    func mapsEachChannel(type: String, channel: SignalChannel) throws {
        let summary = try Self.read(Self.file([Self.account([Self.row(["gacha_type": type])])]))
        #expect(summary.newRecords.map(\.channel) == [channel])
    }

    @Test func reportsRerunsWithoutCombiningIndependentPityCounts() throws {
        let reruns = [Self.row(["gacha_type": "102", "id": "1795218491000098742"]),
                      Self.row(["gacha_type": 103, "id": "1795218491000099842"])]
        let summary = try Self.read(Self.file([Self.account([Self.row()] + reruns)]))
        #expect(summary.skippedReruns == 2)
        #expect(summary.newRecords.map(\.channel) == [.exclusive])
        #expect(summary.pityEvidence.isEmpty)
        #expect(try Self.failure(Self.file([Self.account(reruns)])) == .unsupportedChannel)
    }

    @Test(arguments: ["4", "2002", "0"])
    func refusesChannelsWithUnknownPity(type: String) throws {
        let next = Self.row(["id": "1795218491000098742", "gacha_type": type])
        #expect(try Self.failure(Self.file([Self.account([Self.row(), next])])) == .unsupportedChannel)
    }

    @Test func acceptsTheFieldTypesOtherAppsWrite() throws {
        let numbers = Self.row(["gacha_type": 2, "item_id": 1091, "rank_type": 4, "count": 1])
        let emptyCount = Self.row(["id": "1795218491000098742", "count": ""])
        let noCount = Self.row(["id": "1795218491000099742"], without: "count")
        let summary = try Self.read(Self.file(version: "v4.1", [
            Self.account(uid: 1_000_000_042, timezone: "-5", [numbers, emptyCount, noCount]),
        ]))
        #expect(summary.uid == Self.america)
        #expect(summary.addedCount == 3)
    }

    @Test(arguments: ["id", "gacha_type", "item_id", "time", "name", "rank_type"])
    func refusesAPullWithAMissingDetail(field: String) throws {
        #expect(try Self.failure(Self.file([Self.account([Self.row(without: field)])])) == .damagedPulls)
    }

    @Test(arguments: [
        ("id", "12345"), ("id", "0000000000000000001"), ("id", "179521849100009774x"), ("id", "-795218491000097742"),
        ("item_id", "0"), ("item_id", "99"), ("rank_type", "5"), ("rank_type", "1"), ("name", "  "), ("count", "10"),
        ("time", ""), ("time", "2026-02-30 10:00:00"), ("time", "2023-01-01 00:00:00"), ("time", "2027-01-01 00:00:00"),
    ])
    func refusesAPullWithAnInvalidDetail(field: String, value: String) throws {
        #expect(try Self.failure(Self.file([Self.account([Self.row([field: value])])])) == .damagedPulls)
    }

    @Test func refusesANumericPullID() throws {
        let row = Self.row(["id": 1_795_218_491_000_097_742])
        #expect(try Self.failure(Self.file([Self.account([row])])) == .damagedPulls)
    }

    @Test(arguments: [15, -13, 1000])
    func refusesAnImpossibleTimeZone(timezone: Int) throws {
        #expect(try Self.failure(Self.file([Self.account(timezone: timezone, [Self.row()])])) == .damagedPulls)
    }

    @Test func readsOnlyTheSelectedAccount() throws {
        let other = Self.row(["id": "broken"])
        let data = try Self.file([Self.account([Self.row()]), Self.account(uid: "1500000042", timezone: 1, [other])])
        let summary = try Self.read(data, selected: Self.america)
        #expect(summary.uid == Self.america)
        #expect(summary.addedCount == 1)
        #expect(Self.failure(data) == .severalAccounts)
        #expect(Self.failure(data, selected: Self.europe) == .damagedPulls)
    }

    @Test func refusesAnotherAccountsFile() throws {
        let data = try Self.file([Self.account([Self.row()])])
        #expect(Self.failure(data, selected: Self.europe) == .differentAccount)
    }

    @Test(arguments: ["10000042", "", "2000000042"])
    func refusesAccountsOutsideTheGlobalServers(uid: String) throws {
        #expect(try Self.failure(Self.file([Self.account(uid: uid, [Self.row()])])) == .unsupportedServer)
    }

    @Test func malformedRowFieldsCannotSlipThroughDeduplication() throws {
        for change: [String: Any] in [["count": 1.5], ["uid": ["1000000042"]], ["name": 1091]] {
            let data = try Self.file([Self.account([Self.row(), Self.row(change)])])
            #expect(Self.failure(data) == .damagedPulls)
        }
    }

    @Test func refusesRowsFromAnotherAccount() throws {
        let data = try Self.file([Self.account([Self.row(["uid": "1500000042"])])])
        #expect(Self.failure(data) == .contradictoryPulls)
    }

    @Test func repeatedPullsCountOnceUnlessTheyDisagree() throws {
        let repeated = try Self.read(Self.file([Self.account([Self.row(), Self.row()]), Self.account([Self.row()])]))
        #expect(repeated.addedCount == 1)
        #expect(repeated.progress.read == 1)
        let changed = Self.row(["rank_type": "3"])
        #expect(try Self.failure(Self.file([Self.account([Self.row(), changed])])) == .contradictoryPulls)
    }

    @Test func refusesIDsThatRunAgainstTheClock() throws {
        let later = Self.row(["id": "1795218491000098742", "time": "2026-11-20 18:48:10"])
        #expect(try Self.failure(Self.file([Self.account([Self.row(), later])])) == .contradictoryPulls)
    }

    @Test(arguments: [("gacha_type", "3"), ("item_id", "1021"), ("rank_type", "3"), ("time", "2026-11-20 19:48:11")])
    func refusesAFileThatDisagreesWithSavedPulls(field: String, value: String) throws {
        let saved = try Self.read(Self.file([Self.account([Self.row()])])).history
        let data = try Self.file([Self.account([Self.row([field: value])])])
        #expect(Self.failure(data, archive: saved) == .conflictsWithSavedPulls)
    }

    @Test(arguments: ["v3.0", "v5.0", "4.0", "v4", "v4.0-beta"])
    func refusesOtherVersions(version: String) throws {
        #expect(try Self.failure(Self.file(version: version, [Self.account([Self.row()])])) == .unsupportedVersion)
    }

    @Test(arguments: [
        ("", UIGFPullImport.ImportError.unreadable),
        ("not json", .unreadable),
        ("[]", .unreadable),
        (#"{"info":{"version":"v4.0"},"nap":{}}"#, .unreadable),
        (#"{"info":{"version":"v4.0"},"nap":[{"uid":"1000000042","timezone":-5}]}"#, .unreadable),
        ("{}", .unsupportedVersion),
        (#"{"info":{"uid":"1000000042","uigf_version":"v3.0"},"list":[]}"#, .unsupportedVersion),
        (#"{"info":{"version":"v4.0"}}"#, .noPulls),
        (#"{"info":{"version":"v4.0"},"nap":null}"#, .noPulls),
        (#"{"info":{"version":"v4.0"},"nap":[{"uid":"1000000042","timezone":-5,"list":[]}]}"#, .noPulls),
    ])
    func refusesFilesWithoutReadablePulls(text: String, error: UIGFPullImport.ImportError) {
        #expect(Self.failure(Data(text.utf8)) == error)
    }

    @Test func aTruncatedExportImportsNothing() throws {
        let data = try Fixture.data("Pulls/uigf-v4-starward.json")
        #expect(Self.failure(data.prefix(data.count / 2)) == .unreadable)
    }

    @Test func boundsTheFileAndItsPulls() {
        #expect(Self.failure(Data(count: UIGFPullImport.maximumBytes + 1)) == .tooLarge)
        let rows = Array(repeating: "{}", count: UIGFPullImport.maximumPullsPerAccount + 1).joined(separator: ",")
        let text = #"{"info":{"version":"v4.0"},"nap":[{"uid":"1000000042","timezone":-5,"list":[\#(rows)]}]}"#
        #expect(Self.failure(Data(text.utf8)) == .tooLarge)
    }

    @Test(arguments: UIGFPullImport.ImportError.allCases)
    func messagesCarryNoPersonalData(error: UIGFPullImport.ImportError) {
        let message = (error as any Error).localizedDescription
        #expect(message == error.errorDescription)
        #expect(!message.contains("http") && !message.contains(/[0-9]{8}/))
    }
}
