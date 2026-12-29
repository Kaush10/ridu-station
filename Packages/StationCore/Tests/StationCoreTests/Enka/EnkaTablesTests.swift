import Foundation
import Synchronization
import Testing
@testable import StationCore

struct EnkaTablesTests {
    static let tableURLs = [
        "https://raw.githubusercontent.com/EnkaNetwork/API-docs/master/store/zzz/avatars.json",
        "https://raw.githubusercontent.com/EnkaNetwork/API-docs/master/store/zzz/equipments.json",
        "https://raw.githubusercontent.com/EnkaNetwork/API-docs/master/store/zzz/locs.json",
        "https://raw.githubusercontent.com/EnkaNetwork/API-docs/master/store/zzz/property.json",
        "https://raw.githubusercontent.com/EnkaNetwork/API-docs/master/store/zzz/weapons.json",
        "https://raw.githubusercontent.com/seriaati/enka-py-assets/main/data/zzz/equipment_level.json",
        "https://raw.githubusercontent.com/seriaati/enka-py-assets/main/data/zzz/weapon_level.json",
        "https://raw.githubusercontent.com/seriaati/enka-py-assets/main/data/zzz/weapon_star.json",
    ]

    static func updateServer(failing failingFile: String? = nil) -> StubServer {
        StubServer { request in
            let file = request.url.lastPathComponent
            if file == failingFile { return .json(#"{"error":"boom"}"#, status: 500) }
            guard let data = try? Fixture.data("Enka/tables-update/\(file)") else { return .json("{}", status: 404) }
            return .json(200, data)
        }
    }

    static func updateServer(replacing text: String, with replacement: String, in damagedFile: String) -> StubServer {
        StubServer { request in
            let file = request.url.lastPathComponent
            guard let table = try? Fixture.text("Enka/tables-update/\(file)") else { return .json("{}", status: 404) }
            return .json(file == damagedFile ? table.replacingOccurrences(of: text, with: replacement) : table)
        }
    }

    @MainActor @Test func concurrentReadersShareOneOffMainTableLoad() async {
        let reads = Mutex<[Bool]>([])
        let loader = EnkaTableLoader {
            reads.withLock { $0.append(Thread.isMainThread) }
            return EnkaTables.bundled
        }
        async let agents = loader.tables.agentName(AgentID(1091))
        async let codex = loader.tables.engineName(id: 14109)
        #expect(await agents == "Miyabi")
        #expect(await codex == "Hailstorm Shrine")
        #expect(reads.withLock { $0 } == [false])
    }

    @Test func bundledTablesNameAgentsEnginesSetsAndStatsInEnglish() {
        let tables = EnkaTables.bundled
        #expect(tables.agentName(AgentID(1091)) == "Miyabi")
        #expect(tables.agentName(AgentID(1121)) == "Ben")
        #expect(tables.engineName(id: 14109) == "Hailstorm Shrine")
        #expect(tables.discSetName(id: 32700) == "Branch & Blade Song")
        #expect(tables.statName(propertyID: 12301) == "Sheer Force")
        #expect(tables.statName(propertyID: 11102) == "Percent HP")
    }

    @Test func refreshDownloadsEveryTableCachesThemAndUsesTheNewRows() async throws {
        let server = Self.updateServer()
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }

        let tables = await EnkaTables.refreshed(session: server.session, cacheDirectory: cache)

        let expectedURLs = (Self.tableURLs + [EnkaTables.defaultOTAURL.absoluteString]).sorted()
        #expect(server.requests.map(\.url.absoluteString).sorted() == expectedURLs)
        #expect(server.requests.allSatisfy { $0.header("User-Agent") == "StationPublic/1.0" })
        #expect(tables.agentName(AgentID(9991)) == "Fixture Agent")
        #expect(tables.engineName(id: 19991) == "Fixture Engine")
        #expect(tables.agentName(AgentID(1091)) == nil)
        #expect(EnkaTables.cached(in: cache).agentName(AgentID(9991)) == "Fixture Agent")
        let stats = try StatCalculator(tables: tables).stats(
            for: AgentID(9991), progression: try #require(.init(level: 60, promotion: 6, coreEnhancement: 0)),
            engine: EquippedEngine(id: 19991, rarity: .s, level: 60, modification: 5, refinement: 1), discs: [])
        #expect(stats[.atk] == 1053)
        let storeDir = EnkaTables.storeDirectory(in: cache)
        #expect(try storeDir.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        for file in EnkaTableFile.allCases {
            #expect(try storeDir.appending(path: file.fileName).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        }
    }

    @Test(arguments: ["weapon_star.json", "locs.json"])
    func aFailedDownloadFallsBackToTheBundledSnapshot(failing file: String) async {
        let server = Self.updateServer(failing: file)
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }

        let tables = await EnkaTables.refreshed(session: server.session, cacheDirectory: cache)

        #expect(tables.agentName(AgentID(1091)) == "Miyabi")
        #expect(tables.agentName(AgentID(9991)) == nil)
        #expect(EnkaTables.cached(in: cache).agentName(AgentID(9991)) == nil)
    }

