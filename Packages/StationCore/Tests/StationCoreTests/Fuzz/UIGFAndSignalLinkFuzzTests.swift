import Foundation
import Testing
@testable import StationCore

@Suite("UIGF v4 & Signal Link Fuzz")
struct UIGFAndSignalLinkFuzzTests {
    private static let now = StoreFixtures.time("2026-12-04T14:41:00Z")
    private static let america = GameUID(rawValue: "1000000042")!
    private static let europe = GameUID(rawValue: "1500000042")!
    private static let asia = GameUID(rawValue: "1300000042")!

    private static func makeFile(version: Any = "v4.0", nap: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["info": ["version": version], "nap": nap], options: .sortedKeys)
    }

    private static func makeRow(
        id: Any = "1795218491000097742",
        gachaType: Any = "2",
        itemID: Any = "1091",
        rankType: Any = "4",
        time: Any = "2026-11-20 18:48:11",
        name: Any = "Miyabi",
        count: Any? = "1",
        uid: Any? = nil
    ) -> [String: Any] {
        var row: [String: Any] = [
            "id": id,
            "gacha_type": gachaType,
            "item_id": itemID,
            "rank_type": rankType,
            "time": time,
            "name": name,
        ]
        if let count { row["count"] = count }
        if let uid { row["uid"] = uid }
        return row
    }

    @Test func uigfRejectsCorruptBytesBOMsTruncationsAndInvalidVersions() throws {
        var rng = SplitMix64(seed: 0x016F_0001)
        let starward = try Fixture.data("Pulls/uigf-v4-starward.json")
        let baseline = try UIGFPullImport.read(starward, selected: Self.america, archive: PullHistory(), now: Self.now)

        // UTF-8 BOM either parses identically to baseline or throws .unreadable.
        do {
            let bom = try UIGFPullImport.read(Data([0xEF, 0xBB, 0xBF]) + starward,
                                              selected: Self.america, archive: PullHistory(), now: Self.now)
            #expect(bom.history == baseline.history)
        } catch UIGFPullImport.ImportError.unreadable {
            // Acceptable if Foundation rejects leading UTF-8 BOM.
        }

        // UTF-16 BOMs, NUL bytes, non-UTF8, deep nesting, and seeded truncations always throw .unreadable.
        let unreadableInputs: [Data] = [
            Data([0xFF, 0xFE]) + starward,
            Data([0xFE, 0xFF]) + starward,
            Data([0xFF, 0x00, 0xFE, 0x01]),
            starward + Data([0x00]),
            Data(String(repeating: "{", count: 256).utf8),
            Data("true".utf8),
            Data("12345".utf8),
            Data(#""string""#.utf8),
        ] + rng.truncated(starward)

        for data in unreadableInputs {
            #expect(throws: UIGFPullImport.ImportError.unreadable) {
                _ = try UIGFPullImport.read(data, selected: Self.america, archive: PullHistory(), now: Self.now)
            }
        }

        // Version edge cases.
        let validRow = Self.makeRow()
        let account: [String: Any] = ["uid": Self.america.rawValue, "timezone": -5, "list": [validRow]]
        for badVersion in ["", "v4.", "v4.0a", "v4.-1", "V4.0", "v3.0", "v5.0", "4.0", "v4.0 "] {
            let data = try Self.makeFile(version: badVersion, nap: [account])
            #expect(throws: UIGFPullImport.ImportError.unsupportedVersion) {
                _ = try UIGFPullImport.read(data, selected: Self.america, archive: PullHistory(), now: Self.now)
            }
        }
        for goodVersion in ["v4.0", "v4.1", "v4.2", "v4.99"] {
            let data = try Self.makeFile(version: goodVersion, nap: [account])
            let summary = try UIGFPullImport.read(data, selected: Self.america, archive: PullHistory(), now: Self.now)
            #expect(summary.addedCount == 1)
        }
    }

    @Test func uigfAdversarialFieldsUnicodeAndBoundaries() throws {
        func readRows(_ rows: [[String: Any]], timezone: Any = -5, uid: Any = "1000000042",
                      archive: PullHistory = PullHistory(), now: Date = Self.now) throws -> SignalSearchImporter.Summary {
            let data = try Self.makeFile(nap: [["uid": uid, "timezone": timezone, "list": rows]])
            return try UIGFPullImport.read(data, selected: nil, archive: archive, now: now)
        }

        // Corrupt IDs (18 digits, 20 digits, leading zero, non-ASCII, negative, numeric).
        let badIDs: [Any] = [
            "179521849100009774", "17952184910000977420", "0795218491000097742",
            "179521849100009774٢", "-179521849100009774", " 1795218491000097742",
            1_795_218_491_000_097_742, NSNull(), true,
        ]
        for badID in badIDs {
            #expect(throws: UIGFPullImport.ImportError.damagedPulls) {
                _ = try readRows([Self.makeRow(id: badID)])
            }
        }
        // Largest 19-digit PullID succeeds.
        let maxID = try readRows([Self.makeRow(id: "9999999999999999999")])
        #expect(maxID.newRecords.map(\.id.rawValue) == [9_999_999_999_999_999_999])

        // Extreme item_id boundaries: 1000..9999 agent, 10000..49999 wEngine, 50000..59999 bangboo.
        for badItem in [Int.min, -1, 0, 999, 60_000, Int.max] {
            #expect(throws: UIGFPullImport.ImportError.damagedPulls) {
                _ = try readRows([Self.makeRow(itemID: String(badItem))])
            }
        }
        for (item, expectedKind) in [(1000, PullItemKind.agent), (9999, .agent), (10_000, .wEngine),
                                     (49_999, .wEngine), (50_000, .bangboo), (59_999, .bangboo)] {
            let summary = try readRows([Self.makeRow(itemID: item)])
            #expect(summary.newRecords.map(\.kind) == [expectedKind])
        }

        // Extreme rank_type and count values.
        for badRank in ["", "0", "1", "5", "-1", "S", "999", "4 "] {
            #expect(throws: UIGFPullImport.ImportError.damagedPulls) {
                _ = try readRows([Self.makeRow(rankType: badRank)])
            }
        }
        for badCount in ["0", "-1", "2", "10", "999999", "one"] {
            #expect(throws: UIGFPullImport.ImportError.damagedPulls) {
                _ = try readRows([Self.makeRow(count: badCount)])
            }
        }

        // Corrupt timestamps vs exact launch, leap-day, and clock-tolerance boundaries.
        let badTimes = [
            "2024-06-30 23:59:59", // before ZZZ launch earliest (2024-07-01 00:00:00)
            "2025-02-29 12:00:00", // non-leap year
            "2026-02-29 12:00:00", // non-leap year
            "2026-11-20 24:00:00",
            "2026-11-20 23:59:60",
            "2026-11-20 12:60:00",
            "2026-12-04 10:41:01", // > now (+3600s tolerance) in UTC-5 (now is 09:41:00-05:00)
            "not-a-timestamp",
            "2026/11/20 12:00:00",
        ]
        for badTime in badTimes {
            #expect(throws: UIGFPullImport.ImportError.damagedPulls, "should reject \(badTime)") {
                _ = try readRows([Self.makeRow(time: badTime)])
            }
        }
        // Valid boundaries: launch instant, T separator, within +3600s tolerance, and leap day 2028-02-29.
        _ = try readRows([Self.makeRow(time: "2024-07-01 00:00:00")])
        _ = try readRows([Self.makeRow(time: "2026-11-20T18:48:11")])
        _ = try readRows([Self.makeRow(time: "2026-12-04 10:41:00")]) // exact +3600s tolerance
        let leapNow = StoreFixtures.time("2028-03-01T06:00:00Z")
        _ = try readRows([Self.makeRow(time: "2028-02-29 23:59:59")], now: leapNow)

        // Unicode, CJK, RTL, emoji names and 100-character limit.
        for goodName in ["  星見雅  ", "مِيابِي", "\u{1F469}\u{200D}\u{1F680} Agent \u{2728}", String(repeating: "A", count: 100),
                         "  " + String(repeating: "界", count: 100) + "\n"] {
            let summary = try readRows([Self.makeRow(name: goodName)])
            #expect(summary.newRecords[0].name == goodName.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        for badName in ["", "   \n\t  ", String(repeating: "A", count: 101), String(repeating: "界", count: 101)] {
            #expect(throws: UIGFPullImport.ImportError.damagedPulls) {
                _ = try readRows([Self.makeRow(name: badName)])
            }
        }

        // Timezone extremes: -12, 0 (server fallback), +14 accepted; -13, +15, float, Int.max rejected.
        for tz in [-12, 0, 14] {
            _ = try readRows([Self.makeRow(time: "2026-11-20 12:00:00")], timezone: tz)
        }
        for badTZ in [-13, 15, Int.min, Int.max, 8.5, "UTC"] as [Any] {
            #expect(throws: UIGFPullImport.ImportError.damagedPulls) {
                _ = try readRows([Self.makeRow()], timezone: badTZ)
            }
        }
    }

    @Test func uigfSeededShuffledMultiChannelAndDuplicateImportInvariants() throws {
        var rng = SplitMix64(seed: 0x016F_5EED)
        let channels = ["1", "2", "3", "5", "1001", "2001", "3001", "5001"]
        let baseID: UInt64 = 1_780_000_000_000_000_000
        let count = 600

        var rows: [[String: Any]] = []
        var expectedUnique = 0
        var expectedReruns = 0
        for i in 0..<count {
            let id = String(baseID + UInt64(i * 10 + 1))
            let sec = i * 5
            let time = String(format: "2026-08-%02d %02d:%02d:%02d",
                              1 + sec / 86_400, (sec % 86_400) / 3600, (sec % 3600) / 60, sec % 60)
            if rng.index(15) == 0 {
                // Independent rerun channel -> skipped without error.
                let rerunType = rng.index(2) == 0 ? "102" : "103"
                rows.append(Self.makeRow(id: id, gachaType: rerunType, itemID: "1091", rankType: "4", time: time))
                expectedReruns += 1
                continue
            }
            let gachaType = channels[rng.index(channels.count)]
            let rank = ["2", "2", "2", "3", "4"][rng.index(5)]
            let itemID = gachaType == "5" || gachaType == "5001" ? "54001" : (rank == "4" ? "1091" : "12001")
            let row = Self.makeRow(id: id, gachaType: gachaType, itemID: itemID, rankType: rank, time: time,
                                   name: "Item-\(i)")
            rows.append(row)
            expectedUnique += 1
            // Inject occasional duplicate with localized name (allowed and deduplicated).
            if rng.index(7) == 0 {
                rows.append(Self.makeRow(id: id, gachaType: gachaType, itemID: itemID, rankType: rank, time: time,
                                       name: "項目-\(i)"))
            }
        }
        // Shuffle all rows: UIGF import must sort by PullID and verify per-channel timestamp monotonicity.
        for i in rows.indices.reversed() { rows.swapAt(i, rng.index(i + 1)) }

        let data = try Self.makeFile(nap: [
            ["uid": Self.america.rawValue, "timezone": -5, "list": Array(rows.prefix(rows.count / 2))],
            ["uid": Self.america.rawValue, "timezone": -5, "list": Array(rows.dropFirst(rows.count / 2))],
        ])
        let first = try UIGFPullImport.read(data, selected: Self.america, archive: PullHistory(), now: Self.now)
        #expect(first.addedCount == expectedUnique)
        #expect(first.skippedReruns == expectedReruns)
        #expect(first.history.records.count == expectedUnique)
        // Strictly ascending PullIDs.
        let ids = first.history.records.map(\.id)
        #expect(zip(ids, ids.dropFirst()).allSatisfy(<))

        // Idempotent re-import adds nothing.
        let second = try UIGFPullImport.read(data, selected: Self.america, archive: first.history, now: Self.now)
        #expect(second.addedCount == 0 && second.newRecords.isEmpty && second.history == first.history)

        // Different channels may have non-monotonic timestamps across channels without failing.
        let crossChannel = try Self.makeFile(nap: [[
            "uid": Self.america.rawValue, "timezone": -5,
            "list": [
                Self.makeRow(id: "1795218491000097742", gachaType: "2", time: "2026-11-20 18:48:11"),
                Self.makeRow(id: "1795218491000097743", gachaType: "3", time: "2026-11-20 18:48:00"),
            ],
        ]])
        let crossSummary = try UIGFPullImport.read(crossChannel, selected: Self.america, archive: PullHistory(), now: Self.now)
        #expect(crossSummary.addedCount == 2)

        // Multi-account file containing Europe, Asia, and an empty America block enforces account selection.
        let multi = try Self.makeFile(nap: [
            ["uid": Self.america.rawValue, "timezone": -5, "list": []],
            ["uid": Self.europe.rawValue, "timezone": 1, "list": [Self.makeRow()]],
            ["uid": Self.asia.rawValue, "timezone": 8, "list": [Self.makeRow(id: "1795218491000098888")]],
        ])
        #expect(throws: UIGFPullImport.ImportError.severalAccounts) {
            _ = try UIGFPullImport.read(multi, selected: nil, archive: PullHistory(), now: Self.now)
        }
        #expect(throws: UIGFPullImport.ImportError.differentAccount) {
            _ = try UIGFPullImport.read(multi, selected: Self.america, archive: PullHistory(), now: Self.now)
        }
        let euSummary = try UIGFPullImport.read(multi, selected: Self.europe, archive: PullHistory(), now: Self.now)
        #expect(euSummary.uid == Self.europe && euSummary.addedCount == 1)
        let jpSummary = try UIGFPullImport.read(multi, selected: Self.asia, archive: PullHistory(), now: Self.now)
        #expect(jpSummary.uid == Self.asia && jpSummary.addedCount == 1)
    }

    @Test func signalSearchLinkFuzzRejectsAdversarialURLsAndPreservesValidRequests() throws {
        var rng = SplitMix64(seed: 0x5164_A110)
        let baseKey = "Zml4dHVyZS1rZXktMTIzNA==" // valid base64
        let encodedKey = "Zml4dHVyZS1rZXktMTIzNA%3D%3D"

        let rejectedURLs = [
            "",
            "   ",
            "http://public-operation-nap-sg.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=\(encodedKey)&region=prod_gf_us&game_biz=nap_global",
            "ftp://public-operation-nap-sg.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=\(encodedKey)&region=prod_gf_us&game_biz=nap_global",
            "javascript:alert(1)?authkey_ver=1&sign_type=2&authkey=\(encodedKey)&region=prod_gf_us&game_biz=nap_global",
            "https://hoyoverse.com.evil.example/x?authkey_ver=1&sign_type=2&authkey=\(encodedKey)&region=prod_gf_us&game_biz=nap_global",
            "https://not-hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=\(encodedKey)&region=prod_gf_us&game_biz=nap_global",
            "https://bad_.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=\(encodedKey)&region=prod_gf_us&game_biz=nap_global",
            "https://bad-.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=\(encodedKey)&region=prod_gf_us&game_biz=nap_global",
            "https://user@gs.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=\(encodedKey)&region=prod_gf_us&game_biz=nap_global",
            "https://gs.hoyoverse.com:80/x?authkey_ver=1&sign_type=2&authkey=\(encodedKey)&region=prod_gf_us&game_biz=nap_global",
            "https://gs.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=not%ZZvalid&region=prod_gf_us&game_biz=nap_global",
            "https://gs.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=!!!not-base64!!!&region=prod_gf_us&game_biz=nap_global",
            "https://gs.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=&region=prod_gf_us&game_biz=nap_global",
            "https://gs.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=\(encodedKey)&region=prod_gf_cn&game_biz=nap_global",
            "https://gs.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=\(encodedKey)&region=prod_gf_us&game_biz=hk4e_global",
            "https://gs.hoyoverse.com/x?authkey_ver=\(String(repeating: "1", count: 65))&sign_type=2&authkey=\(encodedKey)&region=prod_gf_us&game_biz=nap_global",
            "https://gs.hoyoverse.com/x?authkey_ver=1&sign_type=2%26evil=1&authkey=\(encodedKey)&region=prod_gf_us&game_biz=nap_global",
            "https://gs.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=\(encodedKey)&region=prod_gf_us&game_biz=nap_global&auth_appid=bad%3Dapp",
            "https://gs.hoyoverse.com/x?authkey_ver=1&sign_type=2&authkey=\(String(repeating: "AAAA", count: 1025))&region=prod_gf_us&game_biz=nap_global",
        ]
        for url in rejectedURLs {
            #expect(SignalSearchLink(pasted: url) == nil, "should reject \(url.prefix(120))")
        }

        // Seeded valid URLs across all regions, subdomain depths, Base64 + / = chars, fragments, and duplicate params.
        let hosts = ["hoyoverse.com", "gs.hoyoverse.com", "public-operation-nap-sg.hoyoverse.com", "a.b-1.hoyoverse.com"]
        for _ in 0..<64 {
            let region = ServerRegion.allCases[rng.index(ServerRegion.allCases.count)]
            let host = hosts[rng.index(hosts.count)]
            var rawBytes = [UInt8](repeating: 0, count: 16 + rng.index(48))
            for i in rawBytes.indices { rawBytes[i] = UInt8(truncatingIfNeeded: rng.nextUInt64()) }
            let rawKey = Data(rawBytes).base64EncodedString()
            let pctKey = rawKey
                .replacingOccurrences(of: "+", with: "%2B")
                .replacingOccurrences(of: "/", with: "%2F")
                .replacingOccurrences(of: "=", with: "%3D")
            let url = "  https://\(host)/nap/event/index.html?authkey_ver=1&sign_type=2&authkey=\(pctKey)&authkey=ignored&region=\(region.rawValue)&game_biz=nap_global#/log  "

            let link = try #require(SignalSearchLink(pasted: url))
            #expect(link.authkey == rawKey)
            #expect(link.region == region)
            #expect(link.authAppID == "webview_gacha" && link.lang == "en")
            #expect(!String(describing: link).contains(rawKey))
            #expect(!String(reflecting: link).contains(rawKey))

            let req = link.request(channel: .exclusive, page: 1, size: 20, endID: nil)
            #expect(req.value(forHTTPHeaderField: "Cache-Control") == "no-store")
            #expect(req.url?.host() == SignalSearchLink.endpoint.host())

            let redacted = SignalSearchLink.redactAuthkey(in: "URL=\(url) again AuThKeY=\(baseKey)#end")
            #expect(!redacted.contains(pctKey) && !redacted.contains(baseKey))
            #expect(redacted.contains("authkey=<redacted>"))
            #expect(redacted.contains("AuThKeY=<redacted>#end"))
        }
    }

    @Test func pullHistoryAndPullRecordPropertyInvariants() throws {
        var rng = SplitMix64(seed: 0x9011_4157)
        let standardPool: Set<Int> = [1021, 1141, 14102]
        let engine = GachaProbabilityEngine()

        // PullID Codable rejects non-UInt64 strings.
        for bad in ["", "-1", "abc", "18446744073709551616", "12.34", " 1"] {
            let json = Data(#""\#(bad)""#.utf8)
            #expect(throws: DecodingError.self) {
                _ = try JSONDecoder().decode(PullID.self, from: json)
            }
        }
        // PullID accepts extremes 0 and UInt64.max.
        for extreme: UInt64 in [0, 1, UInt64.max - 1, UInt64.max] {
            let id = PullID(rawValue: extreme)
            let encoded = try JSONEncoder().encode(id)
            #expect(try JSONDecoder().decode(PullID.self, from: encoded) == id)
        }

        // Seeded randomized histories checking ordering, deduplication, binary search, merging, summary & log.
        for trial in 0..<25 {
            let n = rng.index(220)
            var raw: [PullRecord] = []
            for k in 0..<n {
                let channel = SignalChannel.allCases[rng.index(SignalChannel.allCases.count)]
                let rarityRoll = rng.index(100)
                let rarity: Rarity = rarityRoll < 3 ? .s : (rarityRoll < 18 ? .a : .b)
                let itemID: Int = switch (channel, rarity) {
                case (.bangboo, _): 54001
                case (.wEngine, .s): rng.index(2) == 0 ? 14102 : 14109
                case (.exclusive, .s): rng.index(2) == 0 ? 1021 : 1091
                case (_, .s): 1021
                default: 12001
                }
                let idVal: UInt64 = 1_750_000_000_000_000_000 + UInt64(rng.index(max(1, n))) * 10
                let rec = PullRecord(id: PullID(rawValue: idVal), channel: channel, itemID: itemID,
                                     name: "P-\(trial)-\(k)", kind: PullItemKind(itemID: itemID)!, rarity: rarity,
                                     time: Self.now.addingTimeInterval(Double(k)))
                raw.append(rec)
            }

            let history = PullHistory(records: raw)
            let ids = history.records.map(\.id)
            #expect(zip(ids, ids.dropFirst()).allSatisfy(<))

            // Binary search contains(_:) agrees with linear scan for present, absent, and boundary PullIDs.
            let idSet = Set(ids)
            for id in ids {
                #expect(history.contains(id))
                if id.rawValue > 0 { #expect(history.contains(PullID(rawValue: id.rawValue - 1)) == idSet.contains(PullID(rawValue: id.rawValue - 1))) }
                if id.rawValue < UInt64.max { #expect(history.contains(PullID(rawValue: id.rawValue + 1)) == idSet.contains(PullID(rawValue: id.rawValue + 1))) }
            }
            #expect(history.contains(PullID(rawValue: 0)) == idSet.contains(PullID(rawValue: 0)))
            #expect(history.contains(PullID(rawValue: UInt64.max)) == idSet.contains(PullID(rawValue: UInt64.max)))

            // Merge & Codable idempotency.
            #expect(history.merging([]) == history)
            #expect(history.merging(history.records) == history)
            let encoded = try JSONEncoder().encode(history)
            #expect(try JSONDecoder().decode(PullHistory.self, from: encoded) == history)

            // Summary and log invariants per channel.
            for channel in SignalChannel.allCases {
                let channelPulls = history.records(on: channel)
                let summary = history.summary(of: channel, standardPool: standardPool, engine: engine)
                let log = history.log(of: channel, standardPool: standardPool, engine: engine)

                #expect(summary.totalPulls == channelPulls.count)
                #expect(log.count == channelPulls.count)
                #expect(summary.sRanks.count == channelPulls.count { $0.rarity == .s })
                #expect(summary.sRanks.map(\.pity).reduce(0, +) + summary.pity == summary.totalPulls)
                if let avg = summary.averagePullsPerS {
                    #expect(avg.isFinite && avg >= 1)
                } else {
                    #expect(summary.fullStreaks.isEmpty)
                }
                var expectedPity = 0
                for entry in log {
                    expectedPity += 1
                    #expect(entry.pity == expectedPity)
                    if entry.record.rarity == .s { expectedPity = 0 }
                }
            }
        }
    }
}
