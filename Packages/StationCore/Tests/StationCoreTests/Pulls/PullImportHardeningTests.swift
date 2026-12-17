import Foundation
import Testing
@testable import StationCore

struct PullImportHardeningTests {
    private static let now = ISO8601DateFormatter().date(from: "2026-12-04T14:41:00Z")!
    private static let america = GameUID(rawValue: "1000000042")!

    // MARK: - 50,000+ Pull UIGF Stress & Deduplication

    @Test func importsFiftyThousandPullsWithDuplicatesAndReimportsCleanly() throws {
        let uniqueCount = 50_000
        let duplicateCount = 500
        let baseID: UInt64 = 1_750_000_000_000_000_000
        let gachaTypes = ["2", "3", "1", "5"]

        var json = Data()
        json.reserveCapacity(8_500_000)
        json.append(contentsOf: #"{"info":{"version":"v4.0"},"nap":[{"uid":"1000000042","timezone":-5,"list":["#.utf8)

        func appendRow(index: Int, first: Bool) {
            if !first { json.append(0x2C) } // ','
            let channelIndex = index % 4
            let gachaType = gachaTypes[channelIndex]
            let isS = index.isMultiple(of: 80)
            let itemID = switch channelIndex {
            case 3: "54001"
            case 1: "12001"
            default: isS ? "1091" : "12001"
            }
            let rank = isS ? "4" : (index.isMultiple(of: 10) ? "3" : "2")
            let name = isS ? "Miyabi" : "Lunar"
            // Spread across valid calendar dates starting 2025-01-01, strictly monotonic.
            let dayOffset = index / 1000
            let month = 1 + (dayOffset / 28)
            let day = 1 + (dayOffset % 28)
            let secInDay = index % 1000
            let minute = secInDay / 60
            let second = secInDay % 60
            let time = String(format: "2025-%02d-%02d 00:%02d:%02d", month, day, minute, second)
            let row = """
            {"id":"\(baseID + UInt64(index))","gacha_type":"\(gachaType)","item_id":"\(itemID)","count":"1","time":"\(time)","name":"\(name)","rank_type":"\(rank)"}
            """
            json.append(contentsOf: row.utf8)
        }

        for index in 0..<uniqueCount {
            appendRow(index: index, first: index == 0)
        }
        // Append 500 exact duplicate rows interleaved from across the history.
        for dup in 0..<duplicateCount {
            appendRow(index: dup * 97, first: false)
        }
        json.append(contentsOf: #"]}]}"#.utf8)

        let summary = try UIGFPullImport.read(json, selected: Self.america, archive: PullHistory(), now: Self.now)
        #expect(summary.uid == Self.america)
        #expect(summary.addedCount == uniqueCount)
        #expect(summary.newRecords.count == uniqueCount)
        #expect(summary.history.records.count == uniqueCount)
        #expect(summary.progress.read == uniqueCount)
        #expect(summary.added == [.exclusive: 12_500, .wEngine: 12_500, .stable: 12_500, .bangboo: 12_500])

        // Re-importing the exact same 50,500-row file against the populated archive adds nothing.
        let reimport = try UIGFPullImport.read(json, selected: Self.america, archive: summary.history, now: Self.now)
        #expect(reimport.addedCount == 0)
        #expect(reimport.newRecords.isEmpty)
        #expect(reimport.history.records.count == uniqueCount)
    }

    @Test func rejectsMultiBlockAccountExceedingMaximumPullCap() throws {
        let half = UIGFPullImport.maximumPullsPerAccount / 2 + 1
        let row = #"{"id":"1795218491000097742","gacha_type":"2","item_id":"1091","count":"1","time":"2026-11-20 18:48:11","name":"Miyabi","rank_type":"4"}"#
        let block = Array(repeating: row, count: half).joined(separator: ",")
        let text = #"{"info":{"version":"v4.0"},"nap":[{"uid":"1000000042","timezone":-5,"list":[\#(block)]},{"uid":"1000000042","timezone":-5,"list":[\#(block)]}]}"#

        #expect(throws: UIGFPullImport.ImportError.tooLarge) {
            try UIGFPullImport.read(Data(text.utf8), selected: Self.america, archive: PullHistory(), now: Self.now)
        }
    }

    // MARK: - Malformed Gacha Types, Bad Timestamps & Missing Item IDs

    @Test(arguments: [
        ("gacha_type", "abc", UIGFPullImport.ImportError.damagedPulls),
        ("gacha_type", "", .damagedPulls),
        ("gacha_type", "9999", .unsupportedChannel),
        ("time", "2026-02-29 12:00:00", .damagedPulls),
        ("time", "2026-13-01 00:00:00", .damagedPulls),
        ("time", "2026-11-20 25:00:00", .damagedPulls),
        ("time", "2024-06-30 23:59:59", .damagedPulls),
        ("time", "9999-12-31 23:59:59", .damagedPulls),
        ("item_id", "", .damagedPulls),
        ("item_id", "not-an-id", .damagedPulls),
        ("item_id", "-1091", .damagedPulls),
    ])
    func uigfRejectsMalformedGachaTypesTimestampsAndItemIDs(
        field: String,
        value: String,
        expected: UIGFPullImport.ImportError
    ) throws {
        var row: [String: Any] = [
            "id": "1795218491000097742",
            "gacha_type": "2",
            "item_id": "1091",
            "count": "1",
            "time": "2026-11-20 18:48:11",
            "name": "Miyabi",
            "rank_type": "4",
        ]
        row[field] = value
        let data = try JSONSerialization.data(withJSONObject: [
            "info": ["version": "v4.0"],
            "nap": [["uid": "1000000042", "timezone": -5, "list": [row]]],
        ])
        #expect(throws: expected) {
            try UIGFPullImport.read(data, selected: Self.america, archive: PullHistory(), now: Self.now)
        }
    }

