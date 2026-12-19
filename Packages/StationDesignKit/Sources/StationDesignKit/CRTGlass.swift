import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import SwiftUI
import Synchronization
#if canImport(UIKit)
import UIKit
#endif

nonisolated public enum CRTDepth: Hashable, Sendable {
    case strip, tile, card, hero
    case deck

    var sheen: UInt32 { self == .hero || self == .deck ? 0xFFFFFF1F : 0xFFFFFF24 }
    var sheenEnd: CGFloat { self == .hero ? 0.30 : 0.32 }

    var shadows: [PublicShadow] {
        switch self {
        case .strip: [.inset(0, 0, 10, 0, 0x00000080), .inset(0, 0, 0, 1, 0x00000099), .inset(0, 1, 0, 0, 0xFFFFFF1F)]
        case .tile: [.inset(0, 0, 18, 0, 0x00000080), .inset(0, 0, 0, 1, 0x00000099), .inset(0, 1, 0, 0, 0xFFFFFF1F)]
        case .card: [.inset(0, 0, 24, 0, 0x00000080), .inset(0, 0, 0, 1, 0x00000099), .inset(0, 1, 0, 0, 0xFFFFFF1F)]
        case .hero: [.inset(0, 0, 40, 0, 0x000000A6), .inset(0, 2, 6, 0, 0x000000CC), .inset(0, 1, 0, 0, 0xFFFFFF1F)]
        case .deck: [.inset(0, 0, 36, 0, 0x000000B3), .inset(0, 0, 0, 1, 0x00000099), .inset(0, 1, 0, 0, 0xFFFFFF1F)]
        }
    }
}

public struct CRTGlass: View, Equatable {
    private let radius: CGFloat
    private let depth: CRTDepth

    public init(radius: CGFloat, depth: CRTDepth = .tile) {
        self.radius = radius
        self.depth = depth
    }

    var surface: PublicSurface {
        PublicSurface(
            shape: .rounded(radius),
            paints: [
                .stripes(angle: 180, color: Color(rgba: 0x0000002E), from: 0, to: 1, period: 3),
                .linear(angle: 160, stops: [.init(color: Color(rgba: depth.sheen), location: 0),
                                            .init(color: .clear, location: depth.sheenEnd)])
            ],
            shadows: depth.shadows
        )
    }

