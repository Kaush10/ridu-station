import CoreGraphics
import Foundation
import Observation
import StationCore
import StationDesignKit
import SwiftUI
import Synchronization
import Testing
@testable import StationPublicUI

/// Paired Release microbenchmarks for Wave 3 StationPublicUI hot paths.
/// Run with: `RIDU_BENCH=1 swift test -c release -Xswiftc -DDEBUG --package-path Packages/StationPublicUI --filter Wave3PublicUI120HzPerfTests`
@Suite(.serialized)
@MainActor
struct Wave3PublicUI120HzPerfTests {
    private static var fullBench: Bool {
        ProcessInfo.processInfo.environment["RIDU_BENCH"] == "1"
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

    @Test func dialTicksReuseGeometryAcrossFractionalStepsAndChangeWithTheChannel() {
        let ticks = PullsDialTicks()
        let agent = PullsDialTicks.Scale(hard: 90, soft: 74)
        let before = ticks.paths(on: agent, pity: 74)
        let after = ticks.paths(on: agent, pity: 74.1)
        #expect(before.unlit.isEmpty)
        var lit = before.lit
        lit.addPath(agent.mark(at: 74))
        #expect(after.lit == lit)
        #expect(ticks.paths(on: agent, pity: 76).lit == after.lit)
        #expect(ticks.paths(on: agent, pity: 89).soft.isEmpty)
        #expect(ticks.segments.buildCount == 1)

        let weapon = PullsDialTicks.Scale(hard: 80, soft: 65)
        let start = ticks.paths(on: weapon, pity: 0)
        #expect(start.lit.isEmpty)
        #expect(!start.unlit.isEmpty)
        #expect(!start.soft.isEmpty)
        #expect(weapon.mark(at: 79) == weapon.mark(at: 78))
        #expect(ticks.segments.buildCount == 2)
    }

    @Test func codexSearchSuggestionsKeystrokeCascade() async throws {
        let station = try await openScene(.codex)
        let codex = station.codex
        let surface = CodexSearchSurface(engine: codex.surface.engine, remoteArt: false)
        let queries: [CodexSearchQuery] = [
            CodexSearchQuery(category: .bosses, text: "i"),
            CodexSearchQuery(category: .bosses, text: "ic"),
            CodexSearchQuery(category: .bosses, text: "bu"),
            CodexSearchQuery(category: .wEngines, text: "a"),
            CodexSearchQuery(category: .wEngines, text: "at"),
            CodexSearchQuery(category: .agents, text: "f"),
            CodexSearchQuery(category: .agents, text: "fi"),
            CodexSearchQuery(category: .driveDiscs, text: "a"),
        ]
        let (stats, check) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<50 {
                for query in queries {
                    let s = surface.suggestions(for: query)
                    acc &+= s.filters.count &+ s.matches.rows.count
                }
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("CodexSearch_Suggestions_8x50", work: "8 keystroke queries x 50 passes"))
    }

    @Test func buildBoardRebuildAcrossRoster() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let board = station.agentsBoard
        let order = board.agents.map(\.id)
        let agentID = try #require(board.agents.first(where: { $0.build != nil })?.id)

        let (stats, check) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<100 {
                if let build = BuildBoard(station.inputs, roster: board, agent: agentID, order: order) {
                    acc &+= build.slots.count &+ build.stats.count &+ (build.weakest?.slot.rawValue ?? 0)
                }
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("BuildBoard_Rebuild_x100", work: "BuildBoard init + stats + weakest x 100"))
    }

    @Test func agentsBoardStarRebuildAndDerivedQueries() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let uid = try #require(station.inputs.uid)
        let board = station.agentsBoard
        let ids = board.agents.map(\.id)
        let firstID = try #require(ids.first)

