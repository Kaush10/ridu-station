import CoreGraphics
import Foundation
import StationCore
import StationDesignKit
import SwiftUI
import Testing
@testable import StationPublicUI

/// Repeatable release-mode benchmark suite for StationPublicUI 120Hz scroll, filter, drag, and text-rendering hot paths.
/// Run with: `RIDU_BENCH=1 swift test -c release -Xswiftc -DDEBUG --package-path Packages/StationPublicUI --filter PublicUI120HzPerfTests`
@Suite(.serialized)
@MainActor
struct PublicUI120HzPerfTests {
    private static var fullBench: Bool {
        ProcessInfo.processInfo.environment["RIDU_BENCH"] == "1"
    }

    private struct Stats {
        let samplesMs: [Double]
        var p50: Double { sorted[sorted.count / 2] }
        var p95: Double { sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))] }
        var p99: Double { sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.99))] }
        var minVal: Double { sorted.first ?? 0 }
        var maxVal: Double { sorted.last ?? 0 }
        private var sorted: [Double] { samplesMs.sorted() }

        func line(_ name: String, work: String) -> String {
            String(
                format: "BENCH %-34s p50=%7.3f ms  p95=%7.3f ms  p99=%7.3f ms  range=[%7.3f..%7.3f] ms  n=%d  (%@)",
                (name as NSString).utf8String!, p50, p95, p99, minVal, maxVal, samplesMs.count, work
            )
        }
    }

    private func measure(warmup: Int = 2, runs: Int = 11, _ body: () throws -> Int) rethrows -> (Stats, Int) {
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

    @Test func pullsLogFilteringTenThousandPulls() async throws {
        let station = try await openScene(.pulls)
        let uid = try #require(station.inputs.uid)
        let baseDate = station.inputs.now.addingTimeInterval(-180 * 86_400)
        var records: [PullRecord] = []
        records.reserveCapacity(10_000)
        for i in 1...10_000 {
            let isS = (i % 80) == 0
            let isA = !isS && (i % 10) == 0
            let rarity: Rarity = isS ? .s : (isA ? .a : .b)
            let itemID = isS ? (i % 160 == 0 ? 1021 : 1091) : (isA ? 1011 : 12001)
            records.append(PullRecord(
                id: PullID(rawValue: UInt64(100_000 + i)),
                channel: .exclusive,
                itemID: itemID,
                name: isS ? "Miyabi" : (isA ? "Anby" : "W-Engine"),
                kind: .agent,
                rarity: rarity,
                time: baseDate.addingTimeInterval(Double(i) * 60)
            ))
        }
        station.inputs.archive.pulls.merge(records, for: uid)
        let log = PullsLog(station.inputs, channel: .exclusive)
        let defaultFilter = PullsLog.Filter()
        let queryFilter = PullsLog.Filter(query: "Miyabi", ranks: [.s, .a, .b], kind: nil)

        let (defaultStats, defaultCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<50 {
                let days = log.days(matching: defaultFilter)
                acc &+= days.count
            }
            return acc
        }
        #expect(defaultCheck > 0)
        print(defaultStats.line("PullsLog_FilterDefault_10kx50", work: "10k pulls x 50 default filter passes"))

        let (queryStats, queryCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<20 {
                let days = log.days(matching: queryFilter)
                acc &+= days.count
            }
            return acc
        }
        #expect(queryCheck > 0)
        print(queryStats.line("PullsLog_FilterQuery_10kx20", work: "10k pulls x 20 search filter passes"))

        let memo = PullsLog.Memo()
        _ = memo.filtered(for: station.inputs, channel: .exclusive, filter: defaultFilter)
        let (memoStats, memoCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<50 {
                let res = memo.filtered(for: station.inputs, channel: .exclusive, filter: defaultFilter)
                acc &+= res.shown
            }
            return acc
        }
        #expect(memoCheck > 0)
        print(memoStats.line("PullsLog_MemoFilter_10kx50", work: "10k pulls x 50 memoized filter hits"))
    }

    @Test func deckBandComputationAcrossSections() async throws {
        let station = try await openScene(.codex)
        let codex = station.codex
        let query = CodexSearchQuery(category: .wEngines, text: "")
        let deck = CodexDeck.make(
            codex.board, query: query, matches: nil,
            sort: CodexDeck.defaultSort(.wEngines),
            group: CodexDeck.defaultGroup(.wEngines),
            equippedOnly: false, now: station.inputs.now
        )
        let sections = deck.sections
        #expect(!sections.isEmpty)

        let (bandStats, bandCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<200 {
                for section in sections {
                    let bands = DeckBandCards.bands(in: section)
                    acc &+= bands.count
                    for b in bands { acc &+= b.id.utf8.count }
                }
            }
            return acc
        }
        #expect(bandCheck > 0)
        print(bandStats.line("DeckBandCards_WEngines_x200", work: "wEngine sections x 200 passes"))
    }

    @Test func todayLCDTextRenderNilGlowVsLitGlow() throws {
        let labels = (0..<24).map { "LANE \($0)" }
        let unlitRow = HStack(spacing: 4) {
            ForEach(labels, id: \.self) { label in
                TodayLCDText(label, size: 9, weight: .medium, tracking: 0.12, ink: PublicColor.faint)
            }
        }
        let litRow = unlitRow.environment(\.todayLCDGlow, PublicColor.lcdGlow)

        let (unlitStats, unlitCheck) = try measure(warmup: 1, runs: 9) {
            var acc = 0
            for _ in 0..<10 {
                let renderer = ImageRenderer(content: unlitRow)
                renderer.scale = 3
                let img = try #require(renderer.cgImage)
                acc &+= img.width
            }
            return acc
        }
        #expect(unlitCheck > 0)
        print(unlitStats.line("TodayLCDText_24Unlit_x10", work: "24 labels nil glow x 10 renders"))

        let clearGlowRefRow = HStack(spacing: 4) {
            ForEach(labels, id: \.self) { label in
                Text(label)
                    .fixedPublicFont(.lcd(9, .medium))
                    .tracking(9 * 0.12)
                    .foregroundStyle(PublicColor.faint)
                    .publicGlow(.clear, radius: 3)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        let (clearStats, clearCheck) = try measure(warmup: 1, runs: 9) {
            var acc = 0
            for _ in 0..<10 {
                let renderer = ImageRenderer(content: clearGlowRefRow)
                renderer.scale = 3
                let img = try #require(renderer.cgImage)
                acc &+= img.width
            }
            return acc
        }
        #expect(clearCheck > 0)
        print(clearStats.line("TodayLCDText_24ClearRef_x10", work: "24 labels .clear glow ref x 10"))

        let (litStats, litCheck) = try measure(warmup: 1, runs: 9) {
            var acc = 0
            for _ in 0..<10 {
                let renderer = ImageRenderer(content: litRow)
                renderer.scale = 3
                let img = try #require(renderer.cgImage)
                acc &+= img.width
            }
            return acc
        }
        #expect(litCheck > 0)
        print(litStats.line("TodayLCDText_24Lit_x10", work: "24 labels with glow x 10 renders"))
    }

    @Test func eventsTimelineBuildLatency() async throws {
        let station = try await openScene(.events)
        let inputs = station.inputs
        let board = station.eventsBoard
        let format = EventsFormat(region: inputs.region)
        let rawTimeline = try #require(board.timeline)

        let (stats, check) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<100 {
                let tl = EventsTimeline(rawTimeline, now: inputs.now, format: format) { banner in
                    banner.featured.first.flatMap { inputs.catalog.agent(named: $0)?.portrait }
                }
                acc &+= tl.lanes.count &+ tl.ticks.count
            }
            return acc
        }
        #expect(check > 0)
        print(stats.line("EventsTimeline_Build_x100", work: "100 timeline builds"))

        let memo = EventsTimeline.Memo()
        _ = memo.value(for: board, inputs: inputs, format: format)
        let (memoStats, memoCheck) = measure(warmup: 2, runs: 11) {
            var acc = 0
            for _ in 0..<100 {
                if let tl = memo.value(for: board, inputs: inputs, format: format) {
                    acc &+= tl.lanes.count &+ tl.ticks.count
                }
            }
            return acc
        }
        #expect(memoCheck > 0)
        print(memoStats.line("EventsTimeline_MemoHit_x100", work: "100 memoized timeline hits"))
    }

    @Test func deckEdgeFadeValueStaysConstantOutsideRampAcrossScroll() {
        let header: CGFloat = 56
        var changes = 0
        var last: CGFloat = -1
        // Simulate 240 scroll frames sweeping a first band from y=600 down to y=-400.
        for step in 0..<240 {
            let y = 600 - CGFloat(step) * (1000.0 / 240.0)
            let frame = CGRect(x: 0, y: y, width: 393, height: 178)
            let val = DeckHeaderFades.fadeValue(frame: frame, headerHeight: header,
                                                isFirst: true, isLast: false, ledger: false)
            if val != last {
                changes += 1
                last = val
            }
        }
        // Only the 24pt ramp (~6 frames out of 240) + initial sample should change the value!
        #expect(changes <= 10)
    }

    @Test func pullsLogFastFilterMatchesExhaustiveScan() async throws {
        let station = try await openScene(.pulls)
        let log = PullsLog(station.inputs, channel: .exclusive)
        let filters: [PullsLog.Filter] = [
            PullsLog.Filter(query: "", ranks: [.s, .a, .b], kind: nil),
            PullsLog.Filter(query: "", ranks: [.s], kind: nil),
            PullsLog.Filter(query: "mi", ranks: [.s, .a, .b], kind: .agent),
            PullsLog.Filter(query: "nonexistent-xyz", ranks: [.s, .a, .b], kind: nil),
            PullsLog.Filter(query: "", ranks: [], kind: nil),
        ]
        for filter in filters {
            let fast = log.days(matching: filter)
            let q = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
            let reference: [PullsLog.Day] = log.days.compactMap { day in
                let entries = day.entries.filter { entry in
                    filter.ranks.contains(entry.rarity)
                        && (filter.kind == nil || entry.face.kind == filter.kind)
                        && (q.isEmpty || entry.face.name.localizedStandardContains(q))
                }
                return entries.isEmpty ? nil : PullsLog.Day(id: day.id, title: day.title, pulls: day.pulls, entries: entries)
            }
            #expect(fast == reference)
        }
    }

    @Test func unlitTodayLCDTextMatchesClearGlowPixelForPixel() throws {
        let actualRenderer = ImageRenderer(content: TodayLCDText("BATTERY", size: 10, tracking: 0.14, ink: PublicColor.faint))
        actualRenderer.scale = 3
        let refView = Text("BATTERY")
            .fixedPublicFont(.lcd(10, .medium))
            .tracking(10 * 0.14)
            .foregroundStyle(PublicColor.faint)
            .publicGlow(.clear, radius: 3)
            .lineLimit(1)
            .fixedSize()
        let refRenderer = ImageRenderer(content: refView)
        refRenderer.scale = 3
        let actualImg = try #require(actualRenderer.cgImage)
        let refImg = try #require(refRenderer.cgImage)
        #expect(actualImg.width == refImg.width && actualImg.height == refImg.height)
        #expect(try Self.rgbaBytes(actualImg) == Self.rgbaBytes(refImg))
    }

    @Test func eventsLampCachedShadowMatchesLiveBlurVisually() throws {
        let actualRenderer = ImageRenderer(content: EventsLamp().padding(12))
        actualRenderer.scale = 3
        let refView = Circle()
            .fill(PublicColor.up)
            .frame(width: 6, height: 6)
            .background { Circle().fill(Color(rgba: 0x39D3538C)).frame(width: 6, height: 6).blur(radius: 3) }
            .padding(12)
        let refRenderer = ImageRenderer(content: refView)
        refRenderer.scale = 3
        let actualBytes = try Self.rgbaBytes(try #require(actualRenderer.cgImage))
        let refBytes = try Self.rgbaBytes(try #require(refRenderer.cgImage))
        #expect(actualBytes.count == refBytes.count)
        var maxDelta = 0
        for (a, b) in zip(actualBytes, refBytes) {
            maxDelta = max(maxDelta, abs(Int(a) - Int(b)))
        }
        // Both render the same 6pt circle + radius-3 Gaussian halo; tolerate <=2/255 rounding between SwiftUI blur & CG shadow.
        #expect(maxDelta <= 2, "EventsLamp max channel diff was \(maxDelta)")
    }

    private static func rgbaBytes(_ image: CGImage) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try #require(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
                                         bytesPerRow: image.width * 4, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }
}