    public var body: some View {
        // Fixed card screens share a raster. Morphing screens draw at their current extent.
        if depth == .card {
            surface
        } else {
            surface.canvas.allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

public extension View {
    func crtGlass(radius: CGFloat, depth: CRTDepth = .tile) -> some View {
        overlay {
            let glass = CRTGlass(radius: radius, depth: depth)
            if depth == .strip { glass.surface.equatable() } else { glass.equatable() }
        }
    }
}

public struct CRTArt: View {
    private let url: URL?
    private let focus: UnitPoint
    private let radius: CGFloat
    private let depth: CRTDepth

    public init(_ url: URL?, focus: UnitPoint = .center, radius: CGFloat, depth: CRTDepth = .tile) {
        self.url = url
        self.focus = focus
        self.radius = radius
        self.depth = depth
    }

    public var body: some View {
        PublicRemoteImage(url, focus: focus)
            .clipShape(.rect(cornerRadius: radius))
            .crtGlass(radius: radius, depth: depth)
            .background(PublicColor.artGround, in: .rect(cornerRadius: radius))
    }
}

/// Something on screen covers the app while it launches (the launch hatch). Views that would animate their arrival
/// land at rest instead, so the screen under the cover is already still when it is revealed.
public extension EnvironmentValues {
    @Entry var publicLaunchCovered = false
}

/// How many remote images in a subtree are still loading. A failed load is not pending: its placeholder is final.
public struct PublicRemoteImagePending: PreferenceKey {
    public static let defaultValue = 0
    public static func reduce(value: inout Int, nextValue: () -> Int) { value += nextValue() }
}

public struct PublicRemoteImage<Placeholder: View>: View {
    private struct LoadKey: Equatable {
        let url: URL?
        let pixelSize: Int
    }

    let url: URL?
    let focus: UnitPoint
    let fit: Bool
    private let placeholder: Placeholder
    @Environment(\.displayScale) private var displayScale
    @Environment(\.publicLaunchCovered) private var launchCovered
    @State private var pixelSize = 0
    @State private var loaded: (url: URL, image: CGImage)?
    @State private var failed: URL?

    public init(_ url: URL?, focus: UnitPoint = .center, fit: Bool = false,
                @ViewBuilder placeholder: () -> Placeholder) {
        self.url = url
        self.focus = focus
        self.fit = fit
        self.placeholder = placeholder()
    }

    public var body: some View {
        GeometryReader { box in
            let measured = box.size.width > 0 && box.size.height > 0
                ? PublicImageCache.bucketedPixelSize(box.size, scale: displayScale)
                : 0
            let targetPixels = max(pixelSize, measured)
            let cached = url.flatMap {
                targetPixels > 0 ? PublicImageCache.shared.cachedImage(for: $0, maxPixelSize: targetPixels) : nil
            }
            let currentImage: CGImage? = cached ?? (loaded?.url == url ? loaded?.image : nil)
            if let currentImage {
                let image = Image(decorative: currentImage, scale: displayScale)
                Group {
                    if fit {
                        image.resizable().scaledToFit()
                            .frame(width: box.size.width, height: box.size.height)
                    } else {
                        image.resizable().scaledToFill()
                            .frame(width: box.size.width, height: box.size.height,
                                   alignment: Alignment(horizontal: focus.horizontalAlignment,
                                                        vertical: focus.verticalAlignment))
                    }
                }
                .transition(PublicReveal())
            } else if isPending && Placeholder.self == EmptyView.self {
                PublicArtworkSkeleton().transition(.identity)
            } else {
                placeholder
                    .frame(width: box.size.width, height: box.size.height)
                    .transition(.identity)
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            guard size.width > 0, size.height > 0 else { return }
            let next = PublicImageCache.bucketedPixelSize(size, scale: displayScale)
            if next > pixelSize { pixelSize = next }
        }
        .task(id: LoadKey(url: url, pixelSize: pixelSize)) {
            guard let url else {
                loaded = nil
                return
            }
            guard pixelSize > 0 else { return }
            if let cached = PublicImageCache.shared.cachedImage(for: url, maxPixelSize: pixelSize) {
                if loaded?.url != url || loaded?.image !== cached {
                    loaded = (url, cached)
                }
                return
            }
            if loaded?.url != url { loaded = nil }
            let fetched = await PublicImageCache.shared.image(for: url, maxPixelSize: pixelSize)
            guard !Task.isCancelled else { return }
            guard let fetched else {
                failed = url
                return
            }
            // Under the launch cover the art lands drawn; the unfold is for art arriving in view.
            withAnimation(launchCovered ? nil : PublicMotion.unfold) {
                loaded = (url, fetched)
            }
        }
        .clipped()
        .accessibilityHidden(true)
        .preference(key: PublicRemoteImagePending.self, value: isPending ? 1 : 0)
    }

    private var isPending: Bool {
        guard let url else { return false }
        return loaded?.url != url && failed != url
    }
}

public extension PublicRemoteImage where Placeholder == EmptyView {
    init(_ url: URL?, focus: UnitPoint = .center, fit: Bool = false) {
        self.init(url, focus: focus, fit: fit) { EmptyView() }
    }
}

public actor PublicImageCache {
    public static let shared = PublicImageCache()
    public static let defaultDirectory = URL.cachesDirectory.appending(path: "StationDesignKit/Images",
                                                                      directoryHint: .isDirectory)

    public static let defaultMaxMemoryEntries = 128
    public static let defaultMaxMemoryBytes = 32 * 1024 * 1024
    public static let defaultMaxDiskBytes = 128 * 1024 * 1024
    public static let defaultMaxDownloadBytes = 16 * 1024 * 1024
    public static let defaultMaxConcurrentDownloads = 6
    public static let defaultMaxRetryAttempts = 2
    public static let defaultRetryBaseDelay: TimeInterval = 0.15
    public static let defaultNegativeCacheTTL: TimeInterval = 60
    public static let defaultDiskPruneWriteInterval = 16
    public static let defaultDiskPruneTimeInterval: TimeInterval = 30
    private static let maxNegativeCacheEntries = 512
    private static let maxRetryDelaySeconds: TimeInterval = 2.0
    private static let requestTimeoutSeconds: TimeInterval = 20

    private struct MemoryKey: Hashable, Sendable {
        let url: URL
        let maxPixelSize: Int
        var framing = ""
    }

    private struct MemoryEntry {
        let image: CGImage
        let cost: Int
        var lastUse: UInt64
    }

    nonisolated private struct DiskItem: Sendable {
        let url: URL
        let size: Int
        let modifiedAt: Date
    }

    private enum FetchAttemptResult: Sendable {
        case success(Data)
        case retryable(retryAfter: TimeInterval?)
        case permanentFailure
        case nonRetryableNetworkError
    }

    private enum DownloadOutcome: Sendable {
        case data(Data)
        case cacheableFailure
        case transientFailure
    }

    private actor ConcurrencyLimiter {
        private let limit: Int
        private var active = 0
        private var waiters: [(id: UInt64, continuation: CheckedContinuation<Bool, Never>)] = []
        private var nextID: UInt64 = 0

        init(limit: Int) {
            self.limit = max(1, limit)
        }

        func acquire() async -> Bool {
            if Task.isCancelled { return false }
            if active < limit {
                active += 1
                return true
            }
            let id = nextID
            nextID &+= 1
            return await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    if Task.isCancelled {
                        continuation.resume(returning: false)
                    } else if active < limit {
                        active += 1
                        continuation.resume(returning: true)
                    } else {
                        waiters.append((id: id, continuation: continuation))
                    }
                }
            } onCancel: {
                Task { await self.cancelWaiter(id: id) }
            }
        }

        private func cancelWaiter(id: UInt64) {
            guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
            let waiter = waiters.remove(at: index)
            waiter.continuation.resume(returning: false)
        }

        func release() {
            if !waiters.isEmpty {
                let next = waiters.removeFirst()
                next.continuation.resume(returning: true)
                return
            }
            active = max(0, active - 1)
        }
    }

    nonisolated private final class MemoryWarningObserver: Sendable {
        private struct Registration {
            var center: NotificationCenter?
            var token: (any NSObjectProtocol)?
        }

        private let registration = Mutex(Registration())

        func observe(center: NotificationCenter, name: Notification.Name, onWarning: @escaping @Sendable () -> Void) {
            registration.withLock { current in
                let previousCenter = current.center
                let previousToken = current.token
                current.center = center
                current.token = center.addObserver(forName: name, object: nil, queue: nil) { _ in
                    onWarning()
                }
                if let previousCenter, let previousToken {
                    previousCenter.removeObserver(previousToken)
                }
            }
        }

        deinit {
            registration.withLock { current in
                if let currentCenter = current.center, let currentToken = current.token {
                    currentCenter.removeObserver(currentToken)
                }
                current.center = nil
                current.token = nil
            }
        }
    }

    nonisolated private final class FastMemoryCache: @unchecked Sendable {
        private let storage = NSCache<NSString, CGImage>()

        init(countLimit: Int, totalCostLimit: Int) {
            storage.countLimit = countLimit
            storage.totalCostLimit = totalCostLimit
        }

        func image(forKey key: String) -> CGImage? {
            storage.object(forKey: key as NSString)
        }

        func setImage(_ image: CGImage, forKey key: String, cost: Int) {
            storage.setObject(image, forKey: key as NSString, cost: cost)
        }

        func removeImage(forKey key: String) {
            storage.removeObject(forKey: key as NSString)
        }

        func removeAll() {
            storage.removeAllObjects()
        }
    }

    private let directory: URL
    private let session: URLSession
    private let maxMemoryEntries: Int
    private let maxMemoryBytes: Int
    private let maxDiskBytes: Int
    private let maxDownloadBytes: Int
    private let maxRetryAttempts: Int
    private let retryBaseDelay: TimeInterval
    private let negativeCacheTTL: TimeInterval
    private let now: @Sendable () -> Date
    private let downloadLimiter: ConcurrencyLimiter
    nonisolated private let fastCache: FastMemoryCache
    nonisolated private let memoryWarningObserver = MemoryWarningObserver()
    private var memory: [MemoryKey: MemoryEntry] = [:]
    private var memoryClock: UInt64 = 0
    private var memoryBytes = 0
    private var inFlight: [MemoryKey: Task<CGImage?, Never>] = [:]
    private var inFlightDownloads: [URL: Task<DownloadOutcome, Never>] = [:]
    private var negativeCache: [URL: Date] = [:]
    private var diskWritesSincePrune = 0
    private var diskBytesSincePrune = 0
    private var lastDiskPruneAt: Date?

    #if canImport(UIKit)
    private static let defaultMemoryWarningNotification: Notification.Name? = UIApplication.didReceiveMemoryWarningNotification
    #else
    private static let defaultMemoryWarningNotification: Notification.Name? = nil
    #endif

    public init(
        directory: URL = PublicImageCache.defaultDirectory,
        session: URLSession = .shared,
        maxMemoryEntries: Int = PublicImageCache.defaultMaxMemoryEntries,
        maxMemoryBytes: Int = PublicImageCache.defaultMaxMemoryBytes,
        maxDiskBytes: Int = PublicImageCache.defaultMaxDiskBytes,
        maxDownloadBytes: Int = PublicImageCache.defaultMaxDownloadBytes,
        maxConcurrentDownloads: Int = PublicImageCache.defaultMaxConcurrentDownloads,
        maxRetryAttempts: Int = PublicImageCache.defaultMaxRetryAttempts,
        retryBaseDelay: TimeInterval = PublicImageCache.defaultRetryBaseDelay,
        negativeCacheTTL: TimeInterval = PublicImageCache.defaultNegativeCacheTTL,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        let entryLimit = max(1, maxMemoryEntries)
        let byteLimit = max(1, maxMemoryBytes)
        let fast = FastMemoryCache(countLimit: entryLimit, totalCostLimit: byteLimit)
        self.directory = directory
        self.session = session
        self.maxMemoryEntries = entryLimit
        self.maxMemoryBytes = byteLimit
        self.maxDiskBytes = max(0, maxDiskBytes)
        self.maxDownloadBytes = max(1, maxDownloadBytes)
        self.maxRetryAttempts = max(0, maxRetryAttempts)
        self.retryBaseDelay = retryBaseDelay.isFinite ? max(0, retryBaseDelay) : 0
        self.negativeCacheTTL = negativeCacheTTL.isFinite ? max(0, negativeCacheTTL) : 0
        self.now = now
        self.downloadLimiter = ConcurrencyLimiter(limit: max(1, maxConcurrentDownloads))
        self.fastCache = fast
        if let warningName = Self.defaultMemoryWarningNotification {
            memoryWarningObserver.observe(center: .default, name: warningName) { [weak self] in
                fast.removeAll()
                Task { [weak self] in
                    await self?.clearMemory()
                }
            }
        }
    }

    internal func installMemoryWarningObserver(center: NotificationCenter, name: Notification.Name) {
        let fast = fastCache
        memoryWarningObserver.observe(center: center, name: name) { [weak self] in
            fast.removeAll()
            Task { [weak self] in
                await self?.clearMemory()
            }
        }
    }

    nonisolated public static func bucketedPixelSize(_ points: CGSize, scale: CGFloat) -> Int {
        let edge = max(points.width, points.height) * max(scale, 1)
        let raw = Int(edge.rounded(.up))
        let bucket = ((max(raw, 64) + 63) / 64) * 64
        return min(1536, max(64, bucket))
    }

    nonisolated public static func isValidImagePayload(
        _ data: Data,
        maxBytes: Int = PublicImageCache.defaultMaxDownloadBytes
    ) -> Bool {
        guard !data.isEmpty, data.count <= max(1, maxBytes) else { return false }
        if looksLikeMarkupOrJSON(data) { return false }
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary),
              CGImageSourceGetType(source) != nil,
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options as CFDictionary) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0
        else { return false }
        return true
    }

