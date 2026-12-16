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

        #expect(server.requests.map(\.url.absoluteString).sorted() == Self.tableURLs)
        #expect(server.requests.allSatisfy { $0.header("User-Agent") == "StationPublic/1.0" })
        #expect(tables.agentName(AgentID(9991)) == "Fixture Agent")
        #expect(tables.engineName(id: 19991) == "Fixture Engine")
        #expect(tables.agentName(AgentID(1091)) == nil)
        #expect(EnkaTables.cached(in: cache).agentName(AgentID(9991)) == "Fixture Agent")
        let stats = try StatCalculator(tables: tables).stats(
            for: AgentID(9991), progression: try #require(.init(level: 60, promotion: 6, coreEnhancement: 0)),
            engine: EquippedEngine(id: 19991, rarity: .s, level: 60, modification: 5, refinement: 1), discs: [])
        #expect(stats[.atk] == 1053)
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
}
