import Foundation
import Testing
@testable import StationCore

/// Paired Release microbenchmarks and parity checks for Wave 4 StationCore hot paths.
/// Run with: `RIDU_BENCH=1 swift test -c release --package-path Packages/StationCore --filter Wave4Core120HzPerfTests`
@Suite(.serialized)
struct Wave4Core120HzPerfTests {
    private static var fullBench: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["RIDU_BENCH"] == "1"
        #else
        true
        #endif
    }

    private struct Stats {
        let samplesMs: [Double]
        var p50: Double { sorted[sorted.count / 2] }
        var p95: Double { sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))] }
        var minVal: Double { sorted.first ?? 0 }
        var maxVal: Double { sorted.last ?? 0 }
        private var sorted: [Double] { samplesMs.sorted() }

        func line(_ name: String, work: String) -> String {
            String(
                format: "BENCH %-36s p50=%7.3f ms  p95=%7.3f ms  range=[%7.3f..%7.3f] ms  n=%d  (%@)",
                (name as NSString).utf8String!, p50, p95, minVal, maxVal, samplesMs.count, work
            )
        }
    }

    private func measure(warmup: Int = 2, runs: Int = 11, _ body: () throws -> Int) rethrows -> (Stats, Int) {
        let effectiveWarmup = Self.fullBench ? warmup : 0
        let effectiveRuns = Self.fullBench ? runs : 1
        var check = 0
        for _ in 0..<effectiveWarmup { check &+= try body() }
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

    private func measureAsync(warmup: Int = 1, runs: Int = 7, _ body: () async throws -> Int) async rethrows -> (Stats, Int) {
        let effectiveWarmup = Self.fullBench ? warmup : 0
        let effectiveRuns = Self.fullBench ? runs : 1
        var check = 0
        for _ in 0..<effectiveWarmup { check &+= try await body() }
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

    private static func loadBundledEnkaFiles() throws -> [EnkaTableFile: Data] {
        _ = EnkaTables.bundled
        let dir = Bundle.allBundles
            .compactMap { $0.resourceURL?.appending(path: "Bundled/Enka") }
            .first { FileManager.default.fileExists(atPath: $0.appending(path: "avatars.json").path) }
            ?? URL(filePath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appending(path: "Sources/StationCore/Bundled/Enka")
        var files: [EnkaTableFile: Data] = [:]
        for file in EnkaTableFile.allCases {
            files[file] = try Data(contentsOf: dir.appending(path: file.fileName))
        }
        return files
    }

    private static func makeLiveRealisticEnkaFiles() throws -> ([EnkaTableFile: Data], Data) {
        var files = try loadBundledEnkaFiles()
        // Real upstream Enka equipments.json includes Icon paths like "/ui/zzz/IconSuit01.png" (contains "1."),
        // and locs.json includes multi-language entries with decimal/exponent strings ("1.5", "2.0", "1er").
        if let eqObj = try JSONSerialization.jsonObject(with: try #require(files[.equipments])) as? [String: Any],
           var suits = eqObj["Suits"] as? [String: [String: Any]] {
            var mutableEq = eqObj
            for (id, var suit) in suits {
                suit["Icon"] = "/ui/zzz/IconSuit\(id)01.png"
                suits[id] = suit
            }
            mutableEq["Suits"] = suits
            files[.equipments] = try JSONSerialization.data(withJSONObject: mutableEq)
        }
        if let avObj = try JSONSerialization.jsonObject(with: try #require(files[.avatars])) as? [String: [String: Any]] {
            var mutableAv = avObj
            for (id, var agent) in avObj {
                agent["Icon"] = "/ui/zzz/IconRole\(id)01.png"
                mutableAv[id] = agent
            }
            files[.avatars] = try JSONSerialization.data(withJSONObject: mutableAv)
        }
        if let locObj = try JSONSerialization.jsonObject(with: try #require(files[.locs])) as? [String: [String: Any]] {
            var mutableLoc = locObj
            mutableLoc["fr"] = ["VER_NOTE": "Version 1.5 - 1er palier", "RATE_NOTE": "Bonus 2.0x"]
            mutableLoc["ja"] = ["VER_NOTE": "バージョン1.7"]
            files[.locs] = try JSONSerialization.data(withJSONObject: mutableLoc)
        }
        var otaTables: [String: Any] = [:]
        for (file, data) in files {
            otaTables[file.fileName] = try JSONSerialization.jsonObject(with: data)
        }
        let otaBundle = try JSONSerialization.data(withJSONObject: [
            "schemaVersion": EnkaTables.schemaVersion,
            "generatedAt": "2026-12-01T00:00:00Z",
            "tables": otaTables,
        ])
        return (files, otaBundle)
    }

    private static func makeMatureArchive() -> PublicArchive {
        let uid = StoreFixtures.uid
        var archive = PublicArchive()
        archive.profiles.upsert(StoreFixtures.role, linkedAccount: nil)

        var pulls: [PullRecord] = []
        pulls.reserveCapacity(6_000)
        for id in 1...6_000 {
            let isS = id % 75 == 0
            pulls.append(StoreFixtures.pull(UInt64(id), isS ? 1091 : 1081, isS ? .s : .b))
        }
        archive.pulls.merge(pulls, for: uid)

        let base = StoreFixtures.now.addingTimeInterval(-365 * 86_400)
        var assaults: [AssaultCycle] = []
        var shiyus: [ShiyuCycle] = []
        for idx in 0..<24 {
            let opens = base.addingTimeInterval(Double(idx) * 14 * 86_400)
            let closes = opens.addingTimeInterval(14 * 86_400)
            assaults.append(AssaultCycle(
                id: 1_000 + idx, opens: opens, closes: closes, stars: 9, score: 62_000 + idx * 100,
                runs: [
                    .init(boss: "Dead End Butcher", stars: 3, score: 21_500, buffs: [
                        .init(name: "Frostbite", text: "Ice DMG increases by 20% and CRIT DMG by 30%.", icon: nil),
                        .init(name: "Shatter", text: "Anomaly Buildup increases by 25%.", icon: nil),
                    ]),
                    .init(boss: "Notorious - Pompey", stars: 3, score: 20_400, buffs: [
                        .init(name: "Blaze", text: "Fire DMG increases by 20%.", icon: nil),
                    ]),
                    .init(boss: "Unknown Corruption Complex", stars: 3, score: 20_100 + idx * 100, buffs: [
                        .init(name: "Shock", text: "Electric DMG increases by 20%.", icon: nil),
                    ]),
                ]
            ))
            shiyus.append(ShiyuCycle(
                id: 62_000 + idx, opens: opens, closes: closes,
                outcome: .cleared(rating: .s, frontier: 7, score: 24_000 + idx * 50)
            ))
        }
        archive.endgame.recordAssaultRead(assaults, for: uid, readAt: StoreFixtures.now)
        archive.endgame.recordShiyuRead(shiyus, for: uid, readAt: StoreFixtures.now)

        for dayOffset in 0..<365 {
            let instant = base.addingTimeInterval(Double(dayOffset) * 86_400 + 3600)
            let snap = StoreFixtures.today(uid, engagement: dayOffset % 5 == 0 ? 200 : 400, at: instant)
            try? archive.recordToday(snap)
        }
        for i in 0..<50 {
            archive.claims.setClaimed(true, eventID: "evt-\(i)@2026-01-01", for: uid)
        }
        return archive
    }

    @Test func enkaTablesDecodeLiveRealistic() throws {
        let (files, otaBundle) = try Self.makeLiveRealisticEnkaFiles()
        let (decodeStats, decodeCheck) = try measure(warmup: 2, runs: 9) {
            let tables = try EnkaTables(files: files)
            return (tables.agentName(AgentID(1091))?.utf8.count ?? 0) &+ (tables.engineName(id: 14109)?.utf8.count ?? 0)
        }
        #expect(decodeCheck > 0)
        print(decodeStats.line("EnkaTables_LiveRealistic", work: "8 live-shaped Enka JSON files w/ Icon .png & locs"))

        let (otaStats, otaCheck) = try measure(warmup: 2, runs: 9) {
            let parsed = try #require(EnkaTables.parseOTABundle(otaBundle))
            let tables = try EnkaTables(files: parsed.files)
            return (tables.agentName(AgentID(1091))?.utf8.count ?? 0) &+ (tables.engineName(id: 14109)?.utf8.count ?? 0)
        }
        #expect(otaCheck > 0)
        print(otaStats.line("EnkaTables_OTABundleParseAndDecode", work: "parseOTABundle + EnkaTables(files:)"))
    }

    @Test func storeCommitUnchangedPullsMature() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: { StoreFixtures.now })
        let initial = Self.makeMatureArchive()
        let uid = StoreFixtures.uid
        try await store.update { archive in archive = initial }

        var toggle = false
        let (stats, check) = try await measureAsync(warmup: 1, runs: 7) {
            var acc = 0
            for idx in 0..<10 {
                toggle.toggle()
                let claimed = toggle
                try await store.update { archive in
                    archive.claims.setClaimed(claimed, eventID: "wave4-toggle-event", for: uid)
                }
                acc &+= idx + 1
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("Store_CommitUnchangedPulls_6k_x10", work: "6k pulls + 365d + 24cyc x 10 claim commits"))
    }

    @Test func publicArchiveEqualityAndPlayActivitySummary() {
        let archiveA = Self.makeMatureArchive()
        let archiveB = archiveA
        let (eqStats, eqCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<5_000 {
                if archiveA == archiveB { acc &+= 1 }
            }
            return acc
        }
        #expect(eqCheck > 0)
        print(eqStats.line("PublicArchive_Eq_Mature_x5000", work: "mature archive == copy x 5000"))

        let uid = StoreFixtures.uid
        let clock = ServerRegion.america.clock
        let lastDay = clock.day(containing: StoreFixtures.now)
        let firstDay = lastDay.adding(days: -364)
        let activity = archiveA.activity
        let (actStats, actCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<1_000 {
                let s = activity.summary(of: uid, from: firstDay, through: lastDay)
                acc &+= s.activeDays &+ s.longestStreak &+ s.currentStreak
            }
            return acc
        }
        #expect(actCheck > 0)
        print(actStats.line("PlayActivity_Summary_365d_x1000", work: "365-day summary x 1000"))
    }

    @Test func gameDayAndPatchIncomeAndCookieJar() {
        let start = GameDay(year: 2024, month: 7, day: 4)!
        let days = (0..<1_000).map { start.adding(days: $0) }
        let (gdStats, gdCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<10 {
                for d in days {
                    let s = d.description
                    if let parsed = GameDay(s) { acc &+= parsed.index }
                }
            }
            return acc
        }
        #expect(gdCheck != 0)
        print(gdStats.line("GameDay_RoundTrip_1000x10", work: "10,000 GameDay format+parse"))

        let calc = PatchIncomeCalculator(region: .america)
        let now = StoreFixtures.now
        let target = now.addingTimeInterval(365 * 86_400)
        let schedule = PatchIncomeCalculator.Schedule(
            nextShiyuDefenseReset: now.addingTimeInterval(7 * 86_400),
            nextDeadlyAssaultReset: now.addingTimeInterval(10 * 86_400),
            nextPatchStart: now.addingTimeInterval(21 * 86_400)
        )
        let (incStats, incCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<2_000 {
                for plan in PatchIncomeCalculator.Plan.allCases {
                    acc &+= calc.project(plan, from: now, until: target, schedule: schedule).limitedPulls(startingFrom: .empty)
                }
            }
            return acc
        }
        #expect(incCheck > 0)
        print(incStats.line("PatchIncome_365d_3Plans_x2000", work: "365d x 3 plans x 2000 projections"))

        let jar = HoYoLABCookieJar(cookieHeader: "ltoken_v2=v2_token_value_1234567890; ltuid_v2=123456789; cookie_token_v2=ct_abcdef; account_id_v2=123456789; account_mid_v2=mid_xyz")!
        let (jarStats, jarCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<5_000 {
                acc &+= jar.sessionFingerprint.utf8.count &+ jar.headerValue.utf8.count
            }
            return acc
        }
        #expect(jarCheck > 0)
        print(jarStats.line("CookieJar_Fingerprint_x5000", work: "sessionFingerprint + headerValue x 5000"))
    }

    @Test func agentSearchBuiltRosterAndAssaultDecodeAndCompanionCache() async throws {
        let catalog = PublicCatalog.bundled
        let agents = catalog.agents
        let builtIDs = Set(agents.prefix(38).map(\.id))
        let queries = ["mi", "ice", "an", "fire", "st", "el", "su", "at", "s", "yi"].map { AgentSearchQuery(text: $0) }
        let (searchStats, searchCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<20 {
                for q in queries {
                    acc &+= AgentSearchEngine.search(q, in: agents, builtAgentIDs: builtIDs).matches.count
                }
            }
            return acc
        }
        #expect(searchCheck > 0)
        print(searchStats.line("AgentSearch_Built38_200q", work: "200 queries w/ 38 builtAgentIDs"))

        let base = StoreFixtures.now.addingTimeInterval(-365 * 86_400)
        let cycles: [AssaultCycle] = (0..<24).map { idx in
            let opens = base.addingTimeInterval(Double(idx) * 14 * 86_400)
            return AssaultCycle(
                id: 1_000 + idx, opens: opens, closes: opens.addingTimeInterval(14 * 86_400),
                stars: 9, score: 62_000,
                runs: (0..<3).map { r in
                    .init(boss: "Boss \(r)", stars: 3, score: 20_500, buffs: [
                        .init(name: "Buff A", text: "Increases Ice DMG by 25% and CRIT DMG by 40%.", icon: nil),
                        .init(name: "Buff B", text: "Anomaly buildup rate rises by 30% for 12s.", icon: nil),
                    ])
                }
            )
        }
        let encodedCycles = try JSONEncoder().encode(cycles)
        let (cycStats, cycCheck) = try measure(warmup: 2, runs: 11) {
            var acc = 0
            let decoder = JSONDecoder()
            for _ in 0..<100 {
                let decoded = try decoder.decode([AssaultCycle].self, from: encodedCycles)
                acc &+= decoded.count
            }
            return acc
        }
        #expect(cycCheck > 0)
        print(cycStats.line("AssaultCycle_Decode_24cyc_x100", work: "24 cycles (144 buffs) JSON decode x 100"))

        let cacheDir = TemporaryFolder()
        let cache = CompanionCache<String>(
            directory: cacheDir.url, namespace: "wave4", freshFor: 3600, revision: 1,
            maxMemoryEntries: 16, maxDiskBytes: 8 * 1024 * 1024, now: { StoreFixtures.now }
        )
        // Seed 120 entries on disk first.
        for i in 0..<120 {
            _ = try await cache.value(for: "seed-\(i)") { "payload-\(i)-" + String(repeating: "x", count: 256) }
        }
        var batch = 0
        let (ccStats, ccCheck) = try await measureAsync(warmup: 1, runs: 5) {
            batch += 1
            var acc = 0
            for i in 0..<40 {
                let v = try await cache.value(for: "write-\(batch)-\(i)") { "fresh-\(i)" }
                acc &+= v.utf8.count
            }
            return acc
        }
        #expect(ccCheck > 0)
        print(ccStats.line("CompanionCache_40Writes_120Disk", work: "40 cache writes over 120+ disk files"))
    }

    @Test func replacedHistoriesKeepTheirOriginalUTF8() throws {
        func archive(named name: String) -> PublicArchive {
            var archive = PublicArchive()
            let records = (1...32).map { id in
                PullRecord(id: PullID(rawValue: UInt64(id)), channel: .exclusive, itemID: 1081,
                           name: name, kind: .agent, rarity: .a, time: StoreFixtures.now)
            }
            archive.pulls.merge(records, for: StoreFixtures.uid)
            return archive
        }
        let first = try StoreFiles.encodeArchive(archive(named: "é"), cachedHistories: nil)
        let next = archive(named: "e\u{301}")
        let replaced = try StoreFiles.encodeArchive(next, cachedHistories: first.historiesCache)
        let fresh = try StoreFiles.encodeArchive(next)
        #expect(replaced.data == fresh)
    }

    @Test func enkaStringAwareScannerAndOTASliceParity() throws {
        var files = try Self.loadBundledEnkaFiles()
        // String values with digits + '.' / 'e' / 'E' and escaped quotes must stay on the fast path and parse identically.
        files[.locs] = Data(#"{"en":{"Avatar_Test":"1.5 \"2.0e3\" \\","Note":"1er palier"}}"#.utf8)
        let (liveFiles, otaBundle) = try Self.makeLiveRealisticEnkaFiles()
        let direct = try EnkaTables(files: liveFiles)
        let ota = try #require(EnkaTables.parseOTABundle(otaBundle))
        // Sliced Data (startIndex != 0) must slice with base offset without trapping or shifting bytes.
        var padded = Data([0x20, 0x20, 0x20])
        padded.append(otaBundle)
        let slicedOTA = try #require(EnkaTables.parseOTABundle(padded.dropFirst(3)))
        #expect(slicedOTA.generatedAt == ota.generatedAt)
        #expect(slicedOTA.files == ota.files)
        let fromOTA = try EnkaTables(files: ota.files)
        #expect(direct.agentName(AgentID(1091)) == fromOTA.agentName(AgentID(1091)))
        #expect(direct.engineName(id: 14109) == fromOTA.engineName(id: 14109))
        #expect(direct.discSetName(id: 32700) == fromOTA.discSetName(id: 32700))

        // Unquoted 9223372036854775807.0 must still route to TableField and be rejected, while 4.0 and 9.409e4 work.
        files[.weaponLevel] = Data("""
        {"Items":[
          {"Rarity":4,"Level":59,"EnhanceRate":92000},
          {"Rarity":4.0,"Level":60,"EnhanceRate":9.409e4},
          {"Rarity":4,"Level":60,"EnhanceRate":9223372036854775807.0}
        ]}
        """.utf8)
        let precision = try EnkaTables(files: files)
        #expect(precision.engineLevelRates[.s] == [59: 92000, 60: 94090])
    }

    @Test func gameDayPatchIncomeActivityBuffAndCountdownParity() throws {
        // GameDay ASCII round-trip parity.
        for sample in [
            GameDay(year: 1, month: 1, day: 1)!,
            GameDay(year: 1970, month: 1, day: 1)!,
            GameDay(year: 2024, month: 2, day: 29)!,
            GameDay(year: 2026, month: 12, day: 31)!,
            GameDay(year: 9999, month: 12, day: 31)!,
        ] {
            let expected = String(format: "%04ld-%02d-%02d", sample.year, sample.month, sample.day)
            #expect(sample.description == expected)
            #expect(GameDay(expected) == sample)
        }
        #expect(GameDay("2026-1-5") == GameDay(year: 2026, month: 1, day: 5))
        #expect(GameDay("2026-02-29") == nil)
        #expect(GameDay("bad-date") == nil)

        // PlayActivityMatrix single-pass summary parity vs cells reference.
        let archive = Self.makeMatureArchive()
        let uid = StoreFixtures.uid
        let lastDay = ServerRegion.america.clock.day(containing: StoreFixtures.now)
        for span in [0, 1, 7, 30, 365] {
            let first = lastDay.adding(days: -span)
            let fast = archive.activity.summary(of: uid, from: first, through: lastDay)
            let states = archive.activity.cells(of: uid, from: first, through: lastDay).map(\.state)
            var longest = 0, run = 0
            for s in states { run = s.isActive ? run + 1 : 0; longest = max(longest, run) }
            let settled = states.last?.isActive == true ? states : states.dropLast()
            let current = settled.reversed().prefix { $0.isActive }.count
            let observed = states.filter { $0 != .unobserved }.count
            let expected = PlayActivityMatrix.Summary(
                days: states.count, observedDays: observed, unobservedDays: states.count - observed,
                activeDays: states.filter(\.isActive).count,
                dailiesCompleteDays: states.filter { $0 == .dailiesComplete }.count,
                currentStreak: current, longestStreak: longest
            )
            #expect(fast == expected)
        }

        // PatchIncomeWindow O(1) dayCount & occurrences parity vs brute-force loops.
        let clock = ServerRegion.america.clock
        let baseNow = StoreFixtures.now
        for days in [-5, 0, 1, 14, 42, 90, 366] {
            let target = baseNow.addingTimeInterval(Double(days) * 86_400)
            let window = PullIncomeWindow(clock: clock, now: baseNow, target: target)
            for claim in [false, true] {
                #expect(window.dayCount(claimingToday: claim) == window.days(claimingToday: claim).count)
            }
            for offsetDays in [-20, -1, 0, 1, 7, 45] {
                let first = baseNow.addingTimeInterval(Double(offsetDays) * 86_400)
                for intervalDays in [14, 30, 42] {
                    let interval = Double(intervalDays * 86_400)
                    for inc in [false, true] {
                        var ref = 0
                        var t = first
                        while t <= target {
                            if t > baseNow || (inc && t == baseNow) { ref += 1 }
                            t.addTimeInterval(interval)
                        }
                        #expect(window.occurrences(from: first, every: interval, includingNow: inc) == ref)
                    }
                }
            }
        }

        // AssaultCycle.Buff tag stripping parity.
        let buff = AssaultCycle.Buff(name: "Test", text: #"<color=#FFAA00>Ice DMG</color> +20%\n<COLOR=red>CRIT</COLOR>"#, icon: nil)
        #expect(buff.text == "Ice DMG +20%\nCRIT")

        // DeadlyAssaultCycleBrief.countdown parity against ICU DateFormatter across all regions.
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE HH:mm"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for region in ServerRegion.allCases {
            formatter.timeZone = region.timeZone
            for delta in [-3600.0, 0.0, 900.0, 7200.0, 86_400.0 * 3 + 5400] {
                let endsAt = baseNow.addingTimeInterval(delta)
                let actual = DeadlyAssaultCycleBrief.countdown(endingAt: endsAt, at: baseNow, region: region)
                let expectedPrefix = (baseNow < endsAt ? "ENDS " : "ENDED ") + formatter.string(from: endsAt).uppercased()
                #expect(actual.hasPrefix(expectedPrefix), "Mismatch for \(region) delta=\(delta): \(actual)")
            }
        }

        // StoreFiles cached histories byte-for-byte parity.
        let uncached = try StoreFiles.encodeArchive(archive)
        let firstPass = try StoreFiles.encodeArchive(archive, cachedHistories: nil)
        let secondPass = try StoreFiles.encodeArchive(archive, cachedHistories: firstPass.historiesCache)
        #expect(firstPass.data == uncached)
        #expect(secondPass.data == uncached)
    }
}