    @Test(arguments: [
        ["uid": "1000000042", "gacha_type": "9999", "id": "1732150931000089742", "item_id": "1091", "name": "Miyabi", "rank_type": "4", "time": "2026-11-20 18:48:11"],
        ["uid": "1000000042", "gacha_type": "not-a-type", "id": "1732150931000089742", "item_id": "1091", "name": "Miyabi", "rank_type": "4", "time": "2026-11-20 18:48:11"],
        ["uid": "1000000042", "gacha_type": "3", "id": "1732150931000089742", "item_id": "1091", "name": "Miyabi", "rank_type": "4", "time": "2026-11-20 18:48:11"],
        ["uid": "1000000042", "gacha_type": "2", "id": "1732150931000089742", "item_id": "", "name": "Miyabi", "rank_type": "4", "time": "2026-11-20 18:48:11"],
        ["uid": "1000000042", "gacha_type": "2", "id": "1732150931000089742", "item_id": "1091", "name": "   ", "rank_type": "4", "time": "2026-11-20 18:48:11"],
        ["uid": "1000000042", "gacha_type": "2", "id": "0", "item_id": "1091", "name": "Miyabi", "rank_type": "4", "time": "2026-11-20 18:48:11"],
        ["uid": "1000000042", "gacha_type": "2", "id": "1732150931000089742", "item_id": "1091", "name": "Miyabi", "rank_type": "4", "time": "0001-01-01 00:00:00"],
        ["uid": "1000000042", "gacha_type": "2", "id": "1732150931000089742", "item_id": "1091", "name": "Miyabi", "rank_type": "4", "time": "9999-12-31 23:59:59"],
        ["uid": "1000000042", "gacha_type": "2", "id": "1732150931000089742", "item_id": "1091", "name": "Miyabi", "rank_type": "4", "time": "2026-02-30 18:48:11"],
    ])
    func signalSearchImporterRejectsMalformedWireRows(badRow: [String: String]) async throws {
        let list = String(decoding: try JSONEncoder().encode([badRow]), as: UTF8.self)
        let probe = ImportProbe { _ in .json(#"{"retcode":0,"data":{"list":\#(list)}}"#) }
        #expect(await probe.run() == .failed(.unexpectedResponse(retcode: 0)))
    }

    // MARK: - Authkey URL Validation & Redaction

    @Test(arguments: [
        "https://user:pass@gs.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=Zml4dA%3D%3D&region=prod_gf_us&game_biz=nap_global",
        "https://gs.hoyoverse.com:8443/x?authkey_ver=1&sign_type=2&authkey=Zml4dA%3D%3D&region=prod_gf_us&game_biz=nap_global",
        "https://.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=Zml4dA%3D%3D&region=prod_gf_us&game_biz=nap_global",
        "https://a..hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=Zml4dA%3D%3D&region=prod_gf_us&game_biz=nap_global",
        "https://-bad.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=Zml4dA%3D%3D&region=prod_gf_us&game_biz=nap_global",
        "https://gs.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=Zml4dA%0A%3D%3D&region=prod_gf_us&game_biz=nap_global",
        "https://gs.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=Zml4dA%3D%3D&region=prod_gf_us&game_biz=nap_global&lang=en%0Aevil",
    ])
    func signalSearchLinkRejectsAdversarialURLs(url: String) {
        #expect(SignalSearchLink(pasted: url) == nil)
    }

    @Test func signalSearchLinkRejectsOversizedPasteAndAcceptsNormalizedCase() throws {
        let huge = "https://gs.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=\(String(repeating: "A", count: 20_000))&region=prod_gf_us&game_biz=nap_global"
        #expect(SignalSearchLink(pasted: huge) == nil)

        let upper = "HTTPS://GS.HOYOVERSE.COM:443/x?authkey_ver=1&sign_type=2&authkey=Zml4dA%3D%3D&region=prod_gf_us&game_biz=nap_global"
        let parsed = try #require(SignalSearchLink(pasted: upper))
        #expect(parsed.region == .america)
        #expect(parsed.authkey == "Zml4dA==")
    }

    @Test func authkeyNeverLeaksIntoLinkDescriptionsOrImporterErrors() async throws {
        let secretAuthkey = "U0VDUkVULUFVVEhLRVktOTk4ODc3NjY1NTQ0=="
        let encodedSecret = "U0VDUkVULUFVVEhLRVktOTk4ODc3NjY1NTQ0%3D%3D"
        let validURL = "https://gs.hoyoverse.com/nap/event/index.html?authkey_ver=1&sign_type=2&authkey=\(encodedSecret)&region=prod_gf_us&game_biz=nap_global"
        let badURL = "http://evil.example.test/x?authkey=\(encodedSecret)&region=prod_gf_us&game_biz=nap_global"

        let link = try #require(SignalSearchLink(pasted: validURL))
        #expect(!String(describing: link).contains(secretAuthkey))
        #expect(!String(reflecting: link).contains(secretAuthkey))
        #expect(String(describing: link).contains("<redacted>"))

        let redacted = SignalSearchLink.redactAuthkey(in: "Failed GET \(validURL)&extra=1")
        #expect(!redacted.contains(encodedSecret))
        #expect(!redacted.contains(secretAuthkey))
        #expect(redacted.contains("authkey=<redacted>&region=prod_gf_us"))

        // Verify every failure path from SignalSearchImporter never exposes raw or encoded authkey.
        let badProbe = ImportProbe(SignalFixtures.history)
        let badState = await badProbe.run(badURL)
        guard case .failed(let badError) = badState else {
            Issue.record("Expected invalidURL failure")
            return
        }
        #expect(badError == .invalidURL)

        let networkProbe = ImportProbe { _ in .failure(.notConnectedToInternet) }
        let networkState = await networkProbe.run(validURL)
        guard case .failed(let networkError) = networkState else {
            Issue.record("Expected network failure")
            return
        }
        #expect(networkError == .network)

        let allErrors: [SignalSearchImporter.ImportError] = [
            .invalidURL,
            .differentAccount(Self.america),
            .unsupportedServer,
            .expiredAuthkey,
            .rateLimited,
            .emptyHistory,
            .network,
            .unexpectedResponse(retcode: -101),
            .unexpectedResponse(retcode: nil),
        ]
        for error in allErrors {
            let localized = (error as any Error).localizedDescription
            let described = String(describing: error)
            #expect(error.errorDescription == localized)
            #expect(!localized.isEmpty)
            #expect(!localized.contains(secretAuthkey))
            #expect(!localized.contains(encodedSecret))
            #expect(!localized.contains("http"))
            #expect(!localized.contains("1000000042"))
            #expect(!described.contains(secretAuthkey))
            #expect(!described.contains(encodedSecret))
        }
    }
}
