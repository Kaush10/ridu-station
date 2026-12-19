import CoreGraphics
import Foundation
import ImageIO

/// Decode one frame ahead of the display instead of retaining hundreds of full-size bitmaps.
public nonisolated enum PublicAnimatedFrames {
    @concurrent
    public static func play(bytes: Data, maxPixels: Int, animated: Bool,
                            firstFrameCrop: (@Sendable (CGImage) -> CGRect?)? = nil,
                            display: @MainActor @Sendable (CGImage) -> Void) async {
        guard maxPixels > 0, let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { return }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        let clock = ContinuousClock()
        var deadline = clock.now
        var index = 0
        var measure = firstFrameCrop
        var crop: CGRect?
        while !Task.isCancelled {
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else { return }
            // Measure once, even when playback wraps back to frame zero.
            if let firstFrame = measure {
                crop = firstFrame(image)
                measure = nil
            }
            let frame = crop.flatMap { image.cropping(to: $0) } ?? image
            do {
                try await clock.sleep(until: deadline)
            } catch { return }
            guard !Task.isCancelled else { return }
            await display(frame)
            guard animated, count > 1 else { return }
            let interval = Duration.seconds(delay(in: source, at: index))
            // Keep the source cadence without racing to catch up after a stalled frame.
            deadline += interval
            if deadline <= clock.now { deadline = clock.now + interval }
            index = (index + 1) % count
        }
    }

    internal static let defaultFrameDelay: TimeInterval = 0.1
    internal static let minFrameDelay: TimeInterval = 0.02
    internal static let maxFrameDelay: TimeInterval = 60.0

    internal static func delay(in source: CGImageSource, at index: Int) -> TimeInterval {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let webP = properties?[kCGImagePropertyWebPDictionary] as? [CFString: Any]
        let value = gif?[kCGImagePropertyGIFUnclampedDelayTime] ?? gif?[kCGImagePropertyGIFDelayTime]
            ?? webP?[kCGImagePropertyWebPUnclampedDelayTime] ?? webP?[kCGImagePropertyWebPDelayTime]
        return clampedFrameDelay(value)
    }

    internal static func clampedFrameDelay(_ value: Any?) -> TimeInterval {
        guard !(value is Bool) else { return defaultFrameDelay }
        let parsed: Double?
        if let double = value as? Double {
            parsed = double
        } else if let number = value as? NSNumber {
            parsed = number.doubleValue
        } else {
            parsed = nil
        }
        guard let delay = parsed, delay.isFinite else { return defaultFrameDelay }
        return min(max(delay, minFrameDelay), maxFrameDelay)
    }
}
