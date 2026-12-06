import Foundation
import Testing
@testable import StationCore

struct FrameBudgetTrackerTests {
    @Test(arguments: [90, 120])
    func steadyRefreshMeetsBudget(fps: Int) {
        var tracker = FrameBudgetTracker()
        let frame = Duration.seconds(1) / fps
        for _ in 0..<fps {
            tracker.record(frameDuration: frame, targetFrameDuration: frame)
        }

        let metrics = tracker.metrics
        #expect(abs(metrics.framesPerSecond - Double(fps)) < 0.000_001)
        #expect(metrics.hitchMillisecondsPerSecond == 0)
        #expect(abs(metrics.maxFrameMilliseconds - 1_000 / Double(fps)) < 0.000_001)
        #expect(metrics.tier == .green)
    }

    @Test(arguments: [
        (2, FrameBudgetTracker.Tier.green), (3, .amber), (4, .amber), (5, .red),
    ])
    func hitchRatioStrictTierBoundaries(extraMilliseconds: Int, tier: FrameBudgetTracker.Tier) {
        var tracker = FrameBudgetTracker()
        let budget = Duration.milliseconds(10)
        for _ in 0..<98 {
            tracker.record(frameDuration: budget, targetFrameDuration: budget)
        }
        tracker.record(frameDuration: .milliseconds(10 + extraMilliseconds), targetFrameDuration: budget)
        tracker.record(frameDuration: .milliseconds(10 - extraMilliseconds), targetFrameDuration: budget)

        let metrics = tracker.metrics
        #expect(metrics.framesPerSecond == 100)
        #expect(metrics.hitchMillisecondsPerSecond == Double(extraMilliseconds))
        #expect(metrics.maxFrameMilliseconds == Double(10 + extraMilliseconds))
        #expect(metrics.tier == tier)
    }

    @Test func frameAtSixteenPointSixMillisecondsIsRedWithoutHitchTime() {
        var tracker = FrameBudgetTracker()
        tracker.record(frameDuration: .microseconds(16_599), targetFrameDuration: .milliseconds(17))
        #expect(tracker.metrics.tier == .green)
        tracker.record(frameDuration: .microseconds(16_600), targetFrameDuration: .milliseconds(17))
        #expect(tracker.metrics.maxFrameMilliseconds == 16.6)
        #expect(tracker.metrics.hitchMillisecondsPerSecond == 0)
        #expect(tracker.metrics.tier == .red)
    }

    @Test func windowCountsOverlappingFramesAndEvictsByEndTime() {
        var tracker = FrameBudgetTracker(window: .milliseconds(30))
        let budget = Duration.milliseconds(10)
        tracker.record(frameDuration: .milliseconds(16), targetFrameDuration: budget)
        for _ in 0..<2 {
            tracker.record(frameDuration: budget, targetFrameDuration: budget)
        }
        #expect(tracker.metrics.maxFrameMilliseconds == 16)
        #expect(abs(tracker.metrics.hitchMillisecondsPerSecond - 166.666_667) < 0.000_001)

        tracker.record(frameDuration: budget, targetFrameDuration: budget)
        #expect(tracker.metrics.maxFrameMilliseconds == 10)
        #expect(tracker.metrics.framesPerSecond == 100)
        #expect(tracker.metrics.hitchMillisecondsPerSecond == 0)
        #expect(tracker.metrics.tier == .green)

        for _ in 0..<20 {
            tracker.record(frameDuration: budget, targetFrameDuration: budget)
        }
        #expect(tracker.metrics.framesPerSecond == 100)
        #expect(tracker.metrics.maxFrameMilliseconds == 10)
    }

