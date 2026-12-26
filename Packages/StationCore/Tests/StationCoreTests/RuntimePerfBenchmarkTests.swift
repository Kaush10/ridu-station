import Foundation
import Testing
@testable import StationCore

/// Repeatable release-mode benchmark suite for StationCore hot paths.
/// Run with: `swift test -c release --package-path Packages/StationCore --filter RuntimePerfBenchmarkTests`
@Suite(.serialized)
struct RuntimePerfBenchmarkTests {
    private static let deepRosterIDs: Set<AgentID> = Set([
        1011, 1021, 1031, 1041, 1051, 1061, 1071, 1091, 1101, 1111, 1131, 1141, 1151, 1161, 1171, 1181,
        1191, 1201, 1211, 1221, 1241, 1251, 1261, 1271, 1291, 1301, 1311, 1321, 1331, 1351, 1361, 1371,
        1381, 1391, 1401, 1411, 1451, 1481,
    ].map(AgentID.init(_:)))

    private struct Stats {
        let samplesMs: [Double]
        var median: Double { sorted[sorted.count / 2] }
        var p95: Double { sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))] }
        var minVal: Double { sorted.first ?? 0 }
        var maxVal: Double { sorted.last ?? 0 }
        private var sorted: [Double] { samplesMs.sorted() }

        func line(_ name: String, work: String) -> String {
            String(
                format: "BENCH %-28s median=%7.3f ms  p95=%7.3f ms  range=[%7.3f..%7.3f] ms  n=%d  (%@)",
                (name as NSString).utf8String!, median, p95, minVal, maxVal, samplesMs.count, work
            )
        }
    }

    private static var fullBench: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["RIDU_BENCH"] == "1"
        #else
        true
        #endif
    }

    private func measure(warmup: Int = 2, runs: Int = 9, _ body: () throws -> Int) rethrows -> (Stats, Int) {
        let effectiveWarmup = Self.fullBench ? warmup : 0
        let effectiveRuns = Self.fullBench ? runs : 1
        var check = 0
        for _ in 0..<effectiveWarmup {
            check &+= try body()
        }
        let clock = ContinuousClock()
        var times: [Double] = []
        times.reserveCapacity(effectiveRuns)
        for _ in 0..<effectiveRuns {
            let start = clock.now
            check &+= try body()
            let elapsed = start.duration(to: clock.now)
            let ms = Double(elapsed.components.seconds) * 1_000 + Double(elapsed.components.attoseconds) / 1e15
            times.append(ms)
        }
        return (Stats(samplesMs: times), check)
    }

    private func measureAsync(warmup: Int = 2, runs: Int = 9, _ body: () async throws -> Int) async rethrows -> (Stats, Int) {
        let effectiveWarmup = Self.fullBench ? warmup : 0
        let effectiveRuns = Self.fullBench ? runs : 1
        var check = 0
        for _ in 0..<effectiveWarmup {
            check &+= try await body()
        }
        let clock = ContinuousClock()
        var times: [Double] = []
        times.reserveCapacity(effectiveRuns)
        for _ in 0..<effectiveRuns {
            let start = clock.now
            check &+= try await body()
            let elapsed = start.duration(to: clock.now)
            let ms = Double(elapsed.components.seconds) * 1_000 + Double(elapsed.components.attoseconds) / 1e15
            times.append(ms)
        }
        return (Stats(samplesMs: times), check)
    }

    @Test func catalogAndEnkaDecode() throws {
        let catalogBytes = CatalogResource.data("catalog.json")
        let (catStats, catCheck) = try measure(warmup: 2, runs: 9) {
            let decoded = try PublicCatalog.decode(catalogBytes)
            return decoded.agents.count &+ decoded.wEngines.count &+ decoded.discSets.count
        }
        #expect(catCheck > 0)
        print(catStats.line("CatalogDecode", work: "\(catalogBytes.count) B"))

        let enkaDir = Fixture.packageRoot.appending(path: "Sources/StationCore/Bundled/Enka")
        var files: [EnkaTableFile: Data] = [:]
        var totalBytes = 0
        for file in EnkaTableFile.allCases {
            let data = try Data(contentsOf: enkaDir.appending(path: file.fileName))
            files[file] = data
            totalBytes += data.count
        }
        let (enkaStats, enkaCheck) = try measure(warmup: 2, runs: 9) {
            let tables = try EnkaTables(files: files)
            return tables.agents.count &+ tables.engines.count &+ tables.discSets.count
        }
        #expect(enkaCheck > 0)
        print(enkaStats.line("EnkaTablesDecode", work: "\(totalBytes) B, 8 files"))
    }

    @Test func rosterPullAdvisorDeepRoster() {
        let scorer = TeamScoringEngine(catalog: .bundled)
        let advisor = RosterPullAdvisor(scorer: scorer)
        var lastCount = 0
        let (stats, check) = measure(warmup: 1, runs: 7) {
            let picks = advisor.recommendations(for: Self.deepRosterIDs)
            lastCount = picks.count
            return picks.reduce(0) { $0 &+ $1.agentID.rawValue &+ $1.openedMatchups.count &+ $1.improvedMatchups.count }
        }
        #expect(lastCount > 0)
        #expect(check != 0)
        print(stats.line("RosterPullAdvisor_38", work: "38 owned -> \(lastCount) candidates"))
    }

    @Test func endgameAllocatorRankedAndCreative() throws {
        let scorer = TeamScoringEngine(catalog: .bundled)
        let allocator = EndgameTeamAllocator(scorer: scorer)
        let names = ["Sacrifice Bringer", "Miasma Priest", "Typhon Destroyer"]
        let rooms = try names.map { name in
            try EndgameTeamAllocator.Encounter(id: name, profile: #require(scorer.boss(named: name)))
        }
        let (rankedStats, rankedCheck) = try measure(warmup: 1, runs: 7) {
            let result = try allocator.allocate(roster: Self.deepRosterIDs, encounters: rooms, limit: 10, mode: .ranked)
            return result.options.reduce(0) { $0 &+ $1.score }
        }
        #expect(rankedCheck > 0)
        print(rankedStats.line("EndgameAlloc_Ranked_38", work: "3 rooms, 38 agents, top 10"))

        let (creativeStats, creativeCheck) = try measure(warmup: 1, runs: 7) {
            let result = try allocator.allocate(roster: Self.deepRosterIDs, encounters: rooms, limit: 10, mode: .creative())
            return result.options.reduce(0) { $0 &+ $1.score }
        }
        #expect(creativeCheck > 0)
        print(creativeStats.line("EndgameAlloc_Creative_38", work: "3 rooms, 38 agents, top 10"))
    }

    @Test func pullLuckWalkUncached() {
        var pullCount = 1490
        let (stats, check) = measure(warmup: 1, runs: 7) {
            pullCount += 1
            let p = PullLuck.percentile(of: 18, in: pullCount, guaranteed: false, model: .exclusive)
            return Int((p * 1000).rounded())
        }
        #expect(check > 0)
        print(stats.line("PullLuck_Walk_1500", work: "1500 pulls, 18 S-ranks, cold DP"))
    }

    @Test func pullHistorySummaryLogAndVerifiedPity() {
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        let channels: [SignalChannel] = [.exclusive, .wEngine, .stable, .bangboo]
        var records: [PullRecord] = []
        records.reserveCapacity(10_000)
        for i in 1...10_000 {
            let channel = channels[i % 4]
            let isS = (i % 240) == 0
            let isA = !isS && (i % 10) == 0
            let rarity: Rarity = isS ? .s : (isA ? .a : .b)
            let itemID = isS ? (i % 480 == 0 ? 1021 : 1091) : (isA ? 1011 : 12001)
            records.append(PullRecord(
                id: PullID(rawValue: UInt64(i)),
                channel: channel,
                itemID: itemID,
                name: "Item \(itemID)",
                kind: channel == .wEngine ? .wEngine : (channel == .bangboo ? .bangboo : .agent),
                rarity: rarity,
                time: baseDate.addingTimeInterval(Double(i) * 60)
            ))
        }
        let history = PullHistory(records: records)
        let standardPool = PublicCatalog.bundled.standardPool.itemIDs
        let (stats, check) = measure(warmup: 2, runs: 9) {
            var acc = 0
            for ch in channels {
                let sum = history.summary(of: ch, standardPool: standardPool)
                let log = history.log(of: ch, standardPool: standardPool)
                acc &+= sum.totalPulls &+ sum.sRanks.count &+ log.count
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("PullHistory_10k_SummaryLog", work: "10k pulls x 4 channels"))
    }

    @Test func codexAndAgentSearchInteractive() {
        let catalog = PublicCatalog.bundled
        let engine = CodexSearchEngine(catalog: catalog)
        let queries: [CodexSearchQuery] = [
            CodexSearchQuery(category: .agents, text: "mi"),
            CodexSearchQuery(category: .agents, text: "miy"),
            CodexSearchQuery(category: .agents, text: "miyabi"),
            CodexSearchQuery(category: .agents, text: "ice", tokens: [.rank(.s)]),
            CodexSearchQuery(category: .agents, text: "", tokens: [.specialty(.anomaly), .attribute(.ice)]),
            CodexSearchQuery(category: .wEngines, text: "deep"),
            CodexSearchQuery(category: .wEngines, text: "visitor", tokens: [.rank(.s)]),
            CodexSearchQuery(category: .wEngines, text: "", tokens: [.specialty(.attack)]),
            CodexSearchQuery(category: .driveDiscs, text: "wood"),
            CodexSearchQuery(category: .driveDiscs, text: "astral"),
            CodexSearchQuery(category: .bosses, text: "butcher"),
            CodexSearchQuery(category: .bosses, text: "ice", tokens: [.weakness(.ice)]),
            CodexSearchQuery(category: .bangboos, text: "shark"),
            CodexSearchQuery(category: .bangboos, text: "", tokens: [.attribute(.ice)]),
        ]
        let (codexStats, codexCheck) = measure(warmup: 2, runs: 9) {
            var total = 0
            for _ in 0..<10 {
                for q in queries {
                    let res = engine.search(q)
                    total &+= res.matches.count &+ res.filterSuggestions.count
                }
            }
            return total
        }
        #expect(codexCheck > 0)
        print(codexStats.line("CodexSearch_140Queries", work: "14 queries x 10 reps"))

        let agentQueries: [AgentSearchQuery] = [
            AgentSearchQuery(text: "mi"),
            AgentSearchQuery(text: "miyabi"),
            AgentSearchQuery(text: "fire", tokens: [.rank(.s)]),
            AgentSearchQuery(text: "", tokens: [.specialty(.anomaly), .built]),
            AgentSearchQuery(text: "zzz_nomatch", tokens: [.attribute(.ice)]),
        ]
        let (agentStats, agentCheck) = measure(warmup: 2, runs: 9) {
            var total = 0
            for _ in 0..<20 {
                for q in agentQueries {
                    let res = AgentSearchEngine.search(q, in: catalog.agents, builtAgentIDs: Self.deepRosterIDs)
                    total &+= res.matches.count &+ res.filterSuggestions.count
                }
            }
            return total
        }
        #expect(agentCheck > 0)
        print(agentStats.line("AgentSearch_100Queries", work: "5 queries x 20 reps"))
    }

    @Test func discGradingAndCodexBoardFacts() throws {
        let catalog = PublicCatalog.bundled
        let profiles = catalog.buildProfiles
        let discSetIDs = catalog.discSets.map(\.id)
        let engineIDs = catalog.wEngines.map(\.id)
        var builds: [AgentBuild] = []
        var roster = AgentRoster()
        let uid = GameUID(rawValue: "1000000001")!
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        for (idx, agentID) in Self.deepRosterIDs.sorted().enumerated() {
            let setA = discSetIDs[idx % discSetIDs.count]
            let setB = discSetIDs[(idx + 1) % discSetIDs.count]
            let discs: [DriveDisc] = try DiscSlot.allCases.enumerated().map { sIdx, slot in
                let mainStat: StatKind = switch slot {
                case .one: .flatHP
                case .two: .flatATK
                case .three: .flatDEF
                case .four: .critRate
                case .five: .iceDMG
                case .six: .atkPercent
                }
                let subs: [DiscSubstat] = [
                    DiscSubstat(StatAmount(mainStat == .critRate ? .flatATK : .critRate, 7.2), rolls: .exact(3)),
                    DiscSubstat(StatAmount(.critDMG, 14.4), rolls: .exact(3)),
                    DiscSubstat(StatAmount(mainStat == .atkPercent ? .flatHP : .atkPercent, 6.0), rolls: .exact(2)),
                    DiscSubstat(StatAmount(.anomalyProficiency, 9.0), rolls: .exact(1)),
                ]
                return try #require(DriveDisc(
                    slot: slot,
                    setID: sIdx < 4 ? setA : setB,
                    rarity: .s,
                    level: 15,
                    main: StatAmount(mainStat, 30),
                    subs: subs
                ))
            }
            let engine = EquippedEngine(id: engineIDs[idx % engineIDs.count], rarity: .s, level: 60, modification: 5, refinement: 1)
            let build = try #require(AgentBuild(
                agentID: agentID,
                source: .enka,
                level: 60,
                mindscape: 0,
                engine: engine,
                discs: discs,
                skills: [.core: 7],
                stats: [.critRate: 72.0, .critDMG: 145.0, .atk: 3000.0, .anomalyProficiency: 200.0]
            ))
            builds.append(build)
            roster.recordBuild(build, readAt: now)
        }

        let agentProfiles: [(AgentBuild, AgentBuildProfile?)] = builds.map { build in
            let known = catalog.agent(build.agentID)
            return (build, profiles.profile(for: build.agentID, specialty: known?.specialty, attribute: known?.attribute))
        }

        let (gradeStats, gradeCheck) = measure(warmup: 2, runs: 9) {
            var acc = 0
            for _ in 0..<20 {
                for (build, profile) in agentProfiles {
                    if case .graded(let report) = DiscGradingEngine.grade(build, profile: profile) {
                        acc &+= Int((report.score * 1000).rounded())
                    }
                }
            }
            return acc
        }
        #expect(gradeCheck > 0)
        print(gradeStats.line("DiscGrading_38x20", work: "38 builds x 20 reps = 760 grades"))

        let (factsStats, factsCheck) = measure(warmup: 2, runs: 9) {
            var acc = 0
            for _ in 0..<20 {
                let facts = CodexBoardFacts(catalog: catalog, roster: roster, uid: uid)
                acc &+= facts.wEngines.count &+ facts.driveDiscs.count &+ facts.bosses.count
            }
            return acc
        }
        #expect(factsCheck > 0)
        print(factsStats.line("CodexBoardFacts_x20", work: "38 builds x 20 reps"))
    }

    @Test func companionCacheMemoryHits() async throws {
        let folder = TemporaryFolder()
        let cache = CompanionCache<String>(
            directory: folder.url,
            namespace: "bench",
            freshFor: 3600,
            now: { Date(timeIntervalSince1970: 1_700_000_000) }
        )
        for i in 0..<32 {
            _ = try await cache.value(for: "key-\(i)") { "payload-\(i)" }
        }
        let (stats, check) = try await measureAsync(warmup: 1, runs: 7) {
            var acc = 0
            for _ in 0..<10 {
                for i in 0..<32 {
                    let v = try await cache.value(for: "key-\(i)") { "unexpected" }
                    acc &+= v.utf8.count
                }
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("CompanionCache_320MemHits", work: "320 in-memory hits with disk file"))
    }

    @Test func signatureAgentFastPathMatchesEnkaConvention() throws {
        func makeEngine(rarity: Rarity, file: String) throws -> CatalogWEngine {
            let url = try #require(URL(string: "https://enka.network/ui/zzz/\(file)"))
            return CatalogWEngine(id: 1, name: "Test", rarity: rarity, specialty: .attack, icon: url)
        }
        #expect(try makeEngine(rarity: .s, file: "Weapon_S_1161.png").signatureAgent == AgentID(1161))
        #expect(try makeEngine(rarity: .a, file: "Weapon_A_1011.png").signatureAgent == AgentID(1011))
        #expect(try makeEngine(rarity: .a, file: "Weapon_S_1161.png").signatureAgent == nil)
        #expect(try makeEngine(rarity: .b, file: "Weapon_B_1011.png").signatureAgent == nil)
        #expect(try makeEngine(rarity: .s, file: "Weapon_S_116.png").signatureAgent == nil)
        #expect(try makeEngine(rarity: .s, file: "Weapon_S_116a.png").signatureAgent == nil)
        #expect(try makeEngine(rarity: .s, file: "Weapon_S_1161.jpg").signatureAgent == nil)
    }

    @Test func rosterAndSnapshotHistoryPreserveValueSemantics() throws {
        var a = AgentRoster()
        let b = a
        #expect(a == b)
        a.recordAgents([
            HoYoLABAgentSummary(id: AgentID(1011), name: "Anby", level: 60, mindscape: 6, rarity: .a,
                                attribute: .electric, specialty: .stun)
        ], readAt: Date(timeIntervalSince1970: 1_700_000_000))
        #expect(a != b)
        #expect(b.agents == nil)

        var h1 = BuildSnapshotHistory()
        let h2 = h1
        #expect(h1 == h2)
        let uid = try #require(GameUID(rawValue: "1000000001"))
        let build = try #require(AgentBuild(
            agentID: AgentID(1011),
            source: .enka,
            level: 60,
            mindscape: 6,
            engine: nil,
            discs: [],
            skills: [:],
            stats: [.atk: 2000]
        ))
        let grade = DiscGradingEngine.grade(build, profile: nil)
        let snapshot = BuildSnapshot(build: build, grade: grade, takenAt: Date(timeIntervalSince1970: 1_700_000_000))
        h1.record(snapshot, for: uid)
        #expect(h1 != h2)
        #expect(h2.snapshots(of: AgentID(1011), for: uid).isEmpty)
    }
}
