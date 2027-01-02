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
                    DiscSubstat(mainStat == .critRate ? StatAmount(.flatATK, 57) : StatAmount(.critRate, 7.2), rolls: .exact(3)),
                    DiscSubstat(StatAmount(.critDMG, 14.4), rolls: .exact(3)),
                    DiscSubstat(mainStat == .atkPercent ? StatAmount(.flatHP, 224) : StatAmount(.atkPercent, 6), rolls: .exact(2)),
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
        func makeEngine(rarity: Rarity, url: URL) -> CatalogWEngine {
            CatalogWEngine(id: 1, name: "Test", rarity: rarity, specialty: .attack, icon: url)
        }
        func makeEngine(rarity: Rarity, file: String) throws -> CatalogWEngine {
            let url = try #require(URL(string: "https://enka.network/ui/zzz/\(file)"))
            return makeEngine(rarity: rarity, url: url)
        }
        #expect(try makeEngine(rarity: .s, file: "Weapon_S_1161.png").signatureAgent == AgentID(1161))
        #expect(try makeEngine(rarity: .a, file: "Weapon_A_1011.png").signatureAgent == AgentID(1011))
        #expect(try makeEngine(rarity: .a, file: "Weapon_S_1161.png").signatureAgent == nil)
        #expect(try makeEngine(rarity: .b, file: "Weapon_B_1011.png").signatureAgent == nil)
        #expect(try makeEngine(rarity: .s, file: "Weapon_S_116.png").signatureAgent == nil)
        #expect(try makeEngine(rarity: .s, file: "Weapon_S_116a.png").signatureAgent == nil)
        #expect(try makeEngine(rarity: .s, file: "Weapon_S_1161.jpg").signatureAgent == nil)
        #expect(try makeEngine(rarity: .s, url: #require(URL(string: "http://enka.network/ui/zzz/Weapon_S_1161.png"))).signatureAgent == AgentID(1161))
        #expect(try makeEngine(rarity: .s, url: #require(URL(string: "https://enka.network/ui/zzz/Weapon_S_1161.png?v=2#img"))).signatureAgent == AgentID(1161))
        #expect(try makeEngine(rarity: .s, url: #require(URL(string: "https://enka.network/ui/zzz/Weapon_S_1161.png/"))).signatureAgent == AgentID(1161))
        #expect(try makeEngine(rarity: .s, url: #require(URL(string: "https://enka.network/ui/zzz/Weapon_S_1161%2Epng"))).signatureAgent == AgentID(1161))
        let base = try #require(URL(string: "https://enka.network/ui/zzz/"))
        let relative = try #require(URL(string: "Weapon_S_1161.png", relativeTo: base))
        #expect(makeEngine(rarity: .s, url: relative).signatureAgent == AgentID(1161))
        #expect(try makeEngine(rarity: .s, url: #require(URL(string: "https://enka.network"))).signatureAgent == nil)
    }

    @Test func companionURLHttpsFastPathMatchesFoundationRules() throws {
        let valid = [
            "https://enka.network/ui/zzz/IconRole01.png",
            "HTTPS://ENKA.NETWORK/ui/zzz/IconRole01.png",
            "https://enka.network:443/ui/zzz/Icon.png?v=1#top",
            "https://[::1]/icon.png",
        ]
        for raw in valid {
            let url = try #require(URL(string: raw))
            #expect(CompanionURL.https(url) == url)
        }
        let rejected = [
            "http://enka.network/ui/zzz/Icon.png",
            "https://user@enka.network/ui/zzz/Icon.png",
            "https://user:pass@enka.network/ui/zzz/Icon.png",
            "https:///missing-host.png",
            "ftp://enka.network/ui/zzz/Icon.png",
        ]
        for raw in rejected {
            let url = try #require(URL(string: raw))
            #expect(CompanionURL.https(url) == nil)
        }
        let base = try #require(URL(string: "https://enka.network/ui/"))
        let rel = try #require(URL(string: "zzz/Icon.png", relativeTo: base))
        #expect(CompanionURL.https(rel) == rel)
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

    @Test func pullLuckRenewalDPMatchesStepByStepReference() {
        func stepByStepPercentile(observed: Int, pulls: Int, guaranteed: Bool, model: PityModel) -> Double {
            guard pulls > 0 else { return 50 }
            let hard = model.hardPity
            let rate = model.featuredRate
            let slots = observed + 1
            let strideCount = hard * 2
            var prev = Array(repeating: 0.0, count: slots * strideCount)
            var next = Array(repeating: 0.0, count: slots * strideCount)
            prev[guaranteed ? hard : 0] = 1.0
            for _ in 0..<pulls {
                for i in next.indices { next[i] = 0 }
                for c in 0..<slots {
                    let base = c * strideCount
                    for g in 0..<2 {
                        let gBase = base + g * hard
                        let winRate = g == 1 ? 1.0 : rate
                        for p in 0..<hard {
                            let mass = prev[gBase + p]
                            guard mass > 0 else { continue }
                            let hit = model.rate(atPull: p + 1)
                            let miss = 1 - hit
                            if miss > 0 && p + 1 < hard {
                                next[gBase + p + 1] += mass * miss
                            }
                            if hit > 0 {
                                let featuredMass = mass * hit * winRate
                                if c + 1 < slots {
                                    next[(c + 1) * strideCount] += featuredMass
                                }
                                let offMass = mass * hit * (1 - winRate)
                                if offMass > 0 {
                                    next[base + hard] += offMass
                                }
                            }
                        }
                    }
                }
                swap(&prev, &next)
            }
            var below = 0.0
            for c in 0..<observed {
                for i in 0..<strideCount { below += prev[c * strideCount + i] }
            }
            var equal = 0.0
            for i in 0..<strideCount { equal += prev[observed * strideCount + i] }
            return (below + 0.5 * equal) * 100
        }

        let engine = GachaProbabilityEngine()
        let cases: [(SignalChannel, Int, Int, Bool)] = [
            (.exclusive, 40, 0, false),
            (.exclusive, 40, 1, true),
            (.exclusive, 180, 3, false),
            (.exclusive, 320, 4, true),
            (.wEngine, 240, 4, false),
            (.bangboo, 160, 2, false),
        ]
        for (channel, pulls, observed, guaranteed) in cases {
            let model = engine.model(for: channel)
            let ref = stepByStepPercentile(observed: observed, pulls: pulls, guaranteed: guaranteed, model: model)
            let fast = PullLuck.percentile(of: observed, in: pulls, guaranteed: guaranteed, model: model)
            #expect(abs(fast - ref) < 1e-9)
        }
    }

    @Test func fastPullHistoriesEncoderMatchesFoundationJSONAndEscaping() throws {
        let uid = try #require(GameUID(rawValue: "1000000042"))
        let baseDate = Date(timeIntervalSince1970: 1_735_689_600)
        var records: [PullRecord] = []
        for i in 0..<40 {
            let name = i == 0 ? "Quote \"A\" \\ Slash\nTab\tCtrl\u{01}" : "Agent \(i)"
            records.append(PullRecord(
                id: PullID(rawValue: 1_700_000_000_000_000_001 + UInt64(i)),
                channel: [.exclusive, .wEngine, .stable, .bangboo][i % 4],
                itemID: 1011 + (i % 5),
                name: name,
                kind: [.agent, .wEngine, .agent, .bangboo][i % 4],
                rarity: i == 5 ? .s : (i % 10 == 0 ? .a : .b),
                time: baseDate.addingTimeInterval(Double(i) * 60 + (i == 3 ? 0.5 : 0))
            ))
        }
        var archive = PublicArchive()
        archive.pulls.merge(records, for: uid)
        let exported = try PublicBackupCodec.export(archive, exportedAt: baseDate, timeZone: .gmt)
        let decoded = try PublicBackupCodec.decode(exported.data)
        #expect(decoded.archive == archive)
        // Standard JSONEncoder must produce byte-identical JSON to FastPullHistoriesEncoder.
        let standard = try StoreFiles.encoder().encode(archive)
        let fast = try StoreFiles.encodeArchive(archive)
        #expect(fast == standard)
    }

    @Test func fastUIGFParserMatchesStandardDecodingAcrossOrdersAndEscapes() throws {
        let uid = try #require(GameUID(rawValue: "1000000042"))
        let now = Date(timeIntervalSince1970: 1_767_225_600)
        let json = """
        {"info":{"export_timestamp":1767225600,"version":"v4.0"},"nap":[{"uid":"1000000042","timezone":8,"list":[
          {"gacha_type":"2","id":"1700000000000000003","item_id":"1091","name":"Miyabi","rank_type":"4","time":"2025-05-01 12:02:00"},
          {"gacha_type":"3","id":"1700000000000000002","item_id":"14109","name":"Hailstorm","rank_type":"4","time":"2025-05-01 12:01:00"},
          {"gacha_type":"102","id":"1700000000000000001","item_id":"1011","name":"RerunSkip","rank_type":"3","time":"2025-05-01 12:00:00"}
        ]}]}
        """
        let summary = try UIGFPullImport.read(Data(json.utf8), selected: uid, archive: PullHistory(), now: now)
        #expect(summary.addedCount == 2)
        #expect(summary.skippedReruns == 1)
        #expect(summary.history.records.map(\.id.rawValue) == [1_700_000_000_000_000_002, 1_700_000_000_000_000_003])

        let escaped = """
        {"info":{"export_timestamp":1767225600,"version":"v4.0"},"nap":[{"uid":"1000000042","timezone":0,"list":[
          {"gacha_type":"2","id":"1700000000000000010","item_id":"1091","name":"Miyabi \\"Frost\\"","rank_type":"4","time":"2025-05-01 12:00:00"}
        ]}]}
        """
        let escapedSummary = try UIGFPullImport.read(Data(escaped.utf8), selected: uid, archive: PullHistory(), now: now)
        #expect(escapedSummary.history.records.first?.name == #"Miyabi "Frost""#)
    }

    @Test func agentSearchCacheReflectsBuiltSetAndCatalogMutations() {
        let catalog = PublicCatalog.bundled
        let first = AgentSearchEngine.search(AgentSearchQuery(text: "", tokens: [.built]),
                                             in: catalog.agents, builtAgentIDs: [AgentID(1011)])
        let second = AgentSearchEngine.search(AgentSearchQuery(text: "", tokens: [.built]),
                                              in: catalog.agents, builtAgentIDs: [AgentID(1011), AgentID(1091)])
        #expect(first.matches.count == 1)
        #expect(second.matches.count == 2)
    }

    @Test func teamScoringEngineCacheHonorsOverrides() {
        let base = TeamScoringEngine(catalog: .bundled)
        let cached = TeamScoringEngine(catalog: .bundled)
        #expect(base.limitedAgentIDs == cached.limitedAgentIDs)
        let custom = TeamScoringEngine(
            catalog: .bundled,
            overrides: TeamCombatCatalog(bosses: ["custom": BossMatchupProfile(weaknesses: [.ice])])
        )
        #expect(custom.boss(named: "custom")?.weaknesses == [.ice])
        #expect(base.boss(named: "custom") == nil)
    }

    @Test func statKindFastTablesMatchDefinitions() {
        for lhs in StatKind.allCases {
            for rhs in StatKind.allCases {
                #expect((lhs.rawValueOrder < rhs.rawValueOrder) == (lhs.rawValue < rhs.rawValue))
            }
            for propID in lhs.propertyIDs {
                #expect(StatKind(propertyID: propID) == lhs)
            }
            #expect(String(describing: lhs.rawValueStaticUTF8) == lhs.rawValue)
        }
    }

    @Test func enkaShowcaseFastPathMatchesEscapesAndLossyFallback() throws {
        let uid = try #require(GameUID(rawValue: "1000000042"))
        let now = Date(timeIntervalSince1970: 1_767_225_600)
        let calc = StatCalculator(tables: .bundled)
        let cleanJSON = """
        {"uid":"1000000042","ttl":60,"PlayerInfo":{"SocialDetail":{"ProfileDetail":{"Uid":1000000042,"Nickname":"Proxy","Level":60,"ProfileId":0,"CallingCardId":3130001,"AvatarId":2021},"Desc":null},"ShowcaseDetail":{"AvatarList":[
          {"Id":1091,"Level":60,"PromotionLevel":6,"TalentLevel":1,"CoreSkillEnhancement":6,
           "SkillLevelList":[{"Index":0,"Level":12},{"Index":5,"Level":7}],
           "Weapon":{"Id":14109,"Level":60,"BreakLevel":5,"UpgradeLevel":1},
           "EquippedList":[{"Slot":1,"Equipment":{"Id":31041,"Level":15,
             "MainStatList":[{"PropertyId":11103,"PropertyValue":550}],
             "RandomPropertyList":[{"PropertyId":20103,"PropertyValue":240,"PropertyLevel":2}]}}]}
        ]}}}
        """
        let clean = try EnkaShowcase(response: Data(cleanJSON.utf8), uid: uid, calculator: calc, fetchedAt: now)
        #expect(clean.player.profilePictureID == nil)
        #expect(clean.player.signature == "")
        #expect(clean.builds.count == 1)
        #expect(clean.builds[0].discs.count == 1)

        // Escaped nickname + unresolved avatar triggers JSONDecoder fallback cleanly.
        let fallbackJSON = """
        {"uid":"1000000042","ttl":60,"PlayerInfo":{"SocialDetail":{"ProfileDetail":{"Uid":1000000042,"Nickname":"Proxy \\"One\\"","Level":60}},"ShowcaseDetail":{"AvatarList":[
          {"Id":999999}
        ]}}}
        """
        let fallback = try EnkaShowcase(response: Data(fallbackJSON.utf8), uid: uid, calculator: calc, fetchedAt: now)
        #expect(fallback.player.nickname == #"Proxy "One""#)
        #expect(fallback.unresolvedAgents == [AgentID(999999)])

        // Valid ignored fields (decimals/exponents, booleans, null, nested objects/arrays) decode cleanly.
        let validIgnored = """
        {"uid":"1000000042","ttl":60,"extraNum":-12.5e+2,"extraBool":true,"extraFalse":false,"extraNull":null,\
        "extraObj":{"a":[1,0,-3.25,"ok",{"nested":false}]},"PlayerInfo":{"SocialDetail":{"ProfileDetail":{"Uid":1000000042,"Nickname":"Proxy","Level":60}}}}
        """
        let decodedValid = try EnkaShowcase(response: Data(validIgnored.utf8), uid: uid, calculator: calc, fetchedAt: now)
        #expect(decodedValid.player.nickname == "Proxy")

        // Malformed ignored fields and invalid strings must fall back to JSONDecoder and throw .malformedResponse.
        let malformedCases = [
            #"{"extra": garbage,"PlayerInfo":{"SocialDetail":{"ProfileDetail":{"Nickname":"Proxy","Level":60}}}}"#,
            #"{"extra": 123abc,"PlayerInfo":{"SocialDetail":{"ProfileDetail":{"Nickname":"Proxy","Level":60}}}}"#,
            #"{"extra": tru,"PlayerInfo":{"SocialDetail":{"ProfileDetail":{"Nickname":"Proxy","Level":60}}}}"#,
            #"{"extra": {],"PlayerInfo":{"SocialDetail":{"ProfileDetail":{"Nickname":"Proxy","Level":60}}}}"#,
            #"{"extra": [1, 2},"PlayerInfo":{"SocialDetail":{"ProfileDetail":{"Nickname":"Proxy","Level":60}}}}"#,
            #"{"extra": {"a": garbage},"PlayerInfo":{"SocialDetail":{"ProfileDetail":{"Nickname":"Proxy","Level":60}}}}"#,
            "{\"PlayerInfo\":{\"SocialDetail\":{\"ProfileDetail\":{\"Nickname\":\"bad\u{07}ctrl\",\"Level\":60}}}}",
        ]
        for bad in malformedCases {
            #expect(throws: EnkaError.malformedResponse) {
                _ = try EnkaShowcase(response: Data(bad.utf8), uid: uid, calculator: calc, fetchedAt: now)
            }
        }
    }

    @Test func publicCatalogBuildProfilesCacheHonorsOverrides() throws {
        let base = PublicCatalog.bundled
        let targetID = AgentID(1091)
        let customSet: Set<Int> = [base.discSets[0].id]
        let customized = try PublicCatalog(
            generatedAt: base.generatedAt,
            agents: base.agents,
            wEngines: base.wEngines,
            bangboos: base.bangboos,
            discSets: base.discSets,
            coming: base.coming,
            codes: base.codes,
            endgame: base.endgame,
            standardPool: base.standardPool,
            teamCombat: base.teamCombat,
            patchVersion: base.patchVersion,
            buildOverrides: [targetID: CatalogBuildOverride(preferredFourPiece: customSet)],
            buildProfileOverrides: base.buildProfileOverrides
        )
        let first = customized.buildProfiles
        let second = customized.buildProfiles
        #expect(first == second)
        #expect(first[targetID]?.preferredFourPiece == customSet)
        #expect(base.buildProfiles[targetID]?.preferredFourPiece != customSet)
    }

    @Test func slotEffectiveRollsMatchesFullGradeIncludingOvercapsAndNonEnkaBuilds() throws {
        let catalog = PublicCatalog.bundled
        let profiles = catalog.buildProfiles
        let discSetID = catalog.discSets[0].id
        let engineID = catalog.wEngines[0].id
        let miyabi = AgentID(1091)
        let known = try #require(catalog.agent(miyabi))
        let profile = try #require(profiles.profile(for: miyabi, specialty: known.specialty, attribute: known.attribute))

        let discs: [DriveDisc] = try DiscSlot.allCases.map { slot in
            let mainStat: StatKind = switch slot {
            case .one: .flatHP
            case .two: .flatATK
            case .three: .flatDEF
            case .four: .critRate
            case .five: .iceDMG
            case .six: .atkPercent
            }
            let subs: [DiscSubstat] = [
                DiscSubstat(mainStat == .critRate ? StatAmount(.flatATK, 57) : StatAmount(.critRate, 7.2), rolls: .exact(3)),
                DiscSubstat(StatAmount(.critDMG, 14.4), rolls: .exact(3)),
                DiscSubstat(mainStat == .atkPercent ? StatAmount(.flatHP, 224) : StatAmount(.atkPercent, 6), rolls: .exact(2)),
                DiscSubstat(StatAmount(.anomalyProficiency, 9.0), rolls: .exact(1)),
            ]
            return try #require(DriveDisc(slot: slot, setID: discSetID, rarity: .s, level: 15,
                                          main: StatAmount(mainStat, 30), subs: subs))
        }
        let engine = EquippedEngine(id: engineID, rarity: .s, level: 60, modification: 5, refinement: 1)

        // Overcapped crit rate + kit requirement build (Enka exact) and HoYoLAB source build.
        for source in [BuildSource.enka, BuildSource.hoyolab] {
            let build = try #require(AgentBuild(
                agentID: miyabi, source: source, level: 60, mindscape: 0, engine: engine, discs: discs,
                skills: [.core: 7], stats: [.critRate: 112.0, .critDMG: 160.0, .atk: 3100.0, .anomalyProficiency: 250.0]
            ))
            let fast = DiscGradingEngine.slotEffectiveRolls(build, profile: profile)
            let fullReport = try #require(DiscGradingEngine.grade(build, profile: profile).report)
            let fullBySlot = Dictionary(uniqueKeysWithValues: fullReport.slots.map { ($0.slot, $0.effectiveRolls) })
            #expect(fast.0 == fullBySlot[.one])
            #expect(fast.1 == fullBySlot[.two])
            #expect(fast.2 == fullBySlot[.three])
            #expect(fast.3 == fullBySlot[.four])
            #expect(fast.4 == fullBySlot[.five])
            #expect(fast.5 == fullBySlot[.six])
        }
    }

    @Test func redactorFastFiltersMatchSensitiveEdgeCases() throws {
        // Stripping userinfo before `uid/` must still redact the resulting `/uid/<digits>` path.
        let joined = StationRedactor.redact("https://secret-user@uid/12345")
        #expect(!joined.contains("secret-user"))
        #expect(!joined.contains("12345"))
        #expect(joined.contains("/uid/[REDACTED]"))

        // Uppercase headers/tokens and plain URLs without query/userinfo.
        #expect(!StationRedactor.redact("COOKIE: ltoken_v2=SECRET123").contains("SECRET123"))
        #expect(!StationRedactor.redact("BASIC dXNlcjpwYXNzMTIzNA==").contains("dXNlcjpwYXNzMTIzNA=="))
        let plainURL = try #require(URL(string: "https://enka.network/api/zzz/uid/1000000042"))
        #expect(StationRedactor.redact(url: plainURL) == "https://enka.network/api/zzz/uid/[REDACTED]")
    }

    @Test func fastCatalogParserMatchesCanonicalJSONDecoder() throws {
        let data = CatalogResource.data("catalog.json")
        let fast = try #require(FastCatalogParser.decode(data))
        let canonical = try CatalogJSON.decoder.decode(PublicCatalog.self, from: data)
        #expect(fast == canonical)
    }

    @Test func fastEnkaTablesParserMatchesBundledTables() throws {
        let enkaDir = Fixture.packageRoot.appending(path: "Sources/StationCore/Bundled/Enka")
        var files: [EnkaTableFile: Data] = [:]
        for file in EnkaTableFile.allCases {
            files[file] = try Data(contentsOf: enkaDir.appending(path: file.fileName))
        }
        let locsData = try #require(files[.locs])
        let avatarsData = try #require(files[.avatars])
        let weaponsData = try #require(files[.weapons])
        let equipmentsData = try #require(files[.equipments])
        let propertyData = try #require(files[.property])
        let weaponLevelData = try #require(files[.weaponLevel])
        let weaponStarData = try #require(files[.weaponStar])
        let equipLevelData = try #require(files[.equipmentLevel])

        let locs = try #require(FastEnkaTablesParser.parseLocs(locsData))
        let canonicalLocsRoot = try #require(try JSONSerialization.jsonObject(with: locsData) as? [String: Any])
        let canonicalEN = try #require(canonicalLocsRoot["en"] as? [String: Any])
        let canonicalLocs = canonicalEN.compactMapValues { $0 as? String }
        #expect(locs == canonicalLocs)

        let resolve: (String) -> String? = { locs[$0] }
        let agents = try #require(FastEnkaTablesParser.parseAgents(avatarsData, name: resolve))
        let engines = try #require(FastEnkaTablesParser.parseEngines(weaponsData, name: resolve))
        let (discs, sets) = try #require(FastEnkaTablesParser.parseEquipments(equipmentsData, name: resolve))
        let props = try #require(FastEnkaTablesParser.parseProperties(propertyData, name: resolve))
        let levelRates = try #require(FastEnkaTablesParser.parseLevelRates(weaponLevelData))
        let discRates = try #require(FastEnkaTablesParser.parseLevelRates(equipLevelData))
        let starRates = try #require(FastEnkaTablesParser.parseEngineStars(weaponStarData))
        let bundled = EnkaTables.bundled
        #expect(agents.count == bundled.agents.count)
        for (id, a) in agents {
            let b = try #require(bundled.agents[id])
            #expect(a.name == b.name && a.specialty == b.specialty && a.damageStats == b.damageStats)
            #expect(a.baseProps == b.baseProps && a.growthProps == b.growthProps)
            #expect(a.promotionProps == b.promotionProps && a.coreProps == b.coreProps)
        }
        #expect(engines.count == bundled.engines.count)
        for (id, a) in engines {
            let b = try #require(bundled.engines[id])
            #expect(a.name == b.name && a.rarity == b.rarity && a.main == b.main && a.secondary == b.secondary)
        }
        #expect(discs.count == bundled.discs.count)
        #expect(sets.count == bundled.discSets.count)
        #expect(props == bundled.statNames)
        #expect(levelRates == bundled.engineLevelRates)
        #expect(discRates == bundled.discLevelRates)
        #expect(starRates.keys == bundled.engineStars.keys)
    }

    @Test func fastWatchWireCodecMatchesStandardJSONCodec() throws {
        let now = Date(timeIntervalSince1970: 1_767_225_600)
        let uid = try #require(GameUID(rawValue: "1000000042"))
        var snap = WatchStationSnapshot(
            syncedAt: now,
            proxyName: "Proxy",
            region: .america,
            themeAccent: .phosphorGreen,
            battery: .init(current: 180, max: 240, fullAt: now.addingTimeInterval(21_600), observedAt: now),
            dailies: .init(
                engagementCurrent: 300, engagementMax: 400, scratchCard: .scratched, videoStore: .running,
                checkInSignedToday: true, canClaimCheckIn: false, interKnotDaysLeft: 18,
                interKnotClaimedToday: true, resetsAt: now.addingTimeInterval(36_000)
            ),
            weeklies: .init(
                riduWeekly: .init(meter: .init(current: 900, max: 1300), resetsAt: now.addingTimeInterval(86_400)),
                lostVoidBounty: .init(meter: .init(current: 4, max: 4), resetsAt: now.addingTimeInterval(86_400)),
                notoriousHuntClears: 2, notoriousHuntMax: 3, weeklyResetsAt: now.addingTimeInterval(86_400)
            ),
            timers: [
                .init(kind: .doubleDrop, title: "Advanced Bounty", closesAt: now.addingTimeInterval(7_200)),
                .init(kind: .deadlyAssault(stars: 8, maxStars: 9), title: "Deadly Assault", closesAt: now.addingTimeInterval(14_400)),
                .init(kind: .shiyuDefense(.cleared(rating: .sPlus, frontier: 7, score: 54_200)), title: "Shiyu Defense", closesAt: now.addingTimeInterval(28_800)),
            ],
            uid: uid,
            revision: 42
        )
        snap.finishesUnlocked = true
        snap.isEstimate = false

        let fastData = try #require(FastWatchWireCodec.encode(snap))
        let standardDecoded = try JSONDecoder().decode(WatchStationSnapshot.self, from: fastData)
        #expect(standardDecoded == snap)

        let standardData = try JSONEncoder().encode(snap)
        let fastDecoded = try #require(FastWatchWireCodec.decode(standardData))
        #expect(fastDecoded == snap)
    }
}