    @Test func emptyWindowAndInvalidSamplesStayAtZero() {
        var tracker = FrameBudgetTracker()
        tracker.record(frameDuration: .zero, targetFrameDuration: .milliseconds(8))
        tracker.record(frameDuration: .milliseconds(-1), targetFrameDuration: .milliseconds(8))
        tracker.record(frameDuration: .milliseconds(8), targetFrameDuration: .zero)
        #expect(tracker.metrics.framesPerSecond == 0)
        #expect(tracker.metrics.hitchMillisecondsPerSecond == 0)
        #expect(tracker.metrics.maxFrameMilliseconds == 0)
        #expect(tracker.metrics.tier == .green)
    }
}

struct StationLiveMemoTests {
    @Test func equalKeysReuseTheLastValue() {
        var memo = StationLiveMemo<[Int], String>()
        #expect(memo.buildCount == 0)
        #expect(memo.value(for: [1, 2]) { "first" } == "first")
        for _ in 0..<20 {
            #expect(memo.value(for: [1, 2]) { "unexpected rebuild" } == "first")
        }
        #expect(memo.buildCount == 1)
        #expect(memo.value(for: [2, 1]) { "second" } == "second")
        #expect(memo.buildCount == 2)
        #expect(memo.value(for: [1, 2]) { "third" } == "third")
        #expect(memo.buildCount == 3)
    }

    @Test func optionalValuesAreCachedAndAFailedBuildKeepsTheLastValue() {
        enum BuildError: Error { case failed }
        var memo = StationLiveMemo<Int, String?>()
        #expect(memo.value(for: 1) { nil } == nil)
        #expect(throws: BuildError.failed) {
            try memo.value(for: 2) { throw BuildError.failed }
        }
        #expect(memo.value(for: 1) { "unexpected rebuild" } == nil)
        #expect(memo.buildCount == 1)
    }
}

struct CachedFormattersTests {
    let en = Locale(identifier: "en_US_POSIX")
    let fr = Locale(identifier: "fr_FR")
    let utc = TimeZone(secondsFromGMT: 0)!

    @Test func dateFormattersReuseKeysAndSeparateFormatsLocalesAndTimeZones() {
        let cache = CachedFormatters()
        let epoch = Date(timeIntervalSince1970: 0)
        let west = TimeZone(secondsFromGMT: -8 * 3_600)!
        for _ in 0..<3 {
            #expect(cache.date(epoch, format: "yyyy-MM-dd HH:mm", locale: en, timeZone: utc) == "1970-01-01 00:00")
            #expect(cache.date(epoch, format: "yyyy-MM-dd HH:mm", locale: en, timeZone: west) == "1969-12-31 16:00")
        }
        #expect(cache.date(epoch, format: "MMMM", locale: en, timeZone: utc) == "January")
        #expect(cache.date(epoch, format: "MMMM", locale: fr, timeZone: utc) == "janvier")
        #expect(cache.cacheCounts.dates == 4)
        #expect(cache.cacheCounts.numbers == 0)
    }

    @Test func numberFormattersReuseKeysAndSeparateStylesAndLocales() {
        let cache = CachedFormatters()
        let number = NSNumber(value: 0.5)
        for _ in 0..<3 {
            #expect(cache.number(number, style: .decimal, locale: en) == "0.5")
            #expect(cache.number(number, style: .decimal, locale: fr) == "0,5")
            #expect(cache.number(number, style: .percent, locale: en) == "50%")
        }
        #expect(cache.cacheCounts.dates == 0)
        #expect(cache.cacheCounts.numbers == 3)
    }

    @Test func concurrentCallsReuseAFormatterForEachKey() async {
        let cache = CachedFormatters()
        let results = await withTaskGroup(of: String?.self, returning: [String?].self) { group in
            for _ in 0..<32 {
                group.addTask {
                    cache.number(NSNumber(value: 12.5), style: .decimal, locale: en)
                }
            }
            var strings: [String?] = []
            for await result in group { strings.append(result) }
            return strings
        }
        #expect(results == Array(repeating: "12.5", count: 32))
        #expect(cache.cacheCounts.numbers == 1)
    }
}
