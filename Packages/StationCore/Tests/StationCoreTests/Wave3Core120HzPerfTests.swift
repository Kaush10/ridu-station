import Foundation
import Testing
@testable import StationCore

/// Paired Release microbenchmarks for Wave 3 StationCore hot paths.
/// Run with: `RIDU_BENCH=1 swift test -c release --package-path Packages/StationCore --filter Wave3Core120HzPerfTests`
@Suite(.serialized)
struct Wave3Core120HzPerfTests {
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
                format: "BENCH %-34s p50=%7.3f ms  p95=%7.3f ms  range=[%7.3f..%7.3f] ms  n=%d  (%@)",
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

    @Test func endgameArchiveEqualityAndListing() {
        var archive = EndgameArchive()
        let uid = StoreFixtures.uid
        let base = StoreFixtures.now.addingTimeInterval(-365 * 86_400)
        var assaults: [AssaultCycle] = []
        var shiyus: [ShiyuCycle] = []
        for idx in 0..<24 {
            let opens = base.addingTimeInterval(Double(idx) * 14 * 86_400)
            let closes = opens.addingTimeInterval(14 * 86_400)
            assaults.append(AssaultCycle(
                id: 1_000 + idx, opens: opens, closes: closes, stars: 9, score: 62_000 + idx * 100,
                runs: [
                    .init(boss: "Dead End Butcher", stars: 3, score: 21_500),
                    .init(boss: "Notorious - Pompey", stars: 3, score: 20_400),
                    .init(boss: "Unknown Corruption Complex", stars: 3, score: 20_100 + idx * 100),
                ]
            ))
            shiyus.append(ShiyuCycle(
                id: 62_000 + idx, opens: opens, closes: closes,
                outcome: .cleared(rating: .s, frontier: 7, score: 24_000 + idx * 50)
            ))
        }
        archive.recordAssaultRead(assaults, for: uid, readAt: StoreFixtures.now)
        archive.recordShiyuRead(shiyus, for: uid, readAt: StoreFixtures.now)
        let copy = archive

        let (eqStats, eqCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<2_000 {
                if archive == copy { acc &+= 1 }
            }
            return acc
        }
        #expect(eqCheck > 0)
        print(eqStats.line("EndgameArchive_Eq_24cyc_x2000", work: "24 assault + 24 shiyu cycles x 2000 =="))

        let (listStats, listCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<500 {
                acc &+= archive.assaultCycles(of: uid).count &+ archive.shiyuCycles(of: uid).count
            }
            return acc
        }
        #expect(listCheck > 0)
        print(listStats.line("EndgameArchive_List_24cyc_x500", work: "assaultCycles + shiyuCycles x 500"))
    }

    @Test func endgameBossKeyNormalization() {
        let names = [
            "Dead End Butcher",
            "Notorious — Pompey",
            "Unknown_Corruption_Complex",
            "Sacrifice – Bringer",
            "Autonomous Assault Unit: Typhon Destroyer",
            "Miasma Priest",
            "Notorious - Marionette",
            "Corrupted Overlord – Pompey",
        ]
        let (stats, check) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<500 {
                for name in names {
                    acc &+= EndgameAfterglowRecord.bossKey(name).utf8.count
                }
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("BossKey_Normalize_8x500", work: "4000 bossKey normalizations"))
    }

    @Test func gradingFormatOneDecimal() {
        let values: [Double] = [0, 0.04, 0.05, 1.25, 3.8, 7.95, 14.3, 28.65, -0.04, -3.45, 32.0, 100.5]
        let (stats, check) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<2_000 {
                for v in values {
                    acc &+= GradingFormat.oneDecimal(v).utf8.count
                }
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("GradingFormat_OneDecimal_24k", work: "24,000 oneDecimal calls"))
    }

    @Test func wikiSkillScalingResolvePercentages() {
        let mechanic = StructuredMechanic(paragraphs: [
            .init(spans: [
                .init(text: "When triggering Anomaly, increases CRIT DMG by ", style: .plain),
                .init(text: "X%", style: .highlighted),
                .init(text: " and deals additional Ice DMG equal to ", style: .plain),
                .init(text: "Y%", style: .highlighted),
                .init(text: " of ATK, stacking up to 3 times for ", style: .plain),
                .init(text: "Z%", style: .highlighted),
                .init(text: " total bonus.", style: .plain),
            ]),
            .init(spans: [
                .init(text: "Additional EX Special Attack DMG scales by ", style: .plain),
                .init(text: "X%", style: .highlighted),
                .init(text: " while Shatter amplifies by ", style: .plain),
                .init(text: "Y%", style: .highlighted),
                .init(text: " and grants ", style: .plain),
                .init(text: "Z%", style: .highlighted),
                .init(text: " PEN Ratio.", style: .plain),
            ]),
        ])
        let values: [Int: String] = Dictionary(uniqueKeysWithValues: (1...12).map { lvl in
            (lvl, "CRIT DMG Bonus: \(10 + lvl * 2)%\nIce DMG Scaling: \(120.0 + Double(lvl) * 18.5)%\nTotal Bonus: \(30 + lvl * 5)%")
        })
        let (stats, check) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<200 {
                let resolved = mechanic.resolvingPercentages(level: nil, values: values, core: false)
                acc &+= resolved.paragraphs.count &+ resolved.spans.count
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("WikiSkillScaling_Resolve_x200", work: "2-para 3-slot 12-level x 200"))
    }

