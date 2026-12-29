import CoreGraphics
import Foundation
import Observation
import StationCore
import StationDesignKit
import SwiftUI
import Synchronization
import Testing
@testable import StationPublicUI

/// Paired Release microbenchmarks and parity checks for Wave 4 StationPublicUI hot paths.
/// Run with: `RIDU_BENCH=1 swift test -c release -Xswiftc -DDEBUG --package-path Packages/StationPublicUI --filter Wave4PublicUI120HzPerfTests`
@Suite(.serialized)
@MainActor
struct Wave4PublicUI120HzPerfTests {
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

    @Test func pullsHistoryBoardKeystrokeMemoLookup() async throws {
        let station = try await openScene(.pulls)
        let uid = try #require(station.inputs.uid)
        let baseDate = station.inputs.now.addingTimeInterval(-90 * 86_400)
        var records: [PullRecord] = []
        records.reserveCapacity(4_000)
        for i in 1...4_000 {
            let isS = (i == 3_930) || (i < 3_930 && i % 75 == 0)
            records.append(PullRecord(
                id: PullID(rawValue: UInt64(900_000 + i)),
                channel: .exclusive,
                itemID: isS ? 1091 : 1011,
                name: isS ? "Miyabi" : "Anby",
                kind: .agent,
                rarity: isS ? .s : .b,
                time: baseDate.addingTimeInterval(Double(i) * 1_800)
            ))
        }
        station.inputs.archive.pulls.merge(records, for: uid)
        let evidenceJSON = #"{"newest":"904000","sRank":"903930","pullsSinceS":70,"sRankItemID":1091}"#
        let evidence = try JSONDecoder().decode(SignalSearchImporter.PityEvidence.self, from: Data(evidenceJSON.utf8))
        station.inputs.archive.pulls.recordImport(for: uid, at: station.inputs.now,
                                                  pityEvidence: [.exclusive: evidence],
                                                  now: station.inputs.now)
        let memo = PullsHistoryBoard.Memo()
        _ = memo.value(for: station.inputs, channel: .exclusive)

        let (stats, check) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<2_000 {
                let board = memo.value(for: station.inputs, channel: .exclusive)
                acc &+= board.totalPulls
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("PullsHistory_MemoHit_4kPulls_x2000", work: "4k pulls w/ pityEvidence x 2000 memo hits"))
    }

    @Test func eventsAndPullsMinuteTicks() async throws {
        let eventsStation = try await openScene(.events)
        let eventsStart = eventsStation.inputs.now
        let timelineMemo = EventsTimeline.Memo()
        let eventsFormat = EventsFormat(region: eventsStation.inputs.region)
        let (evStats, evCheck) = measure(warmup: 1, runs: 9) {
            var acc = 0
            for minute in 0..<120 {
                eventsStation.inputs.now = eventsStart.addingTimeInterval(Double(minute) * 60)
                let board = eventsStation.eventsBoard
                let timeline = timelineMemo.value(for: board, inputs: eventsStation.inputs, format: eventsFormat)
                acc &+= board.deadlines.count &+ (timeline?.lanes.count ?? 0)
            }
            return acc
        }
        eventsStation.inputs.now = eventsStart
        #expect(evCheck > 0)
        print(evStats.line("EventsBoard_Timeline_120mTicks", work: "120 one-minute ticks EventsBoard + Timeline"))

        let pullsStation = try await openScene(.pulls)
        let pullsStart = pullsStation.inputs.now
        let pullsMemo = PullsBoard.Memo()
        let (pStats, pCheck) = measure(warmup: 1, runs: 9) {
            var acc = 0
            for minute in 0..<120 {
                pullsStation.inputs.now = pullsStart.addingTimeInterval(Double(minute) * 60)
                let board = pullsMemo.value(for: pullsStation.inputs, horizon: nil)
                acc &+= board.farming.byHorizon &+ board.dials.count
            }
            return acc
        }
        pullsStation.inputs.now = pullsStart
        #expect(pCheck > 0)
        print(pStats.line("PullsBoard_120mTicks", work: "120 one-minute ticks PullsBoard.Memo"))
    }

