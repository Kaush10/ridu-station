import Foundation
import Testing
@testable import StationCore

struct StoreEnkaPerfHardeningTests {
    // MARK: - FrameBudgetTracker Hardening

    @Test func emptyAndNonPositiveFrameInputsStayZeroAndGreen() {
        var tracker = FrameBudgetTracker(window: .seconds(1))
        let initial = tracker.metrics
        #expect(initial.framesPerSecond == 0)
        #expect(initial.hitchMillisecondsPerSecond == 0)
        #expect(initial.maxFrameMilliseconds == 0)
        #expect(initial.tier == .green)

        tracker.record(frameDuration: .zero, targetFrameDuration: .milliseconds(8))
        tracker.record(frameDuration: .milliseconds(-1), targetFrameDuration: .milliseconds(8))
        tracker.record(frameDuration: .milliseconds(8), targetFrameDuration: .zero)
        tracker.record(frameDuration: .milliseconds(8), targetFrameDuration: .milliseconds(-1))

        #expect(tracker.trackedFrameCount == 0)
        #expect(tracker.metrics.framesPerSecond == 0)
        #expect(tracker.metrics.tier == .green)
    }

    @Test func steadyAndHitchingFramesClassifyGreenAmberAndRedTiers() {
        var green = FrameBudgetTracker(window: .seconds(1))
        for _ in 0..<120 {
            green.record(frameDuration: .microseconds(8_333), targetFrameDuration: .microseconds(8_333))
        }
        let greenMetrics = green.metrics
        #expect(greenMetrics.tier == .green)
        #expect(greenMetrics.framesPerSecond > 115 && greenMetrics.framesPerSecond < 125)
        #expect(greenMetrics.hitchMillisecondsPerSecond == 0)

        var amber = FrameBudgetTracker(window: .seconds(1))
        for _ in 0..<119 {
            amber.record(frameDuration: .microseconds(8_333), targetFrameDuration: .microseconds(8_333))
        }
        amber.record(frameDuration: .microseconds(12_000), targetFrameDuration: .microseconds(8_333))
        let amberMetrics = amber.metrics
        #expect(amberMetrics.tier == .amber)
        #expect(amberMetrics.hitchMillisecondsPerSecond >= 3 && amberMetrics.hitchMillisecondsPerSecond < 5)

        var red = FrameBudgetTracker(window: .seconds(1))
        red.record(frameDuration: .milliseconds(20), targetFrameDuration: .microseconds(8_333))
        let redMetrics = red.metrics
        #expect(redMetrics.tier == .red)
        #expect(redMetrics.maxFrameMilliseconds >= 20)
    }

    @Test func pathologicalSubMicrosecondFramesAreBoundedToMaxFramesWithFiniteMetrics() {
        var tracker = FrameBudgetTracker(window: .seconds(1))
        for _ in 0..<(FrameBudgetTracker.maxFrames + 2_500) {
            tracker.record(frameDuration: .nanoseconds(100), targetFrameDuration: .milliseconds(8))
        }

        #expect(tracker.trackedFrameCount == FrameBudgetTracker.maxFrames)
        let metrics = tracker.metrics
        #expect(metrics.framesPerSecond.isFinite && metrics.framesPerSecond > 0)
        #expect(metrics.hitchMillisecondsPerSecond.isFinite && metrics.hitchMillisecondsPerSecond == 0)
        #expect(metrics.maxFrameMilliseconds.isFinite && metrics.maxFrameMilliseconds > 0)
    }