        let (starStats, starCheck) = measure(warmup: 1, runs: 9) {
            var acc = 0
            for step in 0..<10 {
                station.inputs.archive.roster.setStarred(step % 2 == 0, agent: firstID, for: uid)
                let rebuilt = station.agentsBoard
                acc &+= rebuilt.agents.count
            }
            return acc
        }
        #expect(starCheck > 0)
        print(starStats.line("AgentsBoard_StarRebuild_x10", work: "10 star toggles -> station.agentsBoard"))

        let (derivedStats, derivedCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<100 {
                let g1 = board.gradeOverview
                let g2 = board.gradeOverview
                let dom = board.domain
                acc &+= g1.gradedCount &+ g2.upgradeNext.count &+ (dom?.suits.count ?? 0)
                for id in ids {
                    if let a = board.agent(id) { acc &+= a.level }
                }
            }
            return acc
        }
        #expect(derivedCheck > 0)
        print(derivedStats.line("AgentsBoard_DerivedAndLookup_x100", work: "2x gradeOverview + domain + N lookups x 100"))
    }

    @Test func todayBoardMinuteTicksAndActivity() async throws {
        let station = try await openScene(.today)
        let uid = try #require(station.inputs.uid)
        let baseDate = station.inputs.now.addingTimeInterval(-90 * 86_400)
        var records: [PullRecord] = []
        records.reserveCapacity(4_000)
        for i in 1...4_000 {
            let isS = (i % 75) == 0
            records.append(PullRecord(
                id: PullID(rawValue: UInt64(500_000 + i)),
                channel: .exclusive,
                itemID: isS ? 1091 : 1011,
                name: isS ? "Miyabi" : "Anby",
                kind: .agent,
                rarity: isS ? .s : .b,
                time: baseDate.addingTimeInterval(Double(i) * 1_800)
            ))
        }
        station.inputs.archive.pulls.merge(records, for: uid)
        let startNow = station.inputs.now

        let (stats, check) = measure(warmup: 1, runs: 9) {
            var acc = 0
            for minute in 0..<60 {
                station.inputs.now = startNow.addingTimeInterval(Double(minute) * 60)
                let tb = station.todayBoard
                acc &+= (tb.activity?.activeDays ?? 0) &+ tb.activeNow.rail.count
            }
            return acc
        }
        station.inputs.now = startNow
        #expect(check > 0)
        print(stats.line("TodayBoard_MinuteTicks_60x", work: "4k pulls x 60 same-day minute ticks"))
    }

    @Test func endgameBoardMinuteTicks() async throws {
        let station = try await openScene(.endgame)
        let startNow = station.inputs.now
        let (stats, check) = measure(warmup: 1, runs: 9) {
            var acc = 0
            for minute in 0..<30 {
                station.inputs.now = startNow.addingTimeInterval(Double(minute) * 60)
                let eb = station.endgameBoard
                acc &+= eb.readout.utf8.count &+ eb.savedSquads.count
            }
            return acc
        }
        station.inputs.now = startNow
        #expect(check > 0)
        print(stats.line("EndgameBoard_MinuteTicks_30x", work: "30 same-cycle minute ticks"))
    }

    @Test func driveDiscInspectBoardRebuild() async throws {
        let station = try await openScene(.codex)
        await station.readAgents()
        await station.loadDriveDisc(id: nil, name: "Astral Voice")
        let discSet = try #require(station.inputs.catalog.discSets.first)
        let (stats, check) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<100 {
                let b = DriveDiscInspectBoard(station.inputs, id: discSet.id, name: discSet.name)
                let d = DriveDiscDeck(station.inputs, startingAt: discSet.id)
                acc &+= b.wearers.count &+ d.sets.count
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("DriveDiscInspect_AndDeck_x100", work: "DriveDiscInspectBoard + Deck x 100"))
    }

    @Test func buildAgentPagerHeroCRTGlassRender() throws {
        let (stats, check) = try measure(warmup: 1, runs: 7) {
            var acc = 0
            for step in 0..<20 {
                let h = 216 - CGFloat(step) * 5
                let view = Color.clear
                    .frame(width: 361, height: h)
                    .crtGlass(radius: 12, depth: .hero, cached: false)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 3
                let img = try #require(renderer.cgImage)
                acc &+= img.height
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("BuildPager_CRTGlassUncached_20f", work: "361x(216..121) @3x x 20 frames"))
    }

    @Test func sidebarLayoutDecodeAndFacts() async throws {
        let station = try await openScene(.today)
        let inputs = station.inputs
        let destinations = PublicRoot.allCases
        let layout = SidebarLayout(ids: destinations.map(\.id), saved: Data())
        let saved = layout.data

        let (stats, check) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<100 {
                let decoded = SidebarLayout(ids: destinations.map(\.id), saved: saved)
                for dest in destinations where !decoded.hidden.contains(dest.id) {
                    if let fact = dest.sidebarFact(inputs) {
                        acc &+= fact.value.utf8.count
                    }
                }
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("Sidebar_DecodeAndFacts_x100", work: "SidebarLayout decode + 6 facts x 100"))
    }

    @Test func singlePassSearchSuggestionsMatchesExhaustiveReference() async throws {
        let station = try await openScene(.codex)
        let surface = CodexSearchSurface(engine: station.codex.surface.engine, remoteArt: false)
        let queries: [CodexSearchQuery] = [
            CodexSearchQuery(category: .bosses, text: "i"),
            CodexSearchQuery(category: .bosses, text: "ic"),
            CodexSearchQuery(category: .bosses, text: "fr"),
            CodexSearchQuery(category: .bosses, text: "bu"),
            CodexSearchQuery(category: .bosses, text: "ic", tokens: [.weakness(.fire)]),
            CodexSearchQuery(category: .wEngines, text: "s"),
            CodexSearchQuery(category: .wEngines, text: "at"),
            CodexSearchQuery(category: .agents, text: "fr"),
            CodexSearchQuery(category: .agents, text: "fi"),
            CodexSearchQuery(category: .agents, text: "mi", tokens: [.rank(.s)]),
            CodexSearchQuery(category: .driveDiscs, text: "a"),
            CodexSearchQuery(category: .bangboos, text: "i"),
            CodexSearchQuery(category: .bosses, text: "zzzzz"),
        ]
        for query in queries {
            let fast = surface.suggestions(for: query)
            let results = surface.search(query)
            let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
            var titles: Set<String> = []
            let offered = results.filterSuggestions.filter { titles.insert(surface.chipTitle(of: $0)).inserted }
            let expectedCounts = offered.map { token -> String in
                var q = query; q.text = ""; q.setTokens(query.tokens + [token])
                return "\(surface.search(q).matches.count) of \(results.totalCount)"
            }
            #expect(fast.filters.map(\.count) == expectedCounts, "Filter counts mismatch for \(query)")

            let hidden = results.filterSuggestions.filter { !offered.contains($0) }
            func ids(_ tokens: [CodexSearchToken]) -> Set<String> {
                Set(tokens.flatMap { token -> [String] in
                    var q = query; q.text = ""; q.setTokens(query.tokens + [token])
                    return surface.search(q).matches.map { surface.row($0, focus: nil).id }
                })
            }
            let strays = hidden.isEmpty ? Set<String>() : ids(hidden).subtracting(ids(offered))
            let focus = query.tokens.first ?? offered.first
            let expectedIDs = results.matches.map { surface.row($0, focus: focus) }
                .filter { !strays.contains($0.id) || $0.name.localizedStandardContains(text) }
                .map(\.id)
            #expect(fast.matches.rows.map(\.row.id) == expectedIDs, "Match rows mismatch for \(query)")

            let expectedTitleTokens: [CodexSearchToken]
            if query.tokens.isEmpty, let top = offered.first, !expectedIDs.isEmpty {
                var q = query; q.text = text; q.setTokens([top])
                expectedTitleTokens = surface.search(q).matches.count == expectedIDs.count ? [top] : []
            } else {
                expectedTitleTokens = query.tokens
            }
            #expect(fast.matches.title == surface.heading(expectedTitleTokens, in: query), "Title mismatch for \(query)")
        }
    }

    @Test func publicActivityMemoInvalidatesOnGameDayAndPullBoundary() async throws {
        let station = try await openScene(.today)
        let start = station.inputs.now
        let sameDay = station.todayBoard
        #expect(sameDay == TodayBoard(station.inputs))

        // Advance 10 minutes within the same GameDay: must match fresh TodayBoard(inputs).
        station.inputs.now = start.addingTimeInterval(600)
        #expect(station.todayBoard == TodayBoard(station.inputs))

        // Advance past the next daily reset: GameDay flips, must invalidate and match fresh TodayBoard.
        station.inputs.now = station.inputs.clock.nextDailyReset(after: start).addingTimeInterval(60)
        let nextDay = station.todayBoard
        #expect(nextDay == TodayBoard(station.inputs))
        #expect(nextDay.activity?.today != sameDay.activity?.today)

        // Add a future-dated S-rank pull and step across its arrival time.
        let uid = try #require(station.inputs.uid)
        let arrival = station.inputs.now.addingTimeInterval(120)
        let futurePull = PullRecord(
            id: PullID(rawValue: 999_999_001), channel: .exclusive, itemID: 1091,
            name: "Miyabi", kind: .agent, rarity: .s, time: arrival
        )
        station.inputs.archive.pulls.merge([futurePull], for: uid)
        let beforeArrival = station.todayBoard
        #expect(beforeArrival == TodayBoard(station.inputs))
        station.inputs.now = arrival.addingTimeInterval(1)
        let afterArrival = station.todayBoard
        #expect(afterArrival == TodayBoard(station.inputs))
        #expect((afterArrival.activity?.milestones ?? 0) == (beforeArrival.activity?.milestones ?? 0) + 1)

        // Rewind clock backward within the same GameDay across the pull timestamp: must invalidate cleanly.
        station.inputs.now = arrival.addingTimeInterval(-10)
        let rewound = station.todayBoard
        #expect(rewound == TodayBoard(station.inputs))
        #expect(rewound.activity?.milestones == beforeArrival.activity?.milestones)

        // Replacing PublicCompanionState wholesale must never collide on revision tokens.
        let freshA = PublicCompanionState()
        let freshB = PublicCompanionState()
        #expect(freshA.assaultRevision != freshB.assaultRevision)
        #expect(freshA.bossesRevision != freshB.bossesRevision)
        #expect(freshA.wEnginesRevision != freshB.wEnginesRevision)
        #expect(freshA.driveDiscsRevision != freshB.driveDiscsRevision)
    }

    @Test func endgameBoardCoreMemoMatchesReferenceAcrossTicksAndRollovers() async throws {
        let station = try await openScene(.endgame)
        let start = station.inputs.now
        for offsetMinutes in [0, 1, 15, 60, 180, 24 * 60] {
            station.inputs.now = start.addingTimeInterval(Double(offsetMinutes) * 60)
            #expect(station.endgameBoard == EndgameBoard(station.inputs), "Mismatch at +\(offsetMinutes)m")
        }
        // Step past the open cycle close boundary.
        if let close = station.endgameBoard.resetsAt {
            station.inputs.now = close.addingTimeInterval(120)
            #expect(station.endgameBoard == EndgameBoard(station.inputs))
        }
    }

    @Test func agentsGradeCacheInvalidatesOnBuildChangeAndAccountSwitch() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        let uid = try #require(station.inputs.uid)
        let agent = try #require(station.agentsBoard.agents.first(where: { !($0.build?.value.discs.isEmpty ?? true) }))
        let initialGrade = agent.grade

        // Star toggle must produce identical board grades.
        station.inputs.archive.roster.setStarred(!agent.isStarred, agent: agent.id, for: uid)
        #expect(station.agentsBoard.agent(agent.id)?.grade == initialGrade)
        #expect(station.agentsBoard == AgentsBoard(station.inputs))

        // Mutating the agent's build must invalidate that agent's cached grade.
        if let currentBuild = station.inputs.roster?.build(of: agent.id)?.value {
            let cache = AgentsBoard.GradeCache()
            let profile = station.inputs.catalog.buildProfiles.profile(for: agent.id, specialty: agent.specialty,
                                                                       attribute: agent.attribute)
            let cachedFirst = cache.grade(for: agent.id, uid: uid, build: currentBuild, profile: profile)
            #expect(cachedFirst == initialGrade)
            let emptyDiscsBuild = try #require(AgentBuild(
                agentID: currentBuild.agentID, source: currentBuild.source, level: currentBuild.level,
                mindscape: currentBuild.mindscape, engine: currentBuild.engine, discs: [],
                skills: currentBuild.skills, stats: currentBuild.stats
            ))
            let mutated = cache.grade(for: agent.id, uid: uid, build: emptyDiscsBuild, profile: profile)
            #expect(mutated != initialGrade)
            #expect(mutated == DiscGradingEngine.grade(emptyDiscsBuild, profile: profile))
            // Switching profile to nil must invalidate cleanly.
            let noProfile = cache.grade(for: agent.id, uid: uid, build: currentBuild, profile: nil)
            #expect(noProfile == DiscGradingEngine.grade(currentBuild, profile: nil))
            // Switching uid must clear and recompute cleanly.
            let otherUID = GameUID(rawValue: "9999999999")
            let switched = cache.grade(for: agent.id, uid: otherUID, build: currentBuild, profile: profile)
            #expect(switched == initialGrade)
        }
    }

    @Test func deckHeaderFadesIsolatesPerBandObservation() {
        let fades = DeckHeaderFades()
        let bandA = DeckBandCards(section: "secA", cards: [], isFirst: true, isLast: false)
        let bandB = DeckBandCards(section: "secB", cards: [], isFirst: true, isLast: false)
        let observedAChanged = Mutex(false)
        withObservationTracking {
            _ = fades.strength(in: [bandA])
        } onChange: {
            observedAChanged.withLock { $0 = true }
        }
        // Mutating and removing section B's band must NOT invalidate section A's header!
        fades.set(bandB, value: 0.25)
        fades.remove(bandB)
        #expect(!observedAChanged.withLock { $0 })

        // Mutating section A's own band MUST invalidate section A's header.
        fades.set(bandA, value: 0.5)
        #expect(observedAChanged.withLock { $0 })
    }

    @Test func pullAdvisorCrossPresentationCacheAndSectionsParity() async throws {
        let station = try await openScene(.endgame)
        await station.readAgents()
        let context = PullAdvisorContext(inputs: station.inputs)
        #expect(station.cachedPullAdvisor(for: context) == nil)
        let board = await PullAdvisorBoard.load(context)
        station.cachePullAdvisor(board, for: context)
        #expect(station.cachedPullAdvisor(for: context) == board)

        if case .advice(let advice) = board {
            for scope in PullAdvisorScope.allCases {
                let grouped = Dictionary(grouping: advice.candidates, by: \.lift)
                let expected = scope.lifts.compactMap { lift in
                    grouped[lift].map { PullAdvisorSection(lift: lift, candidates: $0) }
                }
                #expect(advice.sections(scope) == expected)
            }
        }
    }

    @Test func brushWordmarkLazyCacheCoversAllNames() throws {
        for name in BrushWordmark.Name.allCases {
            let baked = try #require(BrushWordmark.bakedImages[name])
            #expect(baked.image.width > 0 && baked.image.height > 0)
            #expect(BrushWordmark.bakedImages[name]?.image === baked.image)
        }
    }
}