    @Test func pullsEndgameEventsFormatting() {
        let pFmt = PullsFormat(region: .america)
        let base = Date(timeIntervalSince1970: 1_760_000_000)
        let dates = (0..<20).map { base.addingTimeInterval(Double($0) * 13_740) }
        let days = (0..<20).map { GameDay(year: 2026, month: 1, day: 1)!.adding(days: $0 * 7) }
        let nums = [0, 7, 42, 160, 1_280, 16_000, 65_432, 1_234_567]

        let (stats, check) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<250 {
                for d in dates {
                    acc &+= pFmt.timestamp(d).utf8.count
                        &+ pFmt.day(d).utf8.count
                        &+ pFmt.monthYear(d).utf8.count
                        &+ pFmt.weekdayDay(d).utf8.count
                }
                for gd in days {
                    acc &+= pFmt.day(gd).utf8.count
                }
                for n in nums {
                    acc &+= PullsFormat.number(n).utf8.count
                        &+ PullsFormat.decimal(Double(n) / 13.0).utf8.count
                        &+ EndgameFormat.number(n).utf8.count
                        &+ EndgameFormat.clear(n % 600).utf8.count
                        &+ EventsFormat.number(n).utf8.count
                        &+ EventsFormat.seconds(Double(n % 120)).utf8.count
                }
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("UIFormats_PullsEndgameEvents_x250", work: "5k Pulls dates + 2k numbers/clears/decimals"))
    }

    @Test func endgameMemoHitAndCodexPagerAndCompanionBossLookup() async throws {
        let endgameStation = try await openScene(.endgame)
        await endgameStation.readAgents()
        _ = endgameStation.endgameBoard

        let (ebStats, ebCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<2_000 {
                acc &+= endgameStation.endgameBoard.readout.utf8.count
            }
            return acc
        }
        #expect(ebCheck > 0)
        print(ebStats.line("EndgameBoard_MemoHit_x2000", work: "full roster EndgameBoard memo hit x 2000"))

        let codexStation = try await openScene(.codex)
        let catalog = codexStation.inputs.catalog
        let bangboo = try #require(catalog.bangboos.first)
        let codexBoard = CodexBoard(codexStation.inputs)
        let bQuery = CodexSearchQuery(category: .bangboos)
        let deck = CodexDeck.make(codexBoard, query: bQuery,
                                  matches: CodexDeck.matches(bQuery, engine: CodexSearchEngine(codexStation.inputs), board: codexBoard),
                                  sort: CodexDeck.defaultSort(.bangboos), group: nil, equippedOnly: false,
                                  now: codexStation.inputs.now)
        let route = CodexSheetRoute.bangboo(name: bangboo.name)
        let browse = CodexBrowse(opening: route, from: deck, catalog: catalog, uid: codexStation.inputs.uid)
        let (pagerStats, pagerCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<200 {
                let pager = CodexPager(route, browse: browse, catalog: catalog, uid: codexStation.inputs.uid)
                acc &+= pager.pages.count &+ (pager.index ?? 0)
            }
            return acc
        }
        #expect(pagerCheck > 0)
        print(pagerStats.line("CodexPager_BangbooInit_x200", work: "CodexPager(.bangboo) sort + match x 200"))

        var companion = PublicCompanionState()
        let decoder = JSONDecoder()
        for boss in catalog.endgame.bosses.prefix(20) {
            let escapedName = boss.name.replacingOccurrences(of: "\"", with: "\\\"")
            let json = """
            {"name":"\(escapedName)","wikiTitle":"\(escapedName) (Boss)","weaknesses":[],"resistances":[],"phases":[],"overview":{"paragraphs":[]}}
            """
            let intel = try decoder.decode(BossIntel.self, from: Data(json.utf8))
            companion.store(boss: intel)
        }
        let bossNames = catalog.endgame.bosses.map(\.name) + ["Unknown Boss Alpha", "Unknown Boss Beta", "Corrupted Phantom"]
        let (bossStats, bossCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<500 {
                for name in bossNames {
                    if let hit = companion.bossIntel(named: name) { acc &+= hit.name.utf8.count }
                }
            }
            return acc
        }
        #expect(bossCheck > 0)
        print(bossStats.line("Companion_BossIntel_Lookup_x500", work: "\(bossNames.count) bosses (hits+misses) x 500"))
    }