    nonisolated private static func looksLikeMarkupOrJSON(_ data: Data) -> Bool {
        var index = data.startIndex
        let limit = data.index(data.startIndex, offsetBy: min(data.count, 64))
        while index < limit {
            let byte = data[index]
            if byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D {
                index = data.index(after: index)
            } else {
                break
            }
        }
        guard index < limit else { return true }
        let sampleEnd = data.index(index, offsetBy: min(data.distance(from: index, to: data.endIndex), 16))
        let sample = String(decoding: data[index..<sampleEnd], as: UTF8.self).lowercased()
        return sample.hasPrefix("<!")
            || sample.hasPrefix("<html")
            || sample.hasPrefix("<head")
            || sample.hasPrefix("<body")
            || sample.hasPrefix("<?xml")
            || sample.hasPrefix("<svg")
            || sample.hasPrefix("{")
            || sample.hasPrefix("[")
    }

    nonisolated private static func isAcceptableMIME(_ mimeType: String?) -> Bool {
        guard let raw = mimeType?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty else {
            return true
        }
        let essence = raw.split(separator: ";", maxSplits: 1).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? raw
        if essence == "image/svg+xml" { return false }
        if essence.hasPrefix("image/") { return true }
        return essence == "application/octet-stream" || essence == "binary/octet-stream"
    }