    @Test func unreadableTablesFallBackToTheBundledSnapshot() async {
        let server = StubServer { _ in .json(#"{"Items":"not a table"}"#) }
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }

        let tables = await EnkaTables.refreshed(session: server.session, cacheDirectory: cache)

        #expect(tables.agentName(AgentID(1091)) == "Miyabi")
    }

    /// Stat math multiplies these numbers. One wild value would overflow and crash the app, and crash it again on every
    /// launch that reads the saved copy.
    @Test(arguments: [
        ("avatars.json", #""BaseProps":{"11101":"#, "1000"),
        ("avatars.json", #""GrowthProps":{"11101":"#, "0"),
        ("weapons.json", #""PropertyValue":"#, "50"),
        ("weapon_level.json", #""EnhanceRate":"#, "94090"),
        ("weapon_star.json", #""RandRate":"#, "15000"),
        ("equipments.json", #""SetBonusProps":{"12102":"#, "1000"),
        ("equipment_level.json", #""EnhanceRate":"#, "30000"),
    ])
    func aDownloadWithANumberTheStatMathCannotHoldIsRefused(file: String, field: String, number: String) async {
        let server = Self.updateServer(replacing: field + number, with: field + "9000000000000000000", in: file)
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }

        let tables = await EnkaTables.refreshed(session: server.session, cacheDirectory: cache)

        #expect(tables.agentName(AgentID(1091)) == "Miyabi")
        #expect(EnkaTables.cached(in: cache).agentName(AgentID(9991)) == nil)
    }

    #if os(macOS)
    @Test func aWildEngineNumberInADownloadCannotCrashTheCodex() async {
        await #expect(processExitsWith: .success) {
            let server = EnkaTablesTests.updateServer(replacing: #""PropertyValue":50"#,
                                                      with: #""PropertyValue":9000000000000000000"#, in: "weapons.json")
            let cache = EnkaFixtures.temporaryDirectory()
            defer { try? FileManager.default.removeItem(at: cache) }
            let tables = await EnkaTables.refreshed(session: server.session, cacheDirectory: cache)
            _ = tables.engineMaxLevelStats(id: 19991)
            if tables.engineMaxLevelStats(id: 14109)?.baseATK != 743 { exit(1) }
        }
    }
    #endif

    @Test func anOfflineRefreshKeepsTheLastDownloadedTables() async {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        _ = await EnkaTables.refreshed(session: Self.updateServer().session, cacheDirectory: cache)

        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let tables = await EnkaTables.refreshed(session: offline.session, cacheDirectory: cache)

        #expect(tables.agentName(AgentID(9991)) == "Fixture Agent")
    }

    @Test func aSecondRefreshReplacesTheCachedTables() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        _ = await EnkaTables.refreshed(session: Self.updateServer().session, cacheDirectory: cache)
        let bundledFiles = Fixture.packageRoot.appending(path: "Sources/StationCore/Bundled/Enka")
        let republished = StubServer { request in
            guard let data = try? Data(contentsOf: bundledFiles.appending(path: request.url.lastPathComponent)) else {
                return .json("{}", status: 404)
            }
            return .json(200, data)
        }

        _ = await EnkaTables.refreshed(session: republished.session, cacheDirectory: cache)

        let cached = EnkaTables.cached(in: cache)
        #expect(cached.agentName(AgentID(1091)) == "Miyabi")
        #expect(cached.agentName(AgentID(9991)) == nil)
    }

    @Test func anEmptyCacheMeansTheBundledSnapshot() {
        let tables = EnkaTables.cached(in: EnkaFixtures.temporaryDirectory())
        #expect(tables.agentName(AgentID(1091)) == "Miyabi")
    }

    @Test func anIncompleteTableDirectoryFallsBackOffline() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let directory = cache.appending(path: "EnkaTables", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try Fixture.data("Enka/tables-update/avatars.json")
        try data.write(to: directory.appending(path: "avatars.json"))
        let offline = StubServer { _ in .failure(.notConnectedToInternet) }

        let tables = await EnkaTables.refreshed(session: offline.session, cacheDirectory: cache)

        #expect(tables.agentName(AgentID(1091)) == "Miyabi")
        #expect(tables.agentName(AgentID(9991)) == nil)
    }

    static func otaBundle(generatedAt: String = "2026-12-10T00:00:00Z",
                          directory: String = "Enka/tables-update") throws -> Data {
        var files: [String: Any] = [:]
        for file in EnkaTableFile.allCases {
            let data = try Fixture.data("\(directory)/\(file.fileName)")
            files[file.fileName] = try JSONSerialization.jsonObject(with: data)
        }
        return try JSONSerialization.data(withJSONObject: [
            "schemaVersion": 1,
            "generatedAt": generatedAt,
            "files": files,
        ])
    }

    @Test(arguments: [#""sources":garbage"#, #""schemaVersion":01"#])
    func malformedOTAEnvelopeCannotReplaceTheCache(field: String) async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let bundle = String(decoding: try Self.otaBundle(), as: UTF8.self)
        let payload = Data(bundle.replacing(#""schemaVersion":1"#, with: field).utf8)
        let server = StubServer { request in
            if request.url == EnkaTables.defaultOTAURL { return .json(200, payload) }
            return .failure(.notConnectedToInternet)
        }
        let tables = await EnkaTables.refreshed(session: server.session, cacheDirectory: cache,
                                                now: { CatalogSample.fixtureNow })
        #expect(tables.agentName(AgentID(9991)) == nil)
        #expect(!FileManager.default.fileExists(atPath: EnkaTables.storeDirectory(in: cache).path))
    }

    @Test func lateOTAResponseKeepsTheNewerTablesAndValidator() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        let staging = EnkaFixtures.temporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: cache)
            try? FileManager.default.removeItem(at: staging)
        }
        let current = try Self.otaBundle()
        let newer = StubServer { _ in .json(200, current, headers: ["ETag": "current"]) }
        _ = await EnkaTables.refreshed(session: newer.session, cacheDirectory: staging, now: { CatalogSample.fixtureNow })

        let old = try Self.otaBundle(generatedAt: "2026-12-01T00:00:00Z")
        let outdated = Data(String(decoding: old, as: UTF8.self).replacingOccurrences(of: "Fixture Agent", with: "Old").utf8)
        let delayed = StubServer { _ in
            // A second refresh publishes while this request is in flight.
            try? FileManager.default.moveItem(at: staging, to: cache)
            return .json(200, outdated, headers: ["ETag": "old"])
        }
        let result = await EnkaTables.refreshed(session: delayed.session, cacheDirectory: cache, now: { CatalogSample.fixtureNow })
        #expect(result.agentName(AgentID(9991)) == "Fixture Agent")
        #expect(EnkaTables.cached(in: cache).agentName(AgentID(9991)) == "Fixture Agent")
        let unchanged = StubServer { _ in .json("", status: 304) }
        _ = await EnkaTables.refreshed(session: unchanged.session, cacheDirectory: cache, now: { CatalogSample.fixtureNow })
        #expect(unchanged.requests.first?.header("If-None-Match") == "current")
    }

    @Test func otaPrimaryBundleETag304RollbackGuardAndCorruptCacheFallback() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let bundle = try Self.otaBundle(generatedAt: "2026-12-10T00:00:00Z")
        let tag = #"W/"enka-ota-1""#

        // 1. OTA primary succeeds in a single request and marks cache excluded from backup
        let otaServer = StubServer { request in
            if request.url == EnkaTables.defaultOTAURL {
                return .json(200, bundle, headers: ["ETag": tag])
            }
            return .json("should not hit upstream", status: 500)
        }
        let first = await EnkaTables.refreshed(session: otaServer.session, cacheDirectory: cache,
                                               now: { CatalogSample.fixtureNow })
        #expect(otaServer.requests.map(\.url) == [EnkaTables.defaultOTAURL])
        #expect(first.agentName(AgentID(9991)) == "Fixture Agent")
        let storeDir = EnkaTables.storeDirectory(in: cache)
        #expect(try storeDir.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(try storeDir.appending(path: ".meta.plist").resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

        // 2. 304 Not Modified sends If-None-Match and reuses cached tables without hitting upstream
        let unchangedServer = StubServer { request in
            if request.url == EnkaTables.defaultOTAURL {
                return .json("", status: 304)
            }
            return .json("should not hit upstream", status: 500)
        }
        let revalidated = await EnkaTables.refreshed(session: unchangedServer.session, cacheDirectory: cache,
                                                     now: { CatalogSample.fixtureNow.addingTimeInterval(60) })
        #expect(unchangedServer.requests.map(\.url) == [EnkaTables.defaultOTAURL])
        #expect(unchangedServer.requests.first?.header("If-None-Match") == tag)
        #expect(revalidated.agentName(AgentID(9991)) == "Fixture Agent")

        // 3. Stale OTA rollback is rejected and keeps cached tables when direct upstream is down
        let staleBundle = try Self.otaBundle(generatedAt: "2026-12-01T00:00:00Z")
        let staleServer = StubServer { request in
            if request.url == EnkaTables.defaultOTAURL {
                return .json(200, staleBundle)
            }
            return .failure(.notConnectedToInternet)
        }
        let defended = await EnkaTables.refreshed(session: staleServer.session, cacheDirectory: cache,
                                                  now: { CatalogSample.fixtureNow.addingTimeInterval(120) })
        #expect(defended.agentName(AgentID(9991)) == "Fixture Agent")

        // 4. Corrupt disk cache + offline -> falls back to bundled snapshot
        try Data("corrupted".utf8).write(to: storeDir.appending(path: "avatars.json"))
        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let bundled = await EnkaTables.refreshed(session: offline.session, cacheDirectory: cache)
        #expect(bundled.agentName(AgentID(1091)) == "Miyabi")
        #expect(bundled.agentName(AgentID(9991)) == nil)
    }

    @Test func directUpstreamReusesPerFile304NotModifiedETags() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }

        let initialServer = StubServer { request in
            let file = request.url.lastPathComponent
            if request.url == EnkaTables.defaultOTAURL { return .json("missing", status: 404) }
            guard let data = try? Fixture.data("Enka/tables-update/\(file)") else { return .json("{}", status: 404) }
            return .json(200, data, headers: ["ETag": #"W/"\#(file)-1""#])
        }
        let first = await EnkaTables.refreshed(session: initialServer.session, cacheDirectory: cache)
        #expect(first.agentName(AgentID(9991)) == "Fixture Agent")

        let revalServer = StubServer { request in
            if request.url == EnkaTables.defaultOTAURL { return .json("missing", status: 404) }
            let file = request.url.lastPathComponent
            if request.header("If-None-Match") == #"W/"\#(file)-1""# {
                return .json("", status: 304)
            }
            return .json("expected If-None-Match", status: 500)
        }
        let second = await EnkaTables.refreshed(session: revalServer.session, cacheDirectory: cache)
        #expect(second.agentName(AgentID(9991)) == "Fixture Agent")
    }

    @Test func invalidMetadataDoesNotDiscardUsableTableRows() throws {
        var files: [EnkaTableFile: Data] = [:]
        for file in EnkaTableFile.allCases {
            files[file] = try Fixture.data("Enka/tables-update/\(file.fileName)")
        }
        files[.locs] = Data(#"{"en":{"Avatar_Fixture":"Étoile","unused":"\uD800"}}"#.utf8)
        files[.weaponLevel] = Data(#"{"Items":[{"Rarity":4,"Level":60,"EnhanceRate":94090}],"extra":1e1000}"#.utf8)
        let tables = try EnkaTables(files: files)
        #expect(tables.agentName(AgentID(9991)) == "Étoile")
        #expect(tables.engineLevelRates[.s]?[60] == 94090)
    }

    @Test func levelRatesAcceptWholeJSONNumbersAndSkipInvalidRows() throws {
        var files: [EnkaTableFile: Data] = [:]
        for file in EnkaTableFile.allCases {
            files[file] = try Fixture.data("Enka/tables-update/\(file.fileName)")
        }
        files[.weaponLevel] = Data("""
        {"Items":[
          {"Rarity":4,"Level":59,"EnhanceRate":92000},
          {"Rarity":4.0,"Level":60,"EnhanceRate":9.409e4},
          {"Rarity":4,"Level":60,"EnhanceRate":true},
          {"Rarity":4,"Level":60,"EnhanceRate":1.5},
          {"Rarity":4,"Level":60,"EnhanceRate":9223372036854775807.0},
          {"Rarity":4,"Level":60,"EnhanceRate":9223372036854775808}
        ]}
        """.utf8)

        let tables = try EnkaTables(files: files)
        #expect(tables.engineLevelRates[.s] == [59: 92000, 60: 94090])
    }

    @Test func forwardCompatibleEnkaPayloadsWithFutureZZZ30IDsAndSchemaAdditionsDecodeCleanly() throws {
        var files: [EnkaTableFile: Data] = [:]
        for file in EnkaTableFile.allCases {
            files[file] = try Fixture.data("Enka/tables-update/\(file.fileName)")
        }

        // Inject invented ZZZ 3.0 avatar ID, future specialty/element, metadata key, and incomplete future entry
        var avatars = try #require(JSONSerialization.jsonObject(with: files[.avatars]!) as? [String: Any])
        var futureAgent = try #require(avatars["9991"] as? [String: Any])
        futureAgent["Name"] = "FUTURE_30_AGENT"
        futureAgent["ProfessionType"] = "Vanguard"
        futureAgent["ElementTypes"] = ["Chrono", "Ice"]
        futureAgent["FutureField"] = ["nested": true]
        avatars["19991"] = futureAgent
        avatars["19992"] = ["Name": "INCOMPLETE_FUTURE", "ProfessionType": "Pilot"]
        avatars["_meta"] = ["patch": "3.0"]
        files[.avatars] = try JSONSerialization.data(withJSONObject: avatars)

        // Inject future rarity-5 weapon (skipped) + non-integer metadata key
        var weapons = try #require(JSONSerialization.jsonObject(with: files[.weapons]!) as? [String: Any])
        var futureWeapon = try #require(weapons["19991"] as? [String: Any])
        futureWeapon["Rarity"] = 5
        weapons["29991"] = futureWeapon
        weapons["_meta"] = "ignore-me"
        files[.weapons] = try JSONSerialization.data(withJSONObject: weapons)

        // Inject future Enka property ID + non-string entry in locs.json
        var props = try #require(JSONSerialization.jsonObject(with: files[.property]!) as? [String: Any])
        props["99901"] = ["Name": "PROP_CHRONO_DMG"]
        props["_schema"] = 2
        files[.property] = try JSONSerialization.data(withJSONObject: props)

        var locs = try #require(JSONSerialization.jsonObject(with: files[.locs]!) as? [String: Any])
        var en = try #require(locs["en"] as? [String: Any])
        en["FUTURE_30_AGENT"] = "Chrono Ranger"
        en["PROP_CHRONO_DMG"] = "Chrono DMG"
        en["NESTED_FUTURE_OBJ"] = ["plural": "items"]
        locs["en"] = en
        files[.locs] = try JSONSerialization.data(withJSONObject: locs)

        let tables = try EnkaTables(files: files)
        #expect(tables.agentName(AgentID(9991)) == "Fixture Agent")
        #expect(tables.agentName(AgentID(19991)) == "Chrono Ranger")
        #expect(tables.agentName(AgentID(19992)) == nil)
        #expect(tables.statName(propertyID: 99901) == "Chrono DMG")
        #expect(tables.engineName(id: 19991) == "Fixture Engine")
        #expect(tables.engineName(id: 29991) == nil)
    }

    @Test func decodesPublishedTablesStemEnkaV1SchemaWithoutFallingBackToUpstream() async throws {
        let cache = EnkaFixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        var tablesMap: [String: Any] = [:]
        for file in EnkaTableFile.allCases {
            let data = try Fixture.data("Enka/tables-update/\(file.fileName)")
            tablesMap[file.rawValue] = try JSONSerialization.jsonObject(with: data)
        }
        let publishedEnkaV1 = try JSONSerialization.data(withJSONObject: [
            "schemaVersion": 1,
            "generatedAt": "2026-12-17T18:00:00Z",
            "tables": tablesMap,
        ])
        let server = StubServer { request in
            if request.url == EnkaTables.defaultOTAURL {
                return .json(200, publishedEnkaV1, headers: ["ETag": #"W/"enka-tables-v1""#])
            }
            return .json("must not fall back to upstream", status: 500)
        }

        let tables = await EnkaTables.refreshed(session: server.session, cacheDirectory: cache,
                                                now: { CatalogSample.fixtureNow })
        #expect(server.requests.map(\.url) == [EnkaTables.defaultOTAURL])
        #expect(tables.agentName(AgentID(9991)) == "Fixture Agent")
        #expect(tables.engineName(id: 19991) == "Fixture Engine")
        #expect(EnkaTables.cached(in: cache).agentName(AgentID(9991)) == "Fixture Agent")
    }

    @Test func parseOTABundleRejectsBooleanStringFloatAndNullSchemaVersions() throws {
        var tablesMap: [String: Any] = [:]
        for file in EnkaTableFile.allCases {
            let data = try Fixture.data("Enka/tables-update/\(file.fileName)")
            tablesMap[file.rawValue] = try JSONSerialization.jsonObject(with: data)
        }

        let invalidVersions: [Any] = [true, false, "1", "2", 1.5, NSNull(), 0, 2, [1], ["version": 1]]
        for invalid in invalidVersions {
            let payload = try JSONSerialization.data(withJSONObject: [
                "schemaVersion": invalid,
                "generatedAt": "2026-12-19T12:00:00Z",
                "tables": tablesMap,
            ])
            #expect(EnkaTables.parseOTABundle(payload) == nil)
        }

        let tablesJSON = String(decoding: try JSONSerialization.data(withJSONObject: tablesMap), as: UTF8.self)
        for literal in ["true", "false", #""1""#, #""2""#, "1.5", "null"] {
            let raw = #"{"schemaVersion":\#(literal),"generatedAt":"2026-12-19T12:00:00Z","tables":\#(tablesJSON)}"#
            #expect(EnkaTables.parseOTABundle(Data(raw.utf8)) == nil)
        }
        let omittedVersion = try JSONSerialization.data(withJSONObject: ["tables": tablesMap])
        #expect(EnkaTables.parseOTABundle(omittedVersion) != nil)
    }

    @Test func parseOTABundleSupportsFractionalSecondISO8601AndRejectsInvalidGeneratedAt() throws {
        let fractional = try Self.otaBundle(generatedAt: "2026-12-19T12:00:00.123Z")
        let parsedFractional = try #require(EnkaTables.parseOTABundle(fractional))
        let expectedFractional = try Date.ISO8601FormatStyle(includingFractionalSeconds: true)
            .parse("2026-12-19T12:00:00.123Z")
        #expect(parsedFractional.generatedAt == expectedFractional)

        let offsetFractional = try Self.otaBundle(generatedAt: "2026-12-19T12:00:00.250+08:00")
        let parsedOffset = try #require(EnkaTables.parseOTABundle(offsetFractional))
        let expectedOffset = try Date.ISO8601FormatStyle(includingFractionalSeconds: true)
            .parse("2026-12-19T12:00:00.250+08:00")
        #expect(parsedOffset.generatedAt == expectedOffset)

        var files: [String: Any] = [:]
        for file in EnkaTableFile.allCases {
            files[file.fileName] = try JSONSerialization.jsonObject(with: try Fixture.data("Enka/tables-update/\(file.fileName)"))
        }
        for invalidDate in [12345 as Any, true as Any, "not-a-date" as Any] {
            let payload = try JSONSerialization.data(withJSONObject: [
                "schemaVersion": 1,
                "generatedAt": invalidDate,
                "files": files,
            ])
            #expect(EnkaTables.parseOTABundle(payload) == nil)
        }
    }
}