    @Test func widgetLibraryLivePortraitReads() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "wave4-widgetlib-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let space = CGColorSpaceCreateDeviceRGB()
        let ctx = try #require(CGContext(data: nil, width: 420, height: 420, bitsPerComponent: 8,
                                         bytesPerRow: 420 * 4, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(red: 0.3, green: 0.2, blue: 0.7, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 420, height: 420))
        let img = try #require(ctx.makeImage())

        let library = WidgetLibrary(folder: dir)
        let trial = PublicWidgetSnapshot.Trial(AssaultCycle.Run(boss: "Dead End Butcher", stars: 3, score: 22_000))
        try library.cachePortrait(img, for: trial)

        let (stats, check) = measure(warmup: 1, runs: 7) {
            var acc = 0
            for _ in 0..<50 {
                if let loaded = library.livePortrait(for: trial) {
                    acc &+= loaded.width
                }
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("WidgetLibrary_LivePortrait_x50", work: "420px livePortrait disk+decode x 50"))
    }

    @Test func eventsAndPullsBoundaryMemosMatchFreshAcrossTicksAndRewinds() async throws {
        let eventsStation = try await openScene(.events)
        let evStart = eventsStation.inputs.now
        let evFormat = EventsFormat(region: eventsStation.inputs.region)
        let timelineMemo = EventsTimeline.Memo()
        let offsets: [TimeInterval] = [0, 60, 600, 3_600, 12 * 3_600, 24 * 3_600, 48 * 3_600, 3_600, 0]
        for delta in offsets {
            eventsStation.inputs.now = evStart.addingTimeInterval(delta)
            let memoBoard = eventsStation.eventsBoard
            let freshBoard = EventsBoard(eventsStation.inputs)
            #expect(memoBoard == freshBoard, "EventsBoard mismatch at delta=\(delta)")
            let memoTL = timelineMemo.value(for: memoBoard, inputs: eventsStation.inputs, format: evFormat)
            let freshTL = freshBoard.timeline.map {
                EventsTimeline($0, now: eventsStation.inputs.now, format: evFormat) { banner in
                    banner.featured.first.flatMap { eventsStation.inputs.catalog.agent(named: $0)?.portrait }
                }
            }
            #expect(memoTL == freshTL, "EventsTimeline mismatch at delta=\(delta)")
        }
        eventsStation.inputs.now = evStart

        let pullsStation = try await openScene(.pulls)
        let pStart = pullsStation.inputs.now
        let pullsMemo = PullsBoard.Memo()
        for delta in offsets {
            pullsStation.inputs.now = pStart.addingTimeInterval(delta)
            let memoBoard = pullsMemo.value(for: pullsStation.inputs, horizon: nil)
            let freshContext = PullsContext(pullsStation.inputs, engine: GachaProbabilityEngine())
            let freshBudget = PullsForecast.Budget(freshContext)
            #expect(memoBoard.farming == freshBudget, "PullsBoard budget mismatch at delta=\(delta)")
            #expect(memoBoard.dials == [SignalChannel.exclusive, .wEngine].map { PullsBoard.Dial(freshContext, channel: $0) })
            #expect(memoBoard.onNow == PullsBoard.OnNow(freshContext, targets: memoBoard.targets))
            #expect(memoBoard.next == PullsBoard.NextPhase(freshContext, targets: memoBoard.targets))
        }
        pullsStation.inputs.now = pStart
    }

    @Test func pullsEndgameEventsFormatMatchesICUReference() {
        let locale = Locale(identifier: "en_US")
        let dfTimestamp = DateFormatter(); dfTimestamp.locale = locale; dfTimestamp.dateFormat = "MMM d, yyyy · h:mm a"
        let dfDay = DateFormatter(); dfDay.locale = locale; dfDay.dateFormat = "MMM d"
        let dfMonthYear = DateFormatter(); dfMonthYear.locale = locale; dfMonthYear.dateFormat = "MMM yyyy"
        let dfWeekdayDay = DateFormatter(); dfWeekdayDay.locale = locale; dfWeekdayDay.dateFormat = "EEE MMM d"

        let sampleDates = [
            Date(timeIntervalSince1970: 1_709_164_800), // 2024-02-29 00:00 UTC (leap day!)
            Date(timeIntervalSince1970: 1_709_208_000), // 2024-02-29 12:00 UTC (noon!)
            Date(timeIntervalSince1970: 1_760_000_000),
            Date(timeIntervalSince1970: 1_767_225_540), // 2025-12-31 23:59 UTC
        ]
        for region in ServerRegion.allCases {
            let pFmt = PullsFormat(region: region)
            let evFmt = EventsFormat(region: region)
            let tz = region.timeZone
            dfTimestamp.timeZone = tz; dfDay.timeZone = tz; dfMonthYear.timeZone = tz; dfWeekdayDay.timeZone = tz
            var cal = Calendar(identifier: .gregorian); cal.timeZone = tz
            for date in sampleDates {
                #expect(pFmt.timestamp(date) == dfTimestamp.string(from: date))
                #expect(pFmt.day(date) == dfDay.string(from: date))
                #expect(pFmt.monthYear(date) == dfMonthYear.string(from: date))
                #expect(pFmt.weekdayDay(date) == dfWeekdayDay.string(from: date))
                #expect(evFmt.startOfDay(date) == cal.startOfDay(for: date))
            }
        }
        for v in [0, 1, -1, 999, 1_000, -12_345, 1_234_567, Int.min, Int.max] {
            let expected = v.formatted(.number.locale(locale))
            #expect(PullsFormat.number(v) == expected)
            #expect(EndgameFormat.number(v) == expected)
            #expect(EventsFormat.number(v) == expected)
        }
        for d in [0.0, -0.0, 0.05, 0.15, 0.25, 0.35, 0.45, 0.55, 0.65, 0.75, 0.85, 0.95, 1.15, 12.34, 35.85, 99.95, 100.0, -1.15, -3.45, -35.85] {
            #expect(PullsFormat.decimal(d) == String(format: "%.1f", locale: locale, d))
        }
        for s in [0, 1, 9, 10, 59, 60, 61, 125, 599] {
            #expect(EndgameFormat.clear(s) == "\(s / 60):\(String(format: "%02d", s % 60))")
            #expect(EventsFormat.seconds(Double(s)) == "\(s / 60):\(String(format: "%02d", s % 60))")
        }
    }

    @Test func widgetLibraryLivePortraitInvalidatesOnFileUpdate() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "wave4-portrait-inv-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        func makeSolid(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, size: Int) throws -> CGImage {
            let space = CGColorSpaceCreateDeviceRGB()
            let ctx = try #require(CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                             bytesPerRow: size * 4, space: space,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.setFillColor(red: r, green: g, blue: b, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
            return try #require(ctx.makeImage())
        }

        let library = WidgetLibrary(folder: dir)
        let trialA = PublicWidgetSnapshot.Trial(AssaultCycle.Run(boss: "Dead End Butcher", stars: 3, score: 22_000))
        let trialB = PublicWidgetSnapshot.Trial(AssaultCycle.Run(boss: "Notorious - Pompey", stars: 3, score: 21_000))

        try library.cachePortrait(try makeSolid(1, 0, 0, size: 64), for: trialA)
        let file = dir.appending(path: "live-assault.json")
        let timestamp = Date(timeIntervalSince1970: 1_800_000_000)
        try FileManager.default.setAttributes([.modificationDate: timestamp], ofItemAtPath: file.path)
        let first = try #require(library.livePortrait(for: trialA))
        let second = try #require(library.livePortrait(for: trialA))
        #expect(first === second)
        #expect(library.livePortrait(for: trialB) == nil)

        let original = try String(contentsOf: file, encoding: .utf8)
        try Data(original.replacing("Dead End Butcher", with: "Dead End ButcheX").utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: timestamp], ofItemAtPath: file.path)
        #expect(library.livePortrait(for: trialA) == nil)

        // Overwrite with a different boss (simulating cross-process update): stamp changes and cache must invalidate.
        try library.cachePortrait(try makeSolid(0, 1, 0, size: 80), for: trialB)
        let updated = try #require(library.livePortrait(for: trialB))
        #expect(updated.width == 80)
        #expect(library.livePortrait(for: trialA) == nil)
    }

    @Test func pullsHistoryMemoInvalidatesWhenPityEvidenceChanges() async throws {
        let station = try await openScene(.pulls)
        let uid = try #require(station.inputs.uid)
        let nextBase = (station.inputs.archive.pulls.history(of: uid).records.map(\.id.rawValue).max() ?? 0) + 100
        let baseDate = station.inputs.now.addingTimeInterval(-3_600)
        let records = [
            PullRecord(id: PullID(rawValue: nextBase), channel: .exclusive, itemID: 1091,
                       name: "Miyabi", kind: .agent, rarity: .s, time: baseDate),
            PullRecord(id: PullID(rawValue: nextBase + 1), channel: .exclusive, itemID: 1011,
                       name: "Anby", kind: .agent, rarity: .b, time: baseDate.addingTimeInterval(60)),
        ]
        station.inputs.archive.pulls.merge(records, for: uid)
        let memo = PullsHistoryBoard.Memo()
        let before = memo.value(for: station.inputs, channel: .exclusive)
        #expect(!before.isPityVerified)

        let evidenceJSON = #"{"newest":"\#(nextBase + 1)","sRank":"\#(nextBase)","pullsSinceS":1,"sRankItemID":1091}"#
        let evidence = try JSONDecoder().decode(SignalSearchImporter.PityEvidence.self, from: Data(evidenceJSON.utf8))
        let syncTime = station.inputs.now.addingTimeInterval(1)
        station.inputs.archive.pulls.recordImport(for: uid, at: syncTime,
                                                  pityEvidence: [.exclusive: evidence],
                                                  now: syncTime)
        let after = memo.value(for: station.inputs, channel: .exclusive)
        #expect(after.isPityVerified)
        #expect(after.pity == 1)
    }

    @Test func pullsPlanEditorDirtyMatchesInitialGoalKinds() {
        var draft = PullsPlanEditor.Draft(entry: .new, plan: nil)
        let start = PullsPlanEditor.Draft(entry: .new, plan: nil)
        #expect(!draft.isDirty)
        #expect(draft.initialGoals().map(\.kind) == start.initialGoals().map(\.kind))

        // Changing unused engineCopies while kind == .agent must NOT mark the draft dirty.
        draft.firstGoal.engineCopies = 3
        #expect(!draft.isDirty)
        #expect(draft.initialGoals().map(\.kind) == start.initialGoals().map(\.kind))

        // Switching to .both or bumping agentCopies DOES mark the draft dirty.
        draft.firstGoal.kind = .both
        #expect(draft.isDirty)
        #expect(draft.initialGoals().map(\.kind) != start.initialGoals().map(\.kind))

        draft.firstGoal.kind = .agent
        draft.firstGoal.agentCopies = 2
        #expect(draft.isDirty)
        #expect(draft.initialGoals().map(\.kind) != start.initialGoals().map(\.kind))
    }

    @Test func eventsBoardMemoInvalidatesWhenIsLinkedChanges() async throws {
        let station = try await openScene(.events)
        let role = try #require(station.inputs.account.role)
        let memo = EventsBoard.Memo()

        station.inputs.account = .uidOnly(role)
        let unlinkedBoard = memo.value(for: station.inputs) { EventsBoard(station.inputs) }
        #expect(unlinkedBoard == EventsBoard(station.inputs))

        station.inputs.account = .hoyolab(role, try #require(HoYoLABAccountID(rawValue: "999999")))
        let linkedBoard = memo.value(for: station.inputs) { EventsBoard(station.inputs) }
        #expect(linkedBoard == EventsBoard(station.inputs))
        #expect(memo.buildCount == 2)
    }

    @Test func forecastRewindsThroughAnExtrapolatedAssaultReset() async throws {
        let station = try await openScene(.pulls)
        let memo = PullsBoard.Memo()
        station.inputs.account = .none
        station.inputs.fallbackRegion = .europe
        let horizon = day("2026-12-24")
        for now in [america(12, 21, 4, 1), america(12, 21, 3, 59)] {
            station.inputs.now = now
            let fresh = PullsContext(PullsContext.Input(station.inputs, horizon: horizon), engine: GachaProbabilityEngine())
            #expect(memo.value(for: station.inputs, horizon: horizon).farming == PullsForecast.Budget(fresh))
        }
    }

    @Test func membershipPurchaseCountsThroughTheHorizonSecond() async throws {
        let station = try await openScene(.pulls)
        let memo = PullsBoard.Memo()
        let clock = station.inputs.clock
        let horizon = clock.day(containing: station.inputs.now).adding(days: 30)
        let cutoff = clock.nextDailyReset(after: station.inputs.now).addingTimeInterval(-1)
        for delta in [0.0, 0.5, 0] {
            station.inputs.now = cutoff.addingTimeInterval(delta)
            let fresh = PullsContext(PullsContext.Input(station.inputs, horizon: horizon), engine: GachaProbabilityEngine())
            #expect(memo.value(for: station.inputs, horizon: horizon).farming == PullsForecast.Budget(fresh))
        }
    }

    @Test func pullsHistoryMemoInvalidatesAcrossExactSixMonthRetentionBoundary() async throws {
        let station = try await openScene(.pulls)
        let uid = try #require(station.inputs.uid)
        let region = station.inputs.region
        // Both August 28 and August 29 map to February 28 when subtracting six calendar months.
        let baseNow = america(8, 28, 12, 0)
        let sixMonthsAgo = SignalSearchImporter.keptSince(baseNow, on: region)
        let nextID = (station.inputs.archive.pulls.history(of: uid).records.map(\.id.rawValue).max() ?? 0) + 100
        let targetID = PullID(rawValue: nextID)
        station.inputs.archive.pulls.merge([
            PullRecord(id: targetID, channel: .exclusive, itemID: 1091, name: "Miyabi",
                       kind: .agent, rarity: .s, time: sixMonthsAgo.addingTimeInterval(600)),
        ], for: uid)

        let memo = PullsHistoryBoard.Memo()
        let log = PullsLog.Memo()
        let filter = PullsLog.Filter(ranks: [.s])
        for delta in [600.0, 601, 600] {
            station.inputs.now = baseNow.addingTimeInterval(delta)
            let board = memo.value(for: station.inputs, channel: .exclusive)
            let filtered = log.filtered(for: station.inputs, channel: .exclusive, filter: filter)
            #expect(board.sRanks.first { $0.id == targetID }?.firstBeyondHoYo == (delta > 600))
            #expect(filtered.log.board == board)
            #expect(filtered.days == PullsLog(station.inputs, channel: .exclusive).days(matching: filter))
        }
    }
}