    nonisolated public static func downsample(_ data: Data, maxPixelSize: Int) -> CGImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        return thumbnail(from: source, maxPixelSize: maxPixelSize)
    }

    nonisolated public static func downsample(at url: URL, maxPixelSize: Int) -> CGImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
            return nil
        }
        return thumbnail(from: source, maxPixelSize: maxPixelSize)
    }

    nonisolated public static func downsample(_ image: CGImage, maxPixelSize: Int) -> CGImage? {
        let limit = max(1, maxPixelSize)
        let longest = max(image.width, image.height)
        guard longest > limit else { return image }
        let scale = CGFloat(limit) / CGFloat(longest)
        let width = max(1, Int((CGFloat(image.width) * scale).rounded()))
        let height = max(1, Int((CGFloat(image.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    nonisolated private static func thumbnail(from source: CGImageSource, maxPixelSize: Int) -> CGImage? {
        let limit = max(1, maxPixelSize)
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: limit,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary)
    }

    nonisolated public static func pngData(from image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    nonisolated public func cachedImage(for url: URL, maxPixelSize: Int) -> CGImage? {
        let limit = max(1, maxPixelSize)
        return fastCache.image(forKey: Self.fastKey(MemoryKey(url: url, maxPixelSize: limit)))
    }

    nonisolated public func cachedFramedImage(for url: URL, canvas: PublicPixelSize, framing: String,
                                              fade: PublicEdgeFade? = nil) -> CGImage? {
        fastCache.image(forKey: Self.fastKey(MemoryKey(url: url, maxPixelSize: canvas.longEdge,
                                                       framing: canvas.key(framing, fade: fade))))
    }

    public func clearMemory() {
        memory.removeAll()
        memoryBytes = 0
        fastCache.removeAll()
    }

    public func image(for url: URL, maxPixelSize: Int) async -> CGImage? {
        let limit = max(1, maxPixelSize)
        return await image(for: MemoryKey(url: url, maxPixelSize: limit)) { bytes in
            await Self.decode(bytes, maxPixelSize: limit)
        }
    }

    /// Draws the source into a bitmap of `canvas` pixels at the rect `place` returns for the source's pixel size.
    /// A zoomed crop then holds a texture the size of its frame, not the decoded source.
    /// `framing` names the placement rule, so two rules at one canvas size cache apart.
    /// `fade` multiplies the crop's alpha over the visible art, the placed rect cut to the canvas, as it is drawn.
    public func framedImage(for url: URL, canvas: PublicPixelSize, framing: String, fade: PublicEdgeFade? = nil,
                            place: @escaping @Sendable (CGSize) -> CGRect?) async -> CGImage? {
        await image(for: MemoryKey(url: url, maxPixelSize: canvas.longEdge,
                                   framing: canvas.key(framing, fade: fade))) { bytes in
            await Self.frame(bytes, canvas: canvas, fade: fade, place: place)
        }
    }

    private func image(for key: MemoryKey, render: @escaping @Sendable (Data) async -> CGImage?) async -> CGImage? {
        if let cached = memory[key] {
            touchMemoryKey(key)
            fastCache.setImage(cached.image, forKey: Self.fastKey(key), cost: cached.cost)
            return cached.image
        }
        if let running = inFlight[key] {
            return await running.value
        }
        let task = Task<CGImage?, Never> {
            await self.loadAndStore(key: key, render: render)
        }
        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        return result
    }

    private func loadAndStore(key: MemoryKey, render: @Sendable (Data) async -> CGImage?) async -> CGImage? {
        if lastDiskPruneAt == nil { await pruneDisk(at: now(), keeping: nil) }
        let fileURL = diskURL(for: key.url)
        if let cached = await Self.readDiskFileAsync(at: fileURL, timestamp: now()) {
            if let image = await render(cached) {
                guard !Task.isCancelled else { return nil }
                storeInMemory(image, for: key)
                return image
            }
            await Self.removeIfUnchangedAsync(at: fileURL, matching: cached)
        }
        guard !Task.isCancelled else { return nil }
        let outcome = await fetchRemoteCoalesced(url: key.url)
        guard case .data(let bytes) = outcome, !Task.isCancelled else { return nil }
        guard let decoded = await render(bytes), !Task.isCancelled else {
            recordNegativeCache(for: key.url)
            return nil
        }
        await writeDisk(bytes, to: fileURL)
        storeInMemory(decoded, for: key)
        return decoded
    }

    @concurrent private static func decode(_ bytes: Data, maxPixelSize: Int) async -> CGImage? {
        Self.downsample(bytes, maxPixelSize: maxPixelSize)
    }

    @concurrent private static func validateImagePayloadAsync(_ bytes: Data, maxBytes: Int) async -> Bool {
        Self.isValidImagePayload(bytes, maxBytes: maxBytes)
    }

    @concurrent private static func frame(_ bytes: Data, canvas: PublicPixelSize, fade: PublicEdgeFade?,
                                          place: @Sendable (CGSize) -> CGRect?) async -> CGImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(bytes as CFData, options),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              let rect = place(CGSize(width: width, height: height))
        else { return nil }
        let limit = max(1, min(max(width, height), Int(max(rect.width, rect.height).rounded(.up))))
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: limit,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary),
              let context = CGContext(data: nil, width: canvas.width, height: canvas.height, bitsPerComponent: 8,
                                      bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        if let fade {
            guard let mask = fade.clipMask(width: canvas.width, height: canvas.height, visible: rect) else { return nil }
            context.clip(to: CGRect(x: 0, y: 0, width: canvas.width, height: canvas.height), mask: mask)
        }
        context.draw(image, in: CGRect(x: rect.minX, y: CGFloat(canvas.height) - rect.maxY,
                                       width: rect.width, height: rect.height))
        return context.makeImage()
    }

    private func fetchRemoteCoalesced(url: URL) async -> DownloadOutcome {
        if let expiresAt = negativeCache[url] {
            if now() < expiresAt {
                return .cacheableFailure
            }
            negativeCache.removeValue(forKey: url)
        }
        if let running = inFlightDownloads[url] {
            return await running.value
        }
        let session = self.session
        let limiter = self.downloadLimiter
        let maxBytes = self.maxDownloadBytes
        let maxRetries = self.maxRetryAttempts
        let baseDelay = self.retryBaseDelay
        let clock = self.now
        let task = Task<DownloadOutcome, Never> {
            await Self.performDownloadWithRetry(
                url: url,
                session: session,
                limiter: limiter,
                maxDownloadBytes: maxBytes,
                maxRetryAttempts: maxRetries,
                retryBaseDelay: baseDelay,
                now: clock
            )
        }
        inFlightDownloads[url] = task
        let outcome = await task.value
        inFlightDownloads[url] = nil
        if case .cacheableFailure = outcome {
            recordNegativeCache(for: url)
        }
        return outcome
    }

    private func recordNegativeCache(for url: URL) {
        guard negativeCacheTTL > 0 else { return }
        let timestamp = now()
        if negativeCache.count >= Self.maxNegativeCacheEntries {
            negativeCache = negativeCache.filter { $0.value > timestamp }
            if negativeCache.count >= Self.maxNegativeCacheEntries,
               let oldest = negativeCache.min(by: { $0.value < $1.value })?.key {
                negativeCache.removeValue(forKey: oldest)
            }
        }
        negativeCache[url] = timestamp.addingTimeInterval(negativeCacheTTL)
    }

    nonisolated private static let retryAfterFormatters: Mutex<[DateFormatter]> = {
        let posix = Locale(identifier: "en_US_POSIX")
        let gmt = TimeZone(secondsFromGMT: 0) ?? .gmt
        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "EEEE, dd-MMM-yy HH:mm:ss zzz",
            "EEE MMM d HH:mm:ss yyyy",
            "EEE MMM  d HH:mm:ss yyyy",
        ]
        return Mutex(formats.map { format in
            let formatter = DateFormatter()
            formatter.locale = posix
            formatter.timeZone = gmt
            formatter.dateFormat = format
            return formatter
        })
    }()

    nonisolated internal static func parseRetryAfter(_ headerValue: String?, now: Date = Date()) -> TimeInterval? {
        guard let raw = headerValue?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let seconds = Double(raw), seconds.isFinite {
            guard seconds >= 0 else { return nil }
            return seconds
        }
        let parsedDate: Date? = retryAfterFormatters.withLock { cached in
            for formatter in cached {
                if let date = formatter.date(from: raw) {
                    return date
                }
            }
            return nil
        }
        guard let parsedDate else { return nil }
        return max(0, parsedDate.timeIntervalSince(now))
    }

    @concurrent private static func performDownloadWithRetry(
        url: URL,
        session: URLSession,
        limiter: ConcurrencyLimiter,
        maxDownloadBytes: Int,
        maxRetryAttempts: Int,
        retryBaseDelay: TimeInterval,
        now: @Sendable () -> Date
    ) async -> DownloadOutcome {
        for attempt in 0...maxRetryAttempts {
            guard !Task.isCancelled else { return .transientFailure }
            guard await limiter.acquire() else { return .transientFailure }
            let result = await Self.fetchSingleAttempt(url: url, session: session,
                                                       maxDownloadBytes: maxDownloadBytes, now: now)
            await limiter.release()
            switch result {
            case .success(let data):
                guard await Self.validateImagePayloadAsync(data, maxBytes: maxDownloadBytes) else {
                    return .cacheableFailure
                }
                return .data(data)
            case .permanentFailure:
                return .cacheableFailure
            case .nonRetryableNetworkError:
                return .transientFailure
            case .retryable(let retryAfter):
                if attempt == maxRetryAttempts {
                    return .transientFailure
                }
                let backoff = retryBaseDelay * Double(1 << min(attempt, 4))
                let delay = min(max(backoff, retryAfter ?? 0), Self.maxRetryDelaySeconds)
                if delay > 0 {
                    try? await Task.sleep(for: .seconds(delay))
                }
            }
        }
        return .transientFailure
    }

    @concurrent private static func fetchSingleAttempt(
        url: URL,
        session: URLSession,
        maxDownloadBytes: Int,
        now: @Sendable () -> Date
    ) async -> FetchAttemptResult {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = Self.requestTimeoutSeconds
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            switch error.code {
            case .timedOut, .networkConnectionLost, .cannotConnectToHost:
                return .retryable(retryAfter: nil)
            default:
                return .nonRetryableNetworkError
            }
        } catch {
            return .nonRetryableNetworkError
        }

        if let http = response as? HTTPURLResponse {
            let status = http.statusCode
            if status == 408 || status == 429 || (500..<600).contains(status) {
                let retryAfter = Self.parseRetryAfter(http.value(forHTTPHeaderField: "Retry-After"), now: now())
                return .retryable(retryAfter: retryAfter)
            }
            if !(200..<300).contains(status) {
                return .permanentFailure
            }
            if http.expectedContentLength > Int64(maxDownloadBytes) {
                return .permanentFailure
            }
            let mime = http.value(forHTTPHeaderField: "Content-Type") ?? http.mimeType
            if !Self.isAcceptableMIME(mime) {
                return .permanentFailure
            }
        } else if !Self.isAcceptableMIME(response.mimeType) {
            return .permanentFailure
        }

        guard !data.isEmpty, data.count <= maxDownloadBytes else {
            return .permanentFailure
        }
        return .success(data)
    }

    private func storeInMemory(_ image: CGImage, for key: MemoryKey) {
        let cost = max(1, image.bytesPerRow * image.height)
        if let existing = memory.removeValue(forKey: key) {
            memoryBytes = max(0, memoryBytes - existing.cost)
            fastCache.removeImage(forKey: Self.fastKey(key))
        }
        if cost > maxMemoryBytes { return }
        while memory.count + 1 > maxMemoryEntries || memoryBytes + cost > maxMemoryBytes {
            guard let oldest = memory.min(by: { $0.value.lastUse < $1.value.lastUse }) else { break }
            memory.removeValue(forKey: oldest.key)
            memoryBytes = max(0, memoryBytes - oldest.value.cost)
            fastCache.removeImage(forKey: Self.fastKey(oldest.key))
        }
        memoryClock &+= 1
        memory[key] = MemoryEntry(image: image, cost: cost, lastUse: memoryClock)
        memoryBytes += cost
        fastCache.setImage(image, forKey: Self.fastKey(key), cost: cost)
    }

    private func touchMemoryKey(_ key: MemoryKey) {
        memoryClock &+= 1
        memory[key]?.lastUse = memoryClock
    }

    nonisolated private static func fastKey(_ key: MemoryKey) -> String {
        "\(key.maxPixelSize)|\(key.framing)|\(key.url.absoluteString)"
    }

    private func diskURL(for url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        var hex = [UInt8]()
        hex.reserveCapacity(64)
        let digits: StaticString = "0123456789abcdef"
        let table = digits.utf8Start
        for byte in digest {
            hex.append(table[Int(byte >> 4)])
            hex.append(table[Int(byte & 0x0F)])
        }
        return directory.appending(path: String(decoding: hex, as: UTF8.self) + ".img")
    }

    private func writeDisk(_ data: Data, to url: URL) async {
        guard maxDiskBytes > 0, data.count <= maxDiskBytes, data.count <= maxDownloadBytes else { return }
        let timestamp = now()
        guard await Self.writeDiskFileAsync(data, to: url, in: directory, timestamp: timestamp) else { return }
        diskWritesSincePrune += 1
        diskBytesSincePrune += data.count
        if shouldPruneDisk(at: timestamp) { await pruneDisk(at: timestamp, keeping: url) }
    }

    private func pruneDisk(at timestamp: Date, keeping url: URL?) async {
        diskWritesSincePrune = 0
        lastDiskPruneAt = timestamp
        diskBytesSincePrune = await Self.pruneDiskFilesAsync(in: directory, maxDiskBytes: maxDiskBytes, keeping: url)
    }

    private func shouldPruneDisk(at timestamp: Date) -> Bool {
        diskWritesSincePrune >= Self.defaultDiskPruneWriteInterval
            || diskBytesSincePrune > maxDiskBytes
            || lastDiskPruneAt.map { timestamp.timeIntervalSince($0) >= Self.defaultDiskPruneTimeInterval } == true
    }

    @concurrent private static func readDiskFileAsync(at url: URL, timestamp: Date) async -> Data? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: timestamp], ofItemAtPath: url.path())
        return data
    }

    @concurrent private static func removeIfUnchangedAsync(at url: URL, matching expected: Data) async {
        if (try? Data(contentsOf: url)) == expected {
            try? FileManager.default.removeItem(at: url)
        }
    }

    @concurrent private static func writeDiskFileAsync(_ data: Data, to url: URL, in directory: URL, timestamp: Date) async -> Bool {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        Self.excludeFromBackup(directory)
        guard (try? data.write(to: url, options: .atomic)) != nil else { return false }
        Self.excludeFromBackup(url)
        try? FileManager.default.setAttributes([.modificationDate: timestamp], ofItemAtPath: url.path())
        return true
    }

    nonisolated private static func excludeFromBackup(_ url: URL) {
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
    }

    @concurrent private static func pruneDiskFilesAsync(in directory: URL, maxDiskBytes: Int, keeping protectedURL: URL?) async -> Int {
        Self.pruneDiskFiles(in: directory, maxDiskBytes: maxDiskBytes, keeping: protectedURL)
    }

    nonisolated private static func pruneDiskFiles(in directory: URL, maxDiskBytes: Int, keeping protectedURL: URL?) -> Int {
        if FileManager.default.fileExists(atPath: directory.path()) {
            Self.excludeFromBackup(directory)
        }
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        ) else { return 0 }

        var items: [DiskItem] = []
        var totalBytes = 0
        for url in urls where url.pathExtension == "img" {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            let size = values.fileSize ?? 0
            let modifiedAt = values.contentModificationDate ?? .distantPast
            items.append(DiskItem(url: url, size: size, modifiedAt: modifiedAt))
            totalBytes += size
        }

        guard totalBytes > maxDiskBytes else { return totalBytes }
        let protectedPath = protectedURL?.standardizedFileURL.path()
        let candidates = items.sorted { lhs, rhs in
            if lhs.modifiedAt != rhs.modifiedAt { return lhs.modifiedAt < rhs.modifiedAt }
            return lhs.url.lastPathComponent < rhs.url.lastPathComponent
        }
        for item in candidates where totalBytes > maxDiskBytes {
            if item.url.standardizedFileURL.path() == protectedPath { continue }
            if (try? FileManager.default.removeItem(at: item.url)) != nil {
                totalBytes -= item.size
            }
        }
        return totalBytes
    }
}

/// A bitmap size in whole pixels.
nonisolated public struct PublicPixelSize: Hashable, Sendable {
    public let width: Int
    public let height: Int

    /// Nil for a size no bitmap can hold, including the infinite or NaN sizes layout can report mid-update.
    public init?(_ points: CGSize, scale: CGFloat) {
        let width = (points.width * max(scale, 1)).rounded()
        let height = (points.height * max(scale, 1)).rounded()
        guard width.isFinite, height.isFinite, (1...4096).contains(width), (1...4096).contains(height) else { return nil }
        self.width = Int(width)
        self.height = Int(height)
    }

    var longEdge: Int { max(width, height) }

    func key(_ framing: String, fade: PublicEdgeFade? = nil) -> String {
        "\(framing)\(fade.map { "|" + $0.cacheName } ?? "")@\(width)x\(height)"
    }
}

struct PublicReveal: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.opacity(phase.isIdentity ? 1 : 0)
    }
}

private extension UnitPoint {
    var horizontalAlignment: HorizontalAlignment { x < 0.34 ? .leading : x > 0.66 ? .trailing : .center }
    var verticalAlignment: VerticalAlignment { y < 0.34 ? .top : y > 0.66 ? .bottom : .center }
}
