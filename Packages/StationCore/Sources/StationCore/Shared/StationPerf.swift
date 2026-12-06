#if canImport(OSLog)
import OSLog

public enum StationPerf {
    private static let subsystem = "com.kaush.ridustation"

    public static let boardBuild = OSSignposter(subsystem: subsystem, category: "boardBuild")
    public static let headMotion = OSSignposter(subsystem: subsystem, category: "headMotion")
    public static let imageCache = OSSignposter(subsystem: subsystem, category: "imageCache")
    public static let surfaceRender = OSSignposter(subsystem: subsystem, category: "surfaceRender")
}
#endif

public struct FrameBudgetTracker: Sendable {
    public enum Tier: Sendable {
        case green, amber, red
    }

    public struct Metrics: Sendable {
        public let framesPerSecond: Double
        public let hitchMillisecondsPerSecond: Double
        public let maxFrameMilliseconds: Double
        public let tier: Tier
    }

    private struct Frame: Sendable {
        let duration: Duration
        let hitch: Duration
    }

    private let window: Duration
    private var frames: [Frame] = []
    private var firstFrame = 0
    private var trackedDuration: Duration = .zero

    public init(window: Duration = .seconds(1)) {
        precondition(window > .zero)
        self.window = window
    }

    public mutating func record(frameDuration: Duration, targetFrameDuration: Duration) {
        guard frameDuration > .zero, targetFrameDuration > .zero else { return }
        frames.append(Frame(duration: frameDuration, hitch: max(.zero, frameDuration - targetFrameDuration)))
        trackedDuration += frameDuration

        while trackedDuration - frames[firstFrame].duration >= window {
            trackedDuration -= frames[firstFrame].duration
            firstFrame += 1
        }

        if firstFrame >= frames.count - firstFrame {
            frames.removeFirst(firstFrame)
            firstFrame = 0
        }
    }

    public var metrics: Metrics {
        guard trackedDuration > .zero else {
            return Metrics(framesPerSecond: 0, hitchMillisecondsPerSecond: 0, maxFrameMilliseconds: 0, tier: .green)
        }

        let activeFrames = frames[firstFrame...]
        var hitchTime: Duration = .zero
        var maxFrame: Duration = .zero
        for frame in activeFrames {
            hitchTime += frame.hitch
            maxFrame = max(maxFrame, frame.duration)
        }

        let elapsedSeconds = trackedDuration / .seconds(1)
        let hitchRate = (hitchTime / .milliseconds(1)) / elapsedSeconds
        let tier: Tier = if maxFrame >= .microseconds(16_600) || hitchRate >= 5 {
            .red
        } else if hitchRate >= 3 {
            .amber
        } else {
            .green
        }
        return Metrics(
            framesPerSecond: Double(activeFrames.count) / elapsedSeconds,
            hitchMillisecondsPerSecond: hitchRate,
            maxFrameMilliseconds: maxFrame / .milliseconds(1),
            tier: tier
        )
    }
}