    @Test func stationPublicStoreRepeatedCommits() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: { StoreFixtures.now })
        let uid = StoreFixtures.uid
        var records: [PullRecord] = []
        records.reserveCapacity(2_000)
        for id in 1...2_000 {
            let isS = id % 80 == 0
            records.append(StoreFixtures.pull(UInt64(id), isS ? 1091 : 1081, isS ? .s : .b))
        }
        let immutableRecords = records
        try await store.update { archive in
            archive.profiles.upsert(StoreFixtures.role, linkedAccount: nil)
            archive.pulls.merge(immutableRecords, for: uid)
        }
        var toggle = false
        let (stats, check) = try await measureAsync(warmup: 1, runs: 7) {
            var acc = 0
            for idx in 0..<10 {
                toggle.toggle()
                let starred = toggle
                try await store.update { archive in
                    archive.roster.setStarred(starred, agent: AgentID(1091), for: uid)
                }
                try await store.setWidgetFacts(PublicWidgetFacts(doubleDrops: nil, assaultWindow: nil, checkIn: nil,
                                                                 readsPausedSince: nil, authenticatedUIDs: [uid], pausedUIDs: []))
                acc &+= idx + 1
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("Store_CommitAndWidget_2kPulls", work: "2k-pull archive x 10 commits + widgetFacts"))
    }

    @Test @MainActor func codexListPreferencesReadWriteKeystrokes() {
        let suiteName = "wave3.bench.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let prefs = CodexListPreferences(defaults: defaults)
        prefs[restore: .codex(.wEngines)] = ListRestore(text: "deep", filters: .codex([.rank(.s)]))

        let (stats, check) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<500 {
                let restored = prefs[restore: .codex(.wEngines)]
                acc &+= restored.text.utf8.count
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("CodexListPrefs_Read_x500", work: "500 ListRestore reads"))
    }

    @Test func bossKeyFastPathMatchesUnicodeReference() {
        let samples = [
            "", "   ", "___", "Dead End Butcher", "Notorious — Pompey", "Sacrifice – Bringer",
            "Unknown_Corruption_Complex", "A‐B‑C‒D–E—F−G", "  Multiple\t\nSpaces_Here  ",
            "Éther\u{00A0}Boss", "ＡＢＣ_１２３", "Miasma - Priest",
            "E\u{301}ther_⚡️", "Twin 👩🏽\u{200D}🚀 — 𝔸", "Boss \u{200D}Name",
        ]
        for sample in samples {
            let reference = sample.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                           locale: Locale(identifier: "en_US_POSIX"))
                .replacingOccurrences(of: #"[‐‑‒–—−]"#, with: "-", options: .regularExpression)
                .replacingOccurrences(of: "_", with: " ")
                .split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
            #expect(EndgameAfterglowRecord.bossKey(sample) == reference, "Mismatch for \(sample)")
        }
    }

    @Test func gradingFormatOneDecimalMatchesPrintfReference() {
        let samples: [Double] = [
            0, -0.0, 0.04, -0.04, 0.05, -0.05, 0.1499999999, 0.15, 1.25, -1.25,
            3.8, 7.95, 14.3, 28.65, -28.65, 99.95, 100.0, 12345.67, -9876.54,
            9_007_199_254_740_991, -10_000_000_000_000_002,
        ]
        for value in samples {
            let scaled = abs(value) * 10 + 1e-9
            let tenths = scaled.rounded(.toNearestOrAwayFromZero)
            let rounded = value < 0 ? -tenths / 10 : tenths / 10
            let expected = String(format: "%.1f", tenths == 0 ? 0 : rounded)
            #expect(GradingFormat.oneDecimal(value) == expected, "Mismatch for \(value)")
        }
    }

    @Test func endgameArchiveCoWIsolationAndCacheInvalidation() {
        var original = EndgameArchive()
        let uid = StoreFixtures.uid
        original.recordAssaultRead([StoreFixtures.currentAssault], for: uid, readAt: StoreFixtures.now)
        original.recordShiyuRead([StoreFixtures.currentShiyu], for: uid, readAt: StoreFixtures.now)
        #expect(original.assaultCycles(of: uid).count == 1)
        #expect(original.shiyuCycles(of: uid).count == 1)

        var mutated = original
        #expect(mutated == original)
        let newerAssault = AssaultCycle(
            id: 1024, opens: StoreFixtures.currentAssault.closes,
            closes: StoreFixtures.currentAssault.closes.addingTimeInterval(14 * 86_400),
            stars: 9, score: 65_000, runs: [.init(boss: "Dead End Butcher", stars: 3, score: 22_000)]
        )
        mutated.recordAssaultRead([newerAssault], for: uid, readAt: StoreFixtures.now.addingTimeInterval(60))
        mutated.recordShiyuRead([StoreFixtures.previousShiyu], for: uid, readAt: StoreFixtures.now.addingTimeInterval(60))
        #expect(original.assaultCycles(of: uid).map(\.cycle.id) == [1023])
        #expect(mutated.assaultCycles(of: uid).map(\.cycle.id) == [1024, 1023])
        #expect(original.shiyuCycles(of: uid).count == 1)
        #expect(mutated.shiyuCycles(of: uid).count == 2)
        #expect(mutated != original)
    }

    @Test func wikiSkillScalingSinglePassParity() {
        let mechanic = StructuredMechanic(paragraphs: [
            .init(spans: [
                .init(text: "Deals —", style: .plain),
                .init(text: "X%", style: .highlighted),
                .init(text: " Ice DMG, “", style: .plain),
                .init(text: "Y%", style: .highlighted),
                .init(text: "” and ×", style: .plain),
                .init(text: "Z%", style: .highlighted),
                .init(text: " plus\u{00A0}", style: .plain),
                .init(text: "A% / B% / C% / D% / E% / F%", style: .highlighted),
                .init(text: " bonus (AX% and éX% untouched).", style: .plain),
            ]),
        ])
        let values: [Int: String] = [
            1: "Bonus: 10%\nScaling: 120.5%\nExtra: 5%\nFinal: 8%",
            2: "Bonus: 20%\nScaling: 150.25%\nExtra: 9%\nFinal: 12%",
        ]
        let single = mechanic.resolvingPercentages(level: 1, values: values, core: false)
        #expect(single.text == "Deals —120.5% Ice DMG, “5%” and ×8% plus\u{00A0}10% bonus (AX% and éX% untouched).")
        let ranged = mechanic.resolvingPercentages(level: nil, values: values, core: false)
        #expect(ranged.text == "Deals —120.5–150.25% Ice DMG, “5–9%” and ×8–12% plus\u{00A0}10–20% bonus (AX% and éX% untouched).")
    }

    @Test func stationPublicStoreExternalWriteAndRestoreInvalidateFileStamp() async throws {
        let folder = TemporaryFolder()
        let store = try StationPublicStore(folder: folder.url, now: { StoreFixtures.now })
        let uid = StoreFixtures.uid
        try await store.update { archive in
            archive.profiles.upsert(StoreFixtures.role, linkedAccount: nil)
            archive.roster.setStarred(true, agent: AgentID(1091), for: uid)
        }
        // External write via a second store handle replaces archive.json atomically.
        let other = try StationPublicStore(folder: folder.url, now: { StoreFixtures.now })
        try await other.update { archive in
            archive.roster.setStarred(true, agent: AgentID(1371), for: uid)
        }
        // First handle must detect the external modification on its next update rather than overwriting it.
        try await store.update { archive in
            archive.roster.setStarred(true, agent: AgentID(1011), for: uid)
        }
        let starred = await store.archive.roster[uid].starred
        #expect(starred.contains(AgentID(1091)))
        #expect(starred.contains(AgentID(1371)))
        #expect(starred.contains(AgentID(1011)))

        // Deleting archive.json externally must still trigger restoreIfMissing.
        let archiveURL = folder.url.appending(path: StationPublicStore.archiveFileName)
        try FileManager.default.removeItem(at: archiveURL)
        try await store.update { archive in
            archive.roster.setStarred(false, agent: AgentID(1011), for: uid)
        }
        #expect(FileManager.default.fileExists(atPath: archiveURL.path))
    }

    @Test @MainActor func codexListPreferencesInvalidatesOnExternalDefaultsWrite() {
        let suiteName = "wave3.parity.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let prefs = CodexListPreferences(defaults: defaults)
        let scope = CodexListScope.codex(.bosses)
        let first = ListRestore(text: "butcher", filters: .codex([.weakness(.ice)]))
        prefs[restore: scope] = first
        #expect(prefs[restore: scope] == first)

        // Mutate UserDefaults directly behind the cache's back.
        let key = scope.layoutKey + ".restore"
        let external = #"{"version":1,"value":{"text":"pompey"}}"#
        defaults.set(Data(external.utf8), forKey: key)
        #expect(prefs[restore: scope].text == "pompey")

        defaults.removeObject(forKey: key)
        #expect(prefs[restore: scope] == ListRestore())
    }
}
