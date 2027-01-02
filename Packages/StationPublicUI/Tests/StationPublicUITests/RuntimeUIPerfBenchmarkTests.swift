import Foundation
import StationCore
import StationDesignKit
import SwiftUI
import Testing
@testable import StationPublicUI

/// Repeatable release-mode benchmark suite for StationPublicUI board, search, and state hot paths.
/// Run with: `RIDU_BENCH=1 swift test -c release -Xswiftc -DDEBUG --package-path Packages/StationPublicUI --filter RuntimeUIPerfBenchmarkTests`
@Suite(.serialized)
struct RuntimeUIPerfBenchmarkTests {
    private static var fullBench: Bool {
        ProcessInfo.processInfo.environment["RIDU_BENCH"] == "1"
    }

    private struct Stats {
        let samplesMs: [Double]
        var median: Double { sorted[sorted.count / 2] }
        var p95: Double { sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))] }
        var minVal: Double { sorted.first ?? 0 }
        var maxVal: Double { sorted.last ?? 0 }
        private var sorted: [Double] { samplesMs.sorted() }

        func line(_ name: String, work: String) -> String {
            String(
                format: "BENCH %-30s median=%7.3f ms  p95=%7.3f ms  range=[%7.3f..%7.3f] ms  n=%d  (%@)",
                (name as NSString).utf8String!, median, p95, minVal, maxVal, samplesMs.count, work
            )
        }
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

    @Test func agentDrawerPaging() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let roster = station.agentsBoard
        let order = AgentsOnDeck.flattened(roster.sections(AgentsQuery())).map(\.id)
        let bangboos = AgentsOnDeck.bangboos(roster).map(\.id)
        #expect(order.count == 36)
        #expect(bangboos.count == 14)

        var builds: [BuildBoard?] = []
        var partners: [BangbooBoard?] = []
        var domains: [DomainsBoard] = []
        let inputs = station.inputs
        let scopes = DomainsBoard.Scope.allCases
        let (baseline, _) = measure {
            builds = order.map { BuildBoard(inputs, agent: $0, order: order) }
            partners = bangboos.map { BangbooBoard(inputs, bangboo: $0, order: bangboos) }
            domains = scopes.map { DomainsBoard(inputs, scope: $0) }
            return builds.count + partners.count + domains.count
        }
        let originals = (builds, partners, domains)
        let (cached, _) = measure {
            builds = order.map { BuildBoard(inputs, roster: station.agentsBoard, agent: $0, order: order) }
            partners = bangboos.map { BangbooBoard(inputs, roster: station.agentsBoard, bangboo: $0, order: bangboos) }
            domains = scopes.map { DomainsBoard(inputs, roster: station.agentsBoard, scope: $0) }
            return builds.count + partners.count + domains.count
        }
        #expect(builds == originals.0)
        #expect(partners == originals.1)
        #expect(domains == originals.2)
        #expect(station.agentsBoardMemo.buildCount == 1)
        let work = "36 builds, 14 Bangboos, both Area Patrol scopes"
        print(baseline.line("DrawerRebuildRoster", work: work))
        print(cached.line("DrawerReuseRoster", work: work))
    }

    @Test func discDeckAndEmptySearch() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let inputs = station.inputs
        let roster = try #require(inputs.roster)
        let counts = inputs.catalog.discSets.map { ($0, CodexInventory.discSetWearers(for: $0.id, in: roster).count) }
        let worn = counts.filter { $0.1 > 0 }
        let id = try #require(worn.first?.0.id)
        let (deck, _) = measure { DriveDiscDeck(inputs, startingAt: id).sets.count }
        let ranked = DriveDiscDeck(inputs, startingAt: id).sets.map(\.id)
        let reference = worn.sorted { a, b in
            a.1 == b.1 ? a.0.name.localizedStandardCompare(b.0.name) == .orderedAscending : a.1 > b.1
        }
        #expect(ranked == reference.map { $0.0.id })
        print(deck.line("DriveDiscDeck", work: "rank equipped sets"))

        let face = StationSearchFace(station.codex.surface)
        let empty = CodexSearchQuery(category: .wEngines)
        let (focus, offers) = measure { face.offeredSuggestions(empty) == nil ? 0 : 1 }
        #expect(offers == 0)
        let typed = CodexSearchQuery(category: .wEngines, text: "Deep Sea")
        #expect(face.offeredSuggestions(typed) == face.suggestions(typed))
        print(focus.line("FocusWEngineSearch", work: "empty field"))
    }

    @Test func expandedDrawerScrub() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let board = try #require(BuildBoard(station.inputs, agent: AgentID(1091)))
        var pages = 0
        var labels = 0
        var screenHeight: CGFloat = 0
        let drag = DrawerDrag()
        let pager = DrawerPager(items: BuildTab.allCases, selection: .constant(.overview),
                                title: { $0.rawValue.capitalized }, symbol: { _ in "bolt.square" },
                                detail: { item in
                                    labels += 1
                                    return board.readout(item)
                                }, identifier: "build", height: { $0.screenHeight(available: $1) }, drag: drag) { height in
            let _ = (screenHeight = height)
            Text(board.agent.name).frame(maxWidth: .infinity, maxHeight: .infinity)
        } page: { item, _ in
            let _ = (pages += 1)
            Text(item.rawValue)
        }
        let view = pager.environment(\.stationDrawerLandedLarge, true).frame(width: 402, height: 820)
        let renderer = ImageRenderer(content: view)
        renderer.render { _, _ in }
        let initialHeight = screenHeight
        pages = 0
        labels = 0
        let time = ContinuousClock().measure {
            for step in 1...120 {
                drag.position = CGFloat(step) / 40
                renderer.render { _, _ in }
            }
        }
        #expect(initialHeight == 216)
        #expect(screenHeight == 112)
        #expect(pages == 0)
        #expect(labels == 0)
        print("BENCH Scrub 120 steps in \(time), \(pages) pages, \(labels) labels")
    }

    @Test func codexKeyNormalize() {
        let samples = [
            "Sacrifice - Bringer",
            "Notorious – Dead End Butcher",
            "Autonomous_Assault_Unit - Typhon Destroyer",
            "Miasma Priest",
            "Corrupted Overlord — Pompey",
            "Deep Sea Visitor",
            "Astral Voice",
            "Branch & Blade Song",
            "Ye Shiyuan, the Thrall",
            "Twin_Marionettes",
        ]
        let (stats, check) = measure(warmup: 2, runs: 9) {
            var acc = 0
            for _ in 0..<200 {
                for name in samples {
                    acc &+= CodexKey.normalize(name).utf8.count
                }
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("CodexKey_Normalize_2000", work: "2000 normalizations"))
    }

    @Test func codexAndAgentsBoardsAndDecks() async throws {
        let codexStation = try await openScene(.codex)
        await codexStation.readAgents()
        let codexInputs = codexStation.inputs

        let (codexBuildStats, codexCheck) = measure(warmup: 2, runs: 9) {
            var acc = 0
            for _ in 0..<10 {
                let board = CodexBoard(codexInputs)
                acc &+= board.bosses.count &+ board.wEngines.count &+ board.driveDiscs.count &+ board.agents.count
            }
            return acc
        }
        #expect(codexCheck > 0)
        print(codexBuildStats.line("CodexBoard_Build_x10", work: "10 full CodexBoard builds"))

        let codexBoard = codexStation.codexBoard
        let codexSurface = codexStation.codex.surface
        let (codexDeckStats, codexDeckCheck) = measure(warmup: 2, runs: 9) {
            var acc = 0
            for _ in 0..<10 {
                for category in CodexCategory.allCases {
                    let query = CodexSearchQuery(category: category.searchCategory, text: "")
                    let matches = CodexDeck.matches(query, surface: codexSurface, board: codexBoard)
                    let deck = CodexDeck.make(
                        codexBoard, query: query, matches: matches,
                        sort: CodexDeck.defaultSort(category),
                        group: CodexDeck.defaultGroup(category),
                        equippedOnly: false, now: codexInputs.now
                    )
                    acc &+= deck.sections.count
                }
            }
            return acc
        }
        #expect(codexDeckCheck > 0)
        print(codexDeckStats.line("CodexDeck_All5_x10", work: "5 categories x 10 reps"))

        let agentsStation = try await openScene(.agents)
        await agentsStation.readAgents()
        let agentsInputs = agentsStation.inputs

        let (agentsBuildStats, agentsCheck) = measure(warmup: 2, runs: 9) {
            var acc = 0
            for _ in 0..<10 {
                let board = AgentsBoard(agentsInputs)
                acc &+= board.agents.count &+ board.bangboos.count
            }
            return acc
        }
        #expect(agentsCheck > 0)
        print(agentsBuildStats.line("AgentsBoard_Build_x10", work: "10 full AgentsBoard builds"))

        _ = agentsStation.agentsBoard
        let (agentsMemoStats, agentsMemoCheck) = measure(warmup: 2, runs: 9) {
            var acc = 0
            for _ in 0..<1000 {
                acc &+= agentsStation.agentsBoard.agents.count
            }
            return acc
        }
        #expect(agentsMemoCheck > 0)
        print(agentsMemoStats.line("AgentsBoard_MemoHit_1000", work: "1000 memo hits"))
    }

    @Test func pullsHistoryAndLogWithTenThousandPulls() async throws {
        let station = try await openScene(.pulls)
        let uid = try #require(station.inputs.uid)
        let baseDate = station.inputs.now.addingTimeInterval(-180 * 86_400)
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
                id: PullID(rawValue: UInt64(100_000 + i)),
                channel: channel,
                itemID: itemID,
                name: "Item \(itemID)",
                kind: channel == .wEngine ? .wEngine : (channel == .bangboo ? .bangboo : .agent),
                rarity: rarity,
                time: baseDate.addingTimeInterval(Double(i) * 60)
            ))
        }
        station.inputs.archive.pulls.merge(records, for: uid)
        let inputs = station.inputs

        let (histStats, histCheck) = measure(warmup: 2, runs: 9) {
            var acc = 0
            for _ in 0..<20 {
                let board = PullsHistoryBoard(inputs, channel: .exclusive)
                acc &+= board.totalPulls &+ board.sRanks.count
            }
            return acc
        }
        #expect(histCheck > 0)
        print(histStats.line("PullsHistoryBoard_10k_x20", work: "20 builds on 10k pulls"))

        let histMemo = PullsHistoryBoard.Memo()
        _ = histMemo.value(for: inputs, channel: .exclusive)
        let (histMemoStats, histMemoCheck) = measure(warmup: 2, runs: 9) {
            var acc = 0
            for _ in 0..<1000 {
                let board = histMemo.value(for: inputs, channel: .exclusive)
                acc &+= board.totalPulls
            }
            return acc
        }
        #expect(histMemoCheck > 0)
        print(histMemoStats.line("PullsHistory_MemoHit_1000", work: "1000 memo hits on 10k pulls"))

        let (logStats, logCheck) = measure(warmup: 2, runs: 9) {
            var acc = 0
            for _ in 0..<5 {
                let log = PullsLog(inputs, channel: .exclusive)
                acc &+= log.days.count &+ log.board.totalPulls
            }
            return acc
        }
        #expect(logCheck > 0)
        print(logStats.line("PullsLog_10k_x5", work: "5 builds on 10k pulls"))
    }

    @Test func todayAndEndgameBoards() async throws {
        let todayStation = try await openScene(.today)
        _ = todayStation.todayBoard
        let (todayMemoStats, todayMemoCheck) = measure(warmup: 2, runs: 9) {
            var acc = 0
            for _ in 0..<1000 {
                acc &+= todayStation.todayBoard.bulbs.count
            }
            return acc
        }
        #expect(todayMemoCheck > 0)
        print(todayMemoStats.line("TodayBoard_MemoHit_1000", work: "1000 memo hits"))

        let endgameStation = try await openScene(.endgame)
        let endgameInputs = endgameStation.inputs
        let (endgameStats, endgameCheck) = measure(warmup: 2, runs: 9) {
            var acc = 0
            for _ in 0..<20 {
                let board = EndgameBoard(endgameInputs)
                acc &+= board.readout.utf8.count
            }
            return acc
        }
        #expect(endgameCheck > 0)
        print(endgameStats.line("EndgameBoard_Build_x20", work: "20 full EndgameBoard builds"))
    }

    @Test func codexKeyNormalizeAndDeckFormatTwoPieceParity() {
        #expect(CodexKey.normalize("Sacrifice - Bringer") == "sacrifice - bringer")
        #expect(CodexKey.normalize("Notorious – Dead End Butcher") == "notorious - dead end butcher")
        #expect(CodexKey.normalize("Corrupted Overlord — Pompey") == "corrupted overlord - pompey")
        #expect(CodexKey.normalize("Autonomous_Assault_Unit‐Typhon") == "autonomous assault unit-typhon")
        #expect(CodexKey.normalize("  Café\u{00A0}Étoile − 1  ") == "cafe etoile - 1")

        let cases: [(String, (String, String))] = [
            ("ATK +10%", ("+10%", "ATK")),
            ("CRIT Rate +8%", ("+8%", "CRIT Rate")),
            ("Anomaly Proficiency +30", ("+30", "Anomaly Proficiency")),
            ("DMG + 12.5%", ("+12.5%", "DMG")),
            ("+10%", ("+10%", "")),
            ("Electric DMG \u{2212}15%", ("\u{2212}15%", "Electric DMG")),
            ("Electric DMG -15%", ("-15%", "Electric DMG")),
            ("HP +.5%", ("", "HP +.5%")),
            ("No numbers", ("", "No numbers")),
        ]
        for (input, expected) in cases {
            let parsed = DeckFormat.twoPiece(input)
            #expect(parsed.value == expected.0 && parsed.name == expected.1)
        }
    }

    @Test func pullsFormatGregorianMatchesDateFormatterAcrossRegions() {
        let now = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01 00:00:00 UTC
        let dates: [Date] = [
            Date(timeIntervalSince1970: 1_709_164_800), // 2024-02-29 00:00:00 UTC (leap day)
            Date(timeIntervalSince1970: 1_709_208_000), // 2024-02-29 12:00:00 UTC
            Date(timeIntervalSince1970: 1_767_225_540), // 2025-12-31 23:59:00 UTC
            now,
            now.addingTimeInterval(9 * 3600 + 38 * 60),
            now.addingTimeInterval(23 * 3600 + 5 * 60),
        ]
        for region in ServerRegion.allCases {
            let format = PullsFormat(region: region)
            let tz = region.timeZone
            for date in dates {
                let refTime = CachedFormatters.shared.date(date, format: "h:mm a", locale: PullsFormat.locale, timeZone: tz)
                #expect(format.time(date) == refTime)

                let sameYear = CachedFormatters.shared.date(date, format: "yyyy", locale: PullsFormat.locale, timeZone: tz)
                    == CachedFormatters.shared.date(now, format: "yyyy", locale: PullsFormat.locale, timeZone: tz)
                let refRecentDay = CachedFormatters.shared.date(
                    date, format: sameYear ? "MMM d" : "MMM d, yyyy", locale: PullsFormat.locale, timeZone: tz
                )
                #expect(format.recentDay(date, now: now) == refRecentDay)

                let sameDay = CachedFormatters.shared.date(date, format: "yyyyMMdd", locale: PullsFormat.locale, timeZone: tz)
                    == CachedFormatters.shared.date(now, format: "yyyyMMdd", locale: PullsFormat.locale, timeZone: tz)
                let refRecent = "\(sameDay ? "today" : refRecentDay), \(refTime)"
                #expect(format.recent(date, now: now) == refRecent)
            }
        }
    }

    @Test @MainActor func pullsHistoryMemoReusesWithinDayAndInvalidatesOnChange() async throws {
        let station = try await openScene(.pulls)
        let memo = PullsHistoryBoard.Memo()
        let first = memo.value(for: station.inputs, channel: .exclusive)
        // Advancing clock by 5 minutes within the same server day keeps the memoized board.
        var sameDayInputs = station.inputs
        sameDayInputs.now = station.inputs.now.addingTimeInterval(300)
        #expect(memo.value(for: sameDayInputs, channel: .exclusive) == first)
        // Switching channel invalidates and returns the other channel's board.
        let weaponBoard = memo.value(for: station.inputs, channel: .wEngine)
        #expect(weaponBoard.channel == .wEngine)
    }

    @Test @MainActor func deckHighlightsDecodeCacheReflectsMutations() throws {
        let uid = try #require(GameUID(rawValue: "1000000001"))
        let initial = AgentsDeckChoices(agents: .specific(1011), bangboos: .bestRated)
        let encoded1 = try JSONEncoder().encode([uid: initial])
        #expect(DeckHighlights.decodedPreferences(from: encoded1)[uid] == initial)
        let updated = AgentsDeckChoices(agents: .specific(1091), bangboos: .specific(53001))
        let encoded2 = try JSONEncoder().encode([uid: updated])
        #expect(DeckHighlights.decodedPreferences(from: encoded2)[uid] == updated)
    }

    @Test func endgameAndEventsFormatGregorianMatchesDateFormatterAcrossRegions() {
        let dates: [Date] = [
            Date(timeIntervalSince1970: 1_709_164_800), // 2024-02-29 00:00:00 UTC (leap day)
            Date(timeIntervalSince1970: 1_709_208_000), // 2024-02-29 12:00:00 UTC
            Date(timeIntervalSince1970: 1_767_225_540), // 2025-12-31 23:59:00 UTC
            Date(timeIntervalSince1970: 1_767_225_600), // 2026-01-01 00:00:00 UTC
            Date(timeIntervalSince1970: 1_767_260_280), // 2026-01-01 09:38:00 UTC
            Date(timeIntervalSince1970: 1_767_308_700), // 2026-01-01 23:05:00 UTC
        ]
        for region in ServerRegion.allCases {
            let ef = EndgameFormat(region: region)
            let evf = EventsFormat(region: region)
            let tz = region.timeZone
            for date in dates {
                #expect(ef.day(date) == CachedFormatters.shared.date(date, format: "MMM d", locale: EndgameFormat.locale, timeZone: tz))
                #expect(ef.weekdayDay(date) == CachedFormatters.shared.date(date, format: "EEE d", locale: EndgameFormat.locale, timeZone: tz))
                #expect(ef.weekday(date) == CachedFormatters.shared.date(date, format: "EEE", locale: EndgameFormat.locale, timeZone: tz))
                #expect(ef.monthCaps(date) == CachedFormatters.shared.date(date, format: "MMM", locale: EndgameFormat.locale, timeZone: tz).uppercased())
                #expect(ef.time(date) == CachedFormatters.shared.date(date, format: "h:mm a", locale: EndgameFormat.locale, timeZone: tz))
                #expect(ef.weekdayTime(date) == CachedFormatters.shared.date(date, format: "EEE h:mm a", locale: EndgameFormat.locale, timeZone: tz))
                #expect(ef.longDay(date) == CachedFormatters.shared.date(date, format: "EEE MMM d", locale: EndgameFormat.locale, timeZone: tz))
                #expect(ef.dayMonth(date) == CachedFormatters.shared.date(date, format: "d MMM", locale: EndgameFormat.locale, timeZone: tz))
                #expect(ef.dayMonthClock(date) == CachedFormatters.shared.date(date, format: "d MMM, HH:mm", locale: EndgameFormat.locale, timeZone: tz))

                #expect(evf.day(date) == CachedFormatters.shared.date(date, format: "MMM d", locale: EventsFormat.locale, timeZone: tz))
                #expect(evf.weekdayDay(date) == CachedFormatters.shared.date(date, format: "EEE MMM d", locale: EventsFormat.locale, timeZone: tz))
                #expect(evf.time(date) == CachedFormatters.shared.date(date, format: "h:mm a", locale: EventsFormat.locale, timeZone: tz))
                #expect(evf.weekdayTime(date) == CachedFormatters.shared.date(date, format: "EEE h:mm a", locale: EventsFormat.locale, timeZone: tz))
                #expect(evf.dayOfMonth(date) == CachedFormatters.shared.date(date, format: "d", locale: EventsFormat.locale, timeZone: tz))
                #expect(evf.weekday(date) == CachedFormatters.shared.date(date, format: "EEE", locale: EventsFormat.locale, timeZone: tz))
                #expect(evf.dayCaps(date) == evf.day(date).uppercased())
            }
        }
        let (fmtStats, fmtCheck) = measure(warmup: 2, runs: 9) {
            let ef = EndgameFormat(region: .america)
            let evf = EventsFormat(region: .america)
            var acc = 0
            for _ in 0..<200 {
                for date in dates {
                    acc &+= ef.dayMonthClock(date).utf8.count &+ evf.weekdayTime(date).utf8.count
                }
            }
            return acc
        }
        #expect(fmtCheck > 0)
        print(fmtStats.line("UIFormats_2400Calls", work: "1200 Endgame + 1200 Events format calls"))
    }

    @Test @MainActor func deckMemosReuseAcrossClockTicksAndInvalidateOnQueryChange() async throws {
        let codexStation = try await openScene(.codex)
        let codexMemo = CodexDeck.Memo()
        let agentsQuery = CodexSearchQuery(category: .agents, text: "")
        let first = codexMemo.value(
            codex: codexStation.codex,
            query: agentsQuery, sort: CodexDeck.defaultSort(.agents),
            group: CodexDeck.defaultGroup(.agents), equippedOnly: false,
            now: codexStation.inputs.now
        )
        let afterTick = codexMemo.value(
            codex: codexStation.codex,
            query: agentsQuery, sort: CodexDeck.defaultSort(.agents),
            group: CodexDeck.defaultGroup(.agents), equippedOnly: false,
            now: codexStation.inputs.now.addingTimeInterval(600)
        )
        #expect(first.deck == afterTick.deck)
        let filtered = codexMemo.value(
            codex: codexStation.codex,
            query: CodexSearchQuery(category: .agents, text: "miyabi"),
            sort: CodexDeck.defaultSort(.agents),
            group: CodexDeck.defaultGroup(.agents), equippedOnly: false,
            now: codexStation.inputs.now
        )
        #expect(filtered.matches != first.matches)

        let codex = codexStation.codex
        let now = codexStation.inputs.now
        let (memoStats, memoCheck) = measure(warmup: 2, runs: 9) {
            var acc = 0
            for _ in 0..<1000 {
                let res = codexMemo.value(
                    codex: codex,
                    query: agentsQuery, sort: CodexDeck.defaultSort(.agents),
                    group: CodexDeck.defaultGroup(.agents), equippedOnly: false,
                    now: now
                )
                acc &+= res.deck.sections.count
            }
            return acc
        }
        #expect(memoCheck > 0)
        print(memoStats.line("CodexDeck_MemoHit_1000", work: "1000 CodexDeck memo hits"))
    }

    @Test @MainActor func sidebarPullsPityReverseScanMatchesSummary() async throws {
        let station = try await openScene(.pulls)
        let uid = try #require(station.inputs.uid)
        var inputs = station.inputs
        inputs.archive.plans = PullPlanStore()
        let baseDate = inputs.now.addingTimeInterval(-86_400)
        var records: [PullRecord] = []
        for i in 1...120 {
            let channel: SignalChannel = i % 3 == 0 ? .wEngine : .exclusive
            let isS = (channel == .exclusive && i == 91)
            records.append(PullRecord(
                id: PullID(rawValue: UInt64(500_000 + i)),
                channel: channel,
                itemID: isS ? 1091 : 1011,
                name: isS ? "Miyabi" : "Anby",
                kind: channel == .wEngine ? .wEngine : .agent,
                rarity: isS ? .s : .b,
                time: baseDate.addingTimeInterval(Double(i) * 60)
            ))
        }
        inputs.archive.pulls = PullHistoryStore()
        inputs.archive.pulls.merge(records, for: uid)
        let expected = inputs.archive.pulls.history(of: uid).summary(of: .exclusive, standardPool: []).pity
        #expect(PublicRoot.pulls.sidebarFact(inputs)?.value == "Pity \(expected)")
    }

    @Test @MainActor func todayMinuteTicksAndScreenProjection() async throws {
        let station = try await openScene(.today)
        let start = station.inputs.now
        let (stats, check) = measure(warmup: 1, runs: 9) {
            var hash: UInt64 = 14_695_981_039_346_656_037
            @inline(__always) func mix(_ v: Int) {
                hash ^= UInt64(bitPattern: Int64(v))
                hash &*= 1_099_511_628_211
            }
            for minute in 0..<120 {
                station.inputs.now = start.addingTimeInterval(Double(minute) * 60)
                let projection = station.todayScreen
                let board = projection.board
                let cards = projection.cards
                let channels = projection.channels
                let codes = projection.codes
                let headReadout = projection.headReadout
                mix(board.battery?.current ?? -1)
                mix(board.bulbs.count)
                mix(board.activeNow.toClaim)
                mix(cards.pass?.daysLeft ?? -1)
                mix(cards.checkIn?.total ?? -1)
                mix(channels.count)
                for ch in channels { mix(ch.title.utf8.count) }
                mix(codes?.count ?? -1)
                if case .today(let status) = headReadout {
                    mix(status.reading.value)
                    mix(status.fact.utf8.count)
                    mix(status.dailiesDone)
                }
            }
            return Int(truncatingIfNeeded: hash)
        }
        station.inputs.now = start
        #expect(check != 0)
        print(stats.line("Today_120mTicks_ScreenProj", work: "120m ticks board+cards+channels+codes+head chk=\(String(format: "%016llx", UInt64(bitPattern: Int64(check))))"))
    }

    @Test @MainActor func todayMemoAndProjectionParityAcrossTicks() async throws {
        let station = try await openScene(.today)
        let start = station.inputs.now
        let format = TodayFormat()
        let initialBuilds = station.todayBoardMemo.buildCount
        let offsets: [TimeInterval] = (0..<120).map { Double($0) * 60 } + [0, 359, 360, 361, 1800, 120]
        for offset in offsets {
            station.inputs.now = start.addingTimeInterval(offset)
            let inputs = station.inputs
            let projection = station.todayScreen
            let freshBoard = TodayBoard(inputs)
            let freshCards = TodayAccountCards(in: inputs)
            let freshChannels = TodayBroadcastChannel.channels(in: inputs)
            let freshCodes = TodayCodesCard.resolve(board: freshBoard, inputs: inputs)
            let freshInstrument = TodayBatteryInstrument(freshBoard, in: inputs)
            let freshHead = format.headReadout(freshBoard, mode: .battery, in: inputs, instrument: freshInstrument)
            #expect(projection.board == freshBoard)
            #expect(projection.cards == freshCards)
            #expect(projection.channels.map(\.title) == freshChannels.map(\.title))
            #expect(projection.channels.map(\.ends) == freshChannels.map(\.ends))
            #expect(projection.codes == freshCodes)
            #expect(projection.instrument == freshInstrument)
            #expect(projection.headReadout == freshHead)
        }
        let buildsForSweep = station.todayBoardMemo.buildCount - initialBuilds
        #expect(buildsForSweep <= 30)
        station.inputs.now = start
    }

    @Test @MainActor func agentsSearchKeystrokeLoop() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let board = station.agentsBoard
        let catalog = station.inputs.catalog
        let remoteArt = station.inputs.remoteArt
        let surfaceMemo = AgentSearchSurface.Memo()
        let queries = ["m", "mi", "miy", "miya", "ice", "st", "an", "sh"].map { AgentSearchQuery(text: $0) }
        let (stats, check) = measure(warmup: 2, runs: 9) {
            var hash: UInt64 = 14_695_981_039_346_656_037
            @inline(__always) func mix(_ v: Int) {
                hash ^= UInt64(bitPattern: Int64(v))
                hash &*= 1_099_511_628_211
            }
            for _ in 0..<25 {
                for query in queries {
                    let surface = surfaceMemo.value(board: board, catalog: catalog, remoteArt: remoteArt)
                    let result = surface.search(query)
                    mix(result.matches.count)
                    mix(result.filterSuggestions.count)
                }
            }
            return Int(truncatingIfNeeded: hash)
        }
        let flipped = surfaceMemo.value(board: board, catalog: catalog, remoteArt: !remoteArt)
        #expect(flipped.search(AgentSearchQuery(text: "miya")).matches.count == surfaceMemo.value(board: board, catalog: catalog, remoteArt: remoteArt).search(AgentSearchQuery(text: "miya")).matches.count)
        #expect(check != 0)
        print(stats.line("AgentsSearch_200Keystrokes", work: "200 keystrokes surface+search chk=\(String(format: "%016llx", UInt64(bitPattern: Int64(check))))"))
    }

    @Test @MainActor func widgetFactsAndNotifyPlanFanout() async throws {
        let suiteName = "StationPublicUI.Bench.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let baseServices = try PublicFixture.services(for: .today)
        let secondAccount = try #require(HoYoLABAccountID(rawValue: "88888888"))
        let secondUID = try #require(GameUID(rawValue: "1000000002"))
        let secondRole = GameRole(uid: secondUID, region: .america, nickname: "AltProxy", level: 55)
        let secondJar = try #require(HoYoLABCookieJar(cookieHeader: "ltuid_v2=88888888; ltoken_v2=second-token; cookie_token_v2=second-cookie"))
        try baseServices.vault.save(secondJar)
        SavedReadGate.save(.paused(.sessionExpired(retcode: -100), since: baseServices.now()), for: secondAccount, to: defaults)

        nonisolated final class DefaultsBox: @unchecked Sendable {
            let defaults: UserDefaults
            init(_ defaults: UserDefaults) { self.defaults = defaults }
        }
        let defaultsBox = DefaultsBox(defaults)

        let services = PublicServices(
            storeFolder: baseServices.storeFolder,
            vault: baseServices.vault,
            session: baseServices.session,
            now: baseServices.now,
            eventsFeed: baseServices.eventsFeed,
            bannersAPI: baseServices.bannersAPI,
            catalogURL: baseServices.catalogURL,
            fallbackRegion: baseServices.fallbackRegion,
            loadGate: { SavedReadGate.load(for: $0, from: defaultsBox.defaults) },
            saveGate: { SavedReadGate.save($0, for: $1, to: defaultsBox.defaults) },
            migrateGate: { SavedReadGate.migrate(to: $0, in: defaultsBox.defaults) },
            remoteArt: false
        )
        let station = PublicStation(services: services)
        await station.openArchiveIfNeeded()
        station.inputs.archive.profiles.upsert(secondRole, linkedAccount: secondAccount)
        station.resolveAccount(force: true)
        station.inputs.notify = PublicNotifySettings()

        let expectedFacts = station.widgetFacts
        let (wfStats, wfCheck) = measure(warmup: 2, runs: 9) {
            var acc = 0
            for _ in 0..<500 {
                let facts = station.widgetFacts
                if facts == expectedFacts { acc &+= 1 }
            }
            return acc
        }
        #expect(wfCheck > 0)
        print(wfStats.line("WidgetFacts_MultiAcct_x500", work: "500 widgetFacts with secondary account"))

        let notifyInputs = station.inputs
        let (npStats, npCheck) = measure(warmup: 2, runs: 9) {
            var acc = 0
            for _ in 0..<5_000 {
                acc &+= PublicNotifyPlan.requests(notifyInputs).count
            }
            return acc
        }
        #expect(npCheck == 0)
        print(npStats.line("NotifyPlan_Disabled_x5000", work: "5000 notify requests when alerts off"))
    }
}
