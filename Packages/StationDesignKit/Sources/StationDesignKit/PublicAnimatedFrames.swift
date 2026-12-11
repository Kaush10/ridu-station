import CoreGraphics
import Foundation
import ImageIO

public nonisolated struct PublicAnimatedFrames: Sendable {
    private let images: [CGImage]
    private let frameEnds: [TimeInterval]

    public var first: CGImage { images[0] }
    public var isAnimated: Bool { images.count > 1 }

    public init?(bytes: Data, maxPixels: Int, animated: Bool) {
        guard maxPixels > 0, let source = CGImageSourceCreateWithData(bytes as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        let count = animated ? CGImageSourceGetCount(source) : min(1, CGImageSourceGetCount(source))
        let frameLimit = 180
        let strideSize = max(1, (count + frameLimit - 1) / frameLimit)
        var images: [CGImage] = []
        var frameEnds: [TimeInterval] = []
        var duration: TimeInterval = 0
        for index in stride(from: 0, to: count, by: strideSize) {
            guard !Task.isCancelled else { return nil }
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else { continue }
            for offset in index..<min(index + strideSize, count) {
                duration += Self.delay(in: source, at: offset)
            }
            images.append(image)
            frameEnds.append(duration)
        }
        guard !images.isEmpty else { return nil }
        self.images = images
        self.frameEnds = frameEnds
    }

    public func image(at elapsed: TimeInterval) -> CGImage {
        guard let duration = frameEnds.last, duration > 0 else { return first }
        let time = max(0, elapsed).truncatingRemainder(dividingBy: duration)
        return images[frameEnds.firstIndex { $0 > time } ?? 0]
    }

    private static func delay(in source: CGImageSource, at index: Int) -> TimeInterval {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Double]
        let webP = properties?[kCGImagePropertyWebPDictionary] as? [CFString: Double]
        let delay = gif?[kCGImagePropertyGIFUnclampedDelayTime] ?? gif?[kCGImagePropertyGIFDelayTime]
            ?? webP?[kCGImagePropertyWebPUnclampedDelayTime] ?? webP?[kCGImagePropertyWebPDelayTime] ?? 0.1
        return delay.isFinite ? max(delay, 0.02) : 0.1
    }
}