    @Test func extremeTinyAndOversizedFramesNeverTrapOrEmitNonFiniteMetrics() {
        var tiny = FrameBudgetTracker(window: .seconds(1))
        tiny.record(frameDuration: Duration(secondsComponent: 0, attosecondsComponent: 1),
                    targetFrameDuration: Duration(secondsComponent: 0, attosecondsComponent: 1))
        let tinyMetrics = tiny.metrics
        #expect(tinyMetrics.framesPerSecond.isFinite)
        #expect(tinyMetrics.hitchMillisecondsPerSecond.isFinite)
        #expect(tinyMetrics.maxFrameMilliseconds.isFinite)

        var stall = FrameBudgetTracker(window: .milliseconds(500))
        stall.record(frameDuration: .milliseconds(8), targetFrameDuration: .milliseconds(8))
        stall.record(frameDuration: .milliseconds(500), targetFrameDuration: .milliseconds(8))
        #expect(stall.trackedFrameCount == 1)
        let stallMetrics = stall.metrics
        #expect(stallMetrics.framesPerSecond.isFinite && stallMetrics.framesPerSecond > 0)
        #expect(stallMetrics.hitchMillisecondsPerSecond.isFinite && stallMetrics.hitchMillisecondsPerSecond > 0)
        #expect(stallMetrics.maxFrameMilliseconds == 500)
        #expect(stallMetrics.tier == .red)

        var giantWindow = FrameBudgetTracker(window: Duration(secondsComponent: Int64.max, attosecondsComponent: 0))
        let huge = Duration(secondsComponent: Int64.max / 2, attosecondsComponent: 0)
        giantWindow.record(frameDuration: huge, targetFrameDuration: .milliseconds(8))
        giantWindow.record(frameDuration: huge, targetFrameDuration: .milliseconds(8))
        giantWindow.record(frameDuration: huge, targetFrameDuration: .milliseconds(8))
        let giantMetrics = giantWindow.metrics
        #expect(giantMetrics.framesPerSecond.isFinite)
        #expect(giantMetrics.hitchMillisecondsPerSecond.isFinite)
        #expect(giantMetrics.maxFrameMilliseconds.isFinite)
    }

    // MARK: - StoreFiles Quarantine Collision Cap & Extensionless Files

    @Test func quarantineSwitchesToUUIDFallbackPastCollisionCapAndHandlesExtensionlessFiles() throws {
        let folder = TemporaryFolder()
        try StoreFiles.createFolder(folder.url)
        let stamp = Int(StoreFixtures.now.timeIntervalSince1970)
        let cap = StoreFiles.maxQuarantineCollision
        try Data("capped".utf8).write(to: folder.file("state.corrupt-\(stamp)-\(cap)"))
        try Data("ignored".utf8).write(to: folder.file("state.corrupt--5"))

        let source = folder.file("state")
        try Data("new-corrupt".utf8).write(to: source)
        let aside = try StoreFiles.quarantineCorruptFile(source, at: StoreFixtures.now, maxBackups: 2)

        #expect(aside.lastPathComponent.hasPrefix("state.corrupt-\(stamp)-"))
        let suffix = String(aside.lastPathComponent.dropFirst("state.corrupt-\(stamp)-".count))
        #expect(UUID(uuidString: suffix) != nil)
        #expect(folder.bytes(aside.lastPathComponent) == Data("new-corrupt".utf8))
        #expect(folder.bytes("state.corrupt--5") == Data("ignored".utf8))
    }

    // MARK: - PlayActivityMatrix Exact Boundary & EventTime Extreme Offsets

    @Test func playActivityMatrixKeepsExactMaxSpanBoundaryWithoutTruncating() {
        let matrix = PlayActivityMatrix()
        let last = StoreFixtures.day("2026-12-04")
        let exactStart = last.adding(days: -(PlayActivityMatrix.maxSpanDays - 1))
        let exactCells = matrix.cells(of: StoreFixtures.uid, from: exactStart, through: last)
        #expect(exactCells.count == PlayActivityMatrix.maxSpanDays)
        #expect(exactCells.first?.day == exactStart)
        #expect(exactCells.last?.day == last)

        let oneOverStart = exactStart.adding(days: -1)
        let cappedCells = matrix.cells(of: StoreFixtures.uid, from: oneOverStart, through: last)
        #expect(cappedCells.count == PlayActivityMatrix.maxSpanDays)
        #expect(cappedCells.first?.day == exactStart)
        #expect(cappedCells.last?.day == last)
    }

    @Test func wallClockInstantHandlesExtremeUTCOffsetsWithoutIntegerOverflow() throws {
        let wall = try #require(EventTime.WallClock("2026-12-19T12:00:00"))
        #expect(wall.instant(atUTCOffset: Int.max).timeIntervalSince1970.isFinite)
        #expect(wall.instant(atUTCOffset: Int.min).timeIntervalSince1970.isFinite)
    }

    @Test func bundledEnkaTablesLoadWithoutForceUnwrappingResources() {
        #expect(EnkaTables.bundled.agentName(AgentID(1091)) == "Miyabi")
    }
}
