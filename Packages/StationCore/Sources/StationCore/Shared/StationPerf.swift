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

    static let maxFrames = 4096

    private let window: Duration
    private var frames: [Frame] = []
    private var firstFrame = 0
    private var trackedDuration: Duration = .zero

    public init(window: Duration = .seconds(1)) {
        precondition(window > .zero)
        self.window = window
    }

    var trackedFrameCount: Int { frames.count - firstFrame }

    public mutating func record(frameDuration: Duration, targetFrameDuration: Duration) {
        guard frameDuration > .zero, targetFrameDuration > .zero else { return }
        let frame = Frame(duration: frameDuration, hitch: max(.zero, frameDuration - targetFrameDuration))
        if frameDuration >= window {
            frames.removeAll(keepingCapacity: true)
            frames.append(frame)
            firstFrame = 0
            trackedDuration = frameDuration
            return
        }

        let maxDuration = Duration(secondsComponent: Int64.max, attosecondsComponent: 999_999_999_999_999_999)
        while firstFrame < frames.count, maxDuration - frameDuration < trackedDuration {
            trackedDuration -= frames[firstFrame].duration
            firstFrame += 1
        }

        frames.append(frame)
        trackedDuration += frameDuration

        while firstFrame < frames.count - 1,
              (frames.count - firstFrame > Self.maxFrames || trackedDuration - frames[firstFrame].duration >= window) {
            trackedDuration -= frames[firstFrame].duration
            firstFrame += 1
        }

        if firstFrame >= frames.count - firstFrame {
            frames.removeFirst(firstFrame)
            firstFrame = 0
        }
    }

    public var metrics: Metrics {
        let activeFrames = frames[firstFrame...]
        guard !activeFrames.isEmpty, trackedDuration > .zero else {
            return Metrics(framesPerSecond: 0, hitchMillisecondsPerSecond: 0, maxFrameMilliseconds: 0, tier: .green)
        }

        var hitchTime: Duration = .zero
        var maxFrame: Duration = .zero
        for frame in activeFrames {
            hitchTime += frame.hitch
            maxFrame = max(maxFrame, frame.duration)
        }

        let elapsedSeconds = trackedDuration / .seconds(1)
        guard elapsedSeconds.isFinite, elapsedSeconds > 0 else {
            return Metrics(framesPerSecond: 0, hitchMillisecondsPerSecond: 0, maxFrameMilliseconds: 0, tier: .green)
        }
        let rawHitchRate = (hitchTime / .milliseconds(1)) / elapsedSeconds
        let hitchRate = rawHitchRate.isFinite ? rawHitchRate : 0
        let rawFPS = Double(activeFrames.count) / elapsedSeconds
        let framesPerSecond = rawFPS.isFinite ? rawFPS : 0
        let rawMaxFrameMs = maxFrame / .milliseconds(1)
        let maxFrameMilliseconds = rawMaxFrameMs.isFinite ? rawMaxFrameMs : 0
        let tier: Tier = if maxFrame >= .microseconds(16_600) || hitchRate >= 5 {
            .red
        } else if hitchRate >= 3 {
            .amber
        } else {
            .green
        }
        return Metrics(
            framesPerSecond: framesPerSecond,
            hitchMillisecondsPerSecond: hitchRate,
            maxFrameMilliseconds: maxFrameMilliseconds,
            tier: tier
        )
    }
}
