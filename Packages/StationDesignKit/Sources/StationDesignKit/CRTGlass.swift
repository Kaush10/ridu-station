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

    fileprivate static let heroBlur: CGFloat = 40

    var sheen: UInt32 { self == .hero || self == .deck ? 0xFFFFFF1F : 0xFFFFFF24 }
    var sheenEnd: CGFloat { self == .hero ? 0.30 : 0.32 }

    private static let stripShadows: [PublicShadow] = [
        .inset(0, 0, 10, 0, 0x00000080), .inset(0, 0, 0, 1, 0x00000099), .inset(0, 1, 0, 0, 0xFFFFFF1F),
    ]
    private static let tileShadows: [PublicShadow] = [
        .inset(0, 0, 18, 0, 0x00000080), .inset(0, 0, 0, 1, 0x00000099), .inset(0, 1, 0, 0, 0xFFFFFF1F),
    ]
    private static let cardShadows: [PublicShadow] = [
        .inset(0, 0, 24, 0, 0x00000080), .inset(0, 0, 0, 1, 0x00000099), .inset(0, 1, 0, 0, 0xFFFFFF1F),
    ]
    private static let heroShadows: [PublicShadow] = [
        .inset(0, 0, Self.heroBlur, 0, 0x000000A6), .inset(0, 2, 6, 0, 0x000000CC), .inset(0, 1, 0, 0, 0xFFFFFF1F),
    ]
    private static let deckShadows: [PublicShadow] = [
        .inset(0, 0, 36, 0, 0x000000B3), .inset(0, 0, 0, 1, 0x00000099), .inset(0, 1, 0, 0, 0xFFFFFF1F),
    ]

    private static let standardPaints: [PublicPaint] = [
        CRTGlass.scanlines,
        .linear(angle: 160, stops: [.init(color: Color(rgba: 0xFFFFFF24), location: 0),
                                    .init(color: .clear, location: 0.32)]),
    ]
    private static let heroPaints: [PublicPaint] = [
        CRTGlass.scanlines,
        .linear(angle: 160, stops: [.init(color: Color(rgba: 0xFFFFFF1F), location: 0),
                                    .init(color: .clear, location: 0.30)]),
    ]
    private static let deckPaints: [PublicPaint] = [
        CRTGlass.scanlines,
        .linear(angle: 160, stops: [.init(color: Color(rgba: 0xFFFFFF1F), location: 0),
                                    .init(color: .clear, location: 0.32)]),
    ]

    var paints: [PublicPaint] {
        switch self {
        case .hero: Self.heroPaints
        case .deck: Self.deckPaints
        case .strip, .tile, .card: Self.standardPaints
        }
    }

    var shadows: [PublicShadow] {
        switch self {
        case .strip: Self.stripShadows
        case .tile: Self.tileShadows
        case .card: Self.cardShadows
        case .hero: Self.heroShadows
        case .deck: Self.deckShadows
        }
    }
}

public struct CRTGlass: View, Equatable {
    private let radius: CGFloat
    private let depth: CRTDepth
    let cached: Bool
    private let knownSize: CGSize?

    public init(radius: CGFloat, depth: CRTDepth = .tile, cached: Bool = true, knownSize: CGSize? = nil) {
        self.radius = radius
        self.depth = depth
        self.cached = cached
        self.knownSize = knownSize
    }

    fileprivate nonisolated static let scanlines = PublicPaint.stripes(angle: 180, color: Color(rgba: 0x0000002E), from: 0, to: 1, period: 3)

    var surface: PublicSurface {
        PublicSurface(shape: .rounded(radius), paints: depth.paints, shadows: depth.shadows)
    }

    public var body: some View {
        // Fixed screens share one cached raster. Morphing screens (`cached: false`) tile a 3pt scanline strip over
        // a native sheen and nine-slice cached inset shadows so 120Hz height changes avoid live blur:40 Canvas redraws.
        if cached {
            if let knownSize {
                surface.sized(knownSize)
            } else {
                surface
            }
        } else {
            MorphCRTGlass(radius: radius, depth: depth)
        }
    }
}

private struct MorphCRTGlass: View {
    let radius: CGFloat
    let depth: CRTDepth
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private static let scanlineTileCache = Mutex<[Int: CGImage]>([:])

    private static func scanlineTile(scale: CGFloat) -> CGImage? {
        let pxScale = max(1, Int(scale.rounded()))
        if let cached = scanlineTileCache.withLock({ $0[pxScale] }) { return cached }
        let periodPx = 3 * pxScale
        let stripePx = pxScale
        // Color(rgba: 0x0000002E) -> premultiplied RGBA (0, 0, 0, 0x2E).
        var bytes = [UInt8](repeating: 0, count: periodPx * 4)
        for row in 0..<stripePx {
            bytes[row * 4 + 3] = 0x2E
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: 1, height: periodPx, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 4,
                                  space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        scanlineTileCache.withLock { $0[pxScale] = image }
        return image
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
        let deckArt = depth == .tile || depth == .strip
        let scale = max(1, displayScale)
        let shadowRadius = deckArt ? (radius * scale).rounded() / scale : radius
        let shadows = depth.shadows
        // The deck changes radius every frame. Share the blur within a display pixel, keeping
        // the one-point bevel and the final clip at the exact radius to avoid a stepping edge.
        let rasterShadows = deckArt ? shadows.filter { $0.blur > 0 }.map { shadow in
            var shadow = shadow
            shadow.clipsToShape = false
            return shadow
        } : shadows
        let shadowSurface = PublicSurface(shape: .rounded(shadowRadius), paints: [], shadows: rasterShadows)
        let sheenStops: [Gradient.Stop] = [
            .init(color: Color(rgba: depth.sheen), location: 0),
            .init(color: .clear, location: depth.sheenEnd),
        ]
        GeometryReader { box in
            let size = box.size
            let rect = CGRect(origin: .zero, size: size)
            let line = PublicDraw.gradientLine(angle: 160, in: rect)
            let startPoint = UnitPoint(x: size.width > 0 ? line.start.x / size.width : 0.5,
                                       y: size.height > 0 ? line.start.y / size.height : 0.5)
            let endPoint = UnitPoint(x: size.width > 0 ? line.end.x / size.width : 0.5,
                                     y: size.height > 0 ? line.end.y / size.height : 0.5)
            // Compress the transparent centre only if each corner and at least three standard
            // deviations of the blur fit on either side (2.5 for short heroes).
            let reach = shadowSurface.shadows.map {
                max(abs($0.x), abs($0.y)) + max(0, $0.spread) + 1.5 * $0.blur
            }.max() ?? 0
            let cap = ceil(max(0, shadowRadius) + reach)
            let sampleEdge = 2 * cap + 1
            let horizontal = min(cap, floor((size.width - 1) / 2))
            let vertical = min(cap, floor((size.height - 1) / 2))
            let shortHero = depth == .hero && vertical >= max(radius, 1.25 * CRTDepth.heroBlur)
            let smallCard = deckArt && min(horizontal, vertical) >= max(shadowRadius, reach)
            let canNineSlice = smallCard || size.width > sampleEdge && (size.height > sampleEdge || shortHero)
            let sliceSize = CGSize(width: sampleEdge, height: sampleEdge)
            let sliceCaps = EdgeInsets(top: vertical, leading: horizontal, bottom: vertical, trailing: horizontal)
            ZStack {
                if scale == scale.rounded(), let tile = Self.scanlineTile(scale: scale) {
                    Image(decorative: tile, scale: scale)
                        .resizable(resizingMode: .tile)
                        .clipShape(shape)
                } else {
                    PublicSurface(shape: .rounded(radius), paints: [CRTGlass.scanlines], shadows: []).canvas
                }
                shape.fill(LinearGradient(stops: sheenStops, startPoint: startPoint, endPoint: endPoint))
                    .environment(\.layoutDirection, .leftToRight)
                if canNineSlice,
                   let shadowImage = PublicSurfaceRasterCache.shared.image(
                       for: shadowSurface, size: sliceSize, scale: scale,
                       colorScheme: colorScheme, contrast: colorSchemeContrast
                   ) {
                    let image = Image(decorative: shadowImage, scale: scale).resizable(capInsets: sliceCaps)
                    if deckArt {
                        PublicSurface(shape: .rounded(radius), paints: [], shadows: shadows.filter { $0.blur == 0 }).canvas
                        image.clipShape(shape)
                    } else {
                        image
                    }
                } else {
                    PublicSurface(shape: .rounded(radius), paints: [], shadows: shadows).canvas
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

public extension View {
    func crtGlass(radius: CGFloat, depth: CRTDepth = .tile, cached: Bool = true, knownSize: CGSize? = nil) -> some View {
        overlay {
            CRTGlass(radius: radius, depth: depth, cached: cached, knownSize: knownSize).equatable()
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

/// How many remote images in a subtree are still loading. A failed load is not pending: its placeholder stands in while
/// `PublicArtRecovery` asks again.
public struct PublicRemoteImagePending: PreferenceKey {
    public static let defaultValue = 0
    /// Enabled when launch-hatch readiness tracking is active so production scroll views do not propagate per-cell
    /// preference updates when no observer is attached.
    @MainActor public static var isTracking: Bool = {
        #if DEBUG
        true
        #else
        false
        #endif
    }()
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
    let knownSize: CGSize?
    private let placeholder: Placeholder
    @Environment(\.displayScale) private var displayScale
    @Environment(\.publicLaunchCovered) private var launchCovered
    @State private var pixelSize = 0
    @State private var loaded: (url: URL, pixelSize: Int, image: CGImage)?
    @State private var failed: URL?

    nonisolated static func loadPixelsToFetch(url: URL?, targetPixels: Int, hasCached: Bool,
                                              loadedURL: URL?, loadedPixelSize: Int) -> Int {
        guard let url, targetPixels > 0 else { return 0 }
        let hasTarget = hasCached || (loadedURL == url && loadedPixelSize >= targetPixels)
        return hasTarget ? 0 : targetPixels
    }

    public init(_ url: URL?, focus: UnitPoint = .center, fit: Bool = false, knownSize: CGSize? = nil,
                @ViewBuilder placeholder: () -> Placeholder) {
        self.url = url
        self.focus = focus
        self.fit = fit
        self.knownSize = knownSize
        self.placeholder = placeholder()
    }

    public var body: some View {
        if let knownSize, knownSize.width > 0, knownSize.height > 0 {
            let targetPixels = PublicImageCache.bucketedPixelSize(knownSize, scale: displayScale)
            let cached = url.flatMap { PublicImageCache.shared.cachedImage(for: $0, maxPixelSize: targetPixels) }
            let currentImage: CGImage? = cached ?? (loaded?.url == url ? loaded?.image : nil)
            let pending = url != nil && currentImage == nil && failed != url
            let loadPixels = Self.loadPixelsToFetch(url: url, targetPixels: targetPixels, hasCached: cached != nil,
                                                    loadedURL: loaded?.url, loadedPixelSize: loaded?.pixelSize ?? 0)
            rendered(image: currentImage, size: knownSize, pending: pending)
                .frame(width: knownSize.width, height: knownSize.height)
                .task(id: LoadKey(url: url, pixelSize: targetPixels)) {
                    if failed != nil, failed != url { failed = nil }
                    if let url, let cached {
                        if loaded?.url != url || loaded?.image !== cached {
                            loaded = (url, targetPixels, cached)
                        }
                    } else {
                        await fetch(targetPixels: loadPixels)
                    }
                }
                .clipped()
                .accessibilityHidden(true)
                .modifier(RemoteImagePendingPreference(pending: pending))
        } else {
            GeometryReader { box in
                let measured = box.size.width > 0 && box.size.height > 0
                    ? PublicImageCache.bucketedPixelSize(box.size, scale: displayScale)
                    : 0
                let targetPixels = max(pixelSize, measured)
                let cached = url.flatMap {
                    targetPixels > 0 ? PublicImageCache.shared.cachedImage(for: $0, maxPixelSize: targetPixels) : nil
                }
                let currentImage: CGImage? = cached ?? (loaded?.url == url ? loaded?.image : nil)
                let pending = url != nil && currentImage == nil && failed != url
                rendered(image: currentImage, size: box.size, pending: pending)
                    .modifier(RemoteImagePendingPreference(pending: pending))
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                guard size.width > 0, size.height > 0 else { return }
                let next = PublicImageCache.bucketedPixelSize(size, scale: displayScale)
                if next > pixelSize { pixelSize = next }
            }
            .task(id: LoadKey(url: url, pixelSize: pixelSize)) {
                if failed != nil, failed != url { failed = nil }
                await fetch(targetPixels: pixelSize)
            }
            .clipped()
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private func rendered(image currentImage: CGImage?, size: CGSize, pending: Bool) -> some View {
        if let currentImage {
            let image = Image(decorative: currentImage, scale: displayScale)
            Group {
                if fit {
                    image.resizable().scaledToFit()
                        .frame(width: size.width, height: size.height)
                } else {
                    image.resizable().scaledToFill()
                        .frame(width: size.width, height: size.height,
                               alignment: Alignment(horizontal: focus.horizontalAlignment,
                                                    vertical: focus.verticalAlignment))
                }
            }
            .transition(PublicReveal())
        } else if pending && Placeholder.self == EmptyView.self {
            PublicArtworkSkeleton().transition(.identity)
        } else {
            placeholder
                .frame(width: size.width, height: size.height)
                .transition(.identity)
        }
    }

    private func fetch(targetPixels: Int) async {
        guard let url else {
            loaded = nil
            return
        }
        guard targetPixels > 0 else { return }
        if let cached = PublicImageCache.shared.cachedImage(for: url, maxPixelSize: targetPixels) {
            if loaded?.url != url || loaded?.pixelSize != targetPixels || loaded?.image !== cached {
                loaded = (url, targetPixels, cached)
            }
            return
        }
        if loaded?.url != url { loaded = nil }
        let fetched = await PublicArtRecovery.shared.load(url) {
            await PublicImageCache.shared.image(for: url, maxPixelSize: targetPixels)
        } onFailure: {
            failed = url
        }
        guard let fetched else { return }
        // Under the launch cover the art lands drawn; the unfold is for art arriving in view. Art that failed first
        // arrives in view: this task began under the cover but can outlast it.
        withAnimation(launchCovered && failed == nil ? nil : PublicMotion.unfold) {
            loaded = (url, targetPixels, fetched)
        }
    }
}

private struct RemoteImagePendingPreference: ViewModifier {
    let pending: Bool

    func body(content: Content) -> some View {
        if PublicRemoteImagePending.isTracking {
            content.preference(key: PublicRemoteImagePending.self, value: pending ? 1 : 0)
        } else {
            content
        }
    }
}

public extension PublicRemoteImage where Placeholder == EmptyView {
    init(_ url: URL?, focus: UnitPoint = .center, fit: Bool = false, knownSize: CGSize? = nil) {
        self.init(url, focus: focus, fit: fit, knownSize: knownSize) { EmptyView() }
    }
}

public actor PublicImageCache {
    public static let shared = PublicImageCache()
    public static let defaultDirectory = URL.cachesDirectory.appending(path: "StationDesignKit/Images",
                                                                      directoryHint: .isDirectory)

    public static let defaultMaxMemoryEntries = 256
    public static let defaultMaxMemoryBytes = 48 * 1024 * 1024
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
    nonisolated private static let sRGBColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    private struct MemoryKey: Hashable, Sendable {
        let url: URL
        let maxPixelSize: Int
        var framing = ""
    }

    nonisolated private struct MemoryEntry: Sendable {
        let image: CGImage
        let cost: Int
        var lastUse: UInt64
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
        case transientFailure(retryAfter: TimeInterval? = nil)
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

    // First-frame reads and asynchronous loads share one eviction order and byte budget.
    nonisolated private struct Memory {
        var entries: [MemoryKey: MemoryEntry] = [:]
        var clock: UInt64 = 0
        var bytes = 0

        mutating func image(for key: MemoryKey) -> CGImage? {
            guard let entry = entries[key] else { return nil }
            clock &+= 1
            entries[key]?.lastUse = clock
            return entry.image
        }

        mutating func insert(_ image: CGImage, for key: MemoryKey, countLimit: Int, byteLimit: Int) {
            let cost = max(1, image.bytesPerRow * image.height)
            guard cost <= byteLimit else { return }
            if let previous = entries.removeValue(forKey: key) { bytes -= previous.cost }
            while entries.count >= countLimit || bytes > byteLimit - cost {
                guard let oldest = entries.min(by: { $0.value.lastUse < $1.value.lastUse }) else { break }
                entries.removeValue(forKey: oldest.key)
                bytes -= oldest.value.cost
            }
            clock &+= 1
            entries[key] = MemoryEntry(image: image, cost: cost, lastUse: clock)
            bytes += cost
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
    nonisolated private let memory = Mutex(Memory())
    nonisolated private let memoryWarningObserver = MemoryWarningObserver()
    typealias ImageAttempt = PublicArtRecovery.Attempt<CGImage>
    private var inFlight: [MemoryKey: Task<ImageAttempt, Never>] = [:]
    private var inFlightDownloads: [URL: Task<DownloadOutcome, Never>] = [:]
    /// Failures answered without the network until they expire: final ones, and servers that named a time to come back.
    private var negativeCache: [URL: (expiresAt: Date, isFinal: Bool)] = [:]
    private var diskWritesSincePrune = 0
    private var diskBytesSincePrune = 0
    private var directoryChange: DispatchWallTime?
    private var latestWriteDuringPrune: URL?
    private var diskPruneInFlight = false
    private var lastDiskPruneAt: Date?
    private var startupPruneScheduled = false
    private var directoryPrepared = false
    private var lastDiskAccessByFileName: [String: Date] = [:]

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
        self.directory = directory
        self.session = session
        self.maxMemoryEntries = max(1, maxMemoryEntries)
        self.maxMemoryBytes = max(1, maxMemoryBytes)
        self.maxDiskBytes = max(0, maxDiskBytes)
        self.maxDownloadBytes = max(1, maxDownloadBytes)
        self.maxRetryAttempts = max(0, maxRetryAttempts)
        self.retryBaseDelay = retryBaseDelay.isFinite ? max(0, retryBaseDelay) : 0
        self.negativeCacheTTL = negativeCacheTTL.isFinite ? max(0, negativeCacheTTL) : 0
        self.now = now
        self.downloadLimiter = ConcurrencyLimiter(limit: max(1, maxConcurrentDownloads))
        if let warningName = Self.defaultMemoryWarningNotification {
            installMemoryWarningObserver(center: .default, name: warningName)
        }
    }

    nonisolated private func purgeImages() {
        memory.withLock { $0 = Memory() }
    }

    nonisolated internal func installMemoryWarningObserver(center: NotificationCenter, name: Notification.Name) {
        memoryWarningObserver.observe(center: center, name: name) { [weak self] in
            self?.purgeImages()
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
        let first = data[index]
        if first == 0x7B || first == 0x5B { return true }
        guard first == 0x3C else { return false }
        let sampleEnd = data.index(index, offsetBy: min(data.distance(from: index, to: data.endIndex), 16))
        let sample = String(decoding: data[index..<sampleEnd], as: UTF8.self).lowercased()
        return sample.hasPrefix("<!")
            || sample.hasPrefix("<html")
            || sample.hasPrefix("<head")
            || sample.hasPrefix("<body")
            || sample.hasPrefix("<?xml")
            || sample.hasPrefix("<svg")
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
                                      space: Self.sRGBColorSpace,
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
        return memory.withLock { $0.image(for: MemoryKey(url: url, maxPixelSize: limit)) }
    }

    nonisolated public func cachedFramedImage(for url: URL, canvas: PublicPixelSize, framing: String,
                                              fade: PublicEdgeFade? = nil) -> CGImage? {
        let key = MemoryKey(url: url, maxPixelSize: canvas.longEdge, framing: canvas.key(framing, fade: fade))
        return memory.withLock { $0.image(for: key) }
    }

    public func clearMemory() {
        purgeImages()
    }

    public func image(for url: URL, maxPixelSize: Int) async -> CGImage? {
        let limit = max(1, maxPixelSize)
        return await image(
            for: MemoryKey(url: url, maxPixelSize: limit),
            renderFromDisk: { fileURL in
                Self.downsample(at: fileURL, maxPixelSize: limit)
            },
            renderFromData: { bytes in
                Self.downsample(bytes, maxPixelSize: limit)
            }
        ).value
    }

    /// Pre-decodes a bounded batch of URLs into memory off the main actor. Stops immediately when cancelled.
    public func preheat(urls: [URL], maxPixelSize: Int, maxConcurrency: Int = 3) async {
        guard !Task.isCancelled else { return }
        let limit = max(1, maxPixelSize)
        let missing = urls.filter { cachedImage(for: $0, maxPixelSize: limit) == nil }
        guard !missing.isEmpty else { return }
        let width = max(1, maxConcurrency)
        await withTaskGroup(of: Void.self) { group in
            for (index, url) in missing.enumerated() {
                if index >= width { await group.next() }
                guard group.addTaskUnlessCancelled(operation: {
                    _ = await self.image(for: url, maxPixelSize: limit)
                }) else { break }
            }
        }
    }

    /// Draws the source into a bitmap of `canvas` pixels at the rect `place` returns for the source's pixel size.
    /// A zoomed crop then holds a texture the size of its frame, not the decoded source.
    /// `framing` names the placement rule, so two rules at one canvas size cache apart.
    /// `fade` multiplies the crop's alpha over the visible art, the placed rect cut to the canvas, as it is drawn.
    public func framedImage(for url: URL, canvas: PublicPixelSize, framing: String, fade: PublicEdgeFade? = nil,
                            place: @escaping @Sendable (CGSize) -> CGRect?) async -> CGImage? {
        await framedAttempt(for: url, canvas: canvas, framing: framing, fade: fade, place: place).value
    }

    func framedAttempt(for url: URL, canvas: PublicPixelSize, framing: String, fade: PublicEdgeFade?,
                       place: @escaping @Sendable (CGSize) -> CGRect?) async -> ImageAttempt {
        await image(
            for: MemoryKey(url: url, maxPixelSize: canvas.longEdge,
                           framing: canvas.key(framing, fade: fade)),
            renderFromDisk: { fileURL in
                Self.frame(at: fileURL, canvas: canvas, fade: fade, place: place)
            },
            renderFromData: { bytes in
                Self.frame(bytes, canvas: canvas, fade: fade, place: place)
            }
        )
    }

    private func image(for key: MemoryKey,
                       renderFromDisk: @escaping @Sendable (URL) -> CGImage?,
                       renderFromData: @escaping @Sendable (Data) -> CGImage?) async -> ImageAttempt {
        guard !Task.isCancelled else { return .refused }
        if let cached = memory.withLock({ $0.image(for: key) }) { return .loaded(cached) }
        if let running = inFlight[key] {
            return await running.value
        }
        let task = Task {
            await self.loadAndStore(key: key, renderFromDisk: renderFromDisk, renderFromData: renderFromData)
        }
        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        return result
    }

    private func loadAndStore(key: MemoryKey,
                              renderFromDisk: @escaping @Sendable (URL) -> CGImage?,
                              renderFromData: @escaping @Sendable (Data) -> CGImage?) async -> ImageAttempt {
        let fileURL = diskURL(for: key.url)
        let timestamp = now()
        let disk = await Self.decodeDiskFileAsync(at: fileURL, timestamp: timestamp, decode: renderFromDisk)
        if case .refused = disk { return disk }
        if let image = disk.value {
            guard !Task.isCancelled else { return .refused }
            lastDiskAccessByFileName[fileURL.lastPathComponent] = timestamp
            storeInMemory(image, for: key)
            if lastDiskPruneAt == nil && !startupPruneScheduled {
                startupPruneScheduled = true
                Task(priority: .utility) { await self.pruneDiskIfUnpruned() }
            }
            return disk
        }
        if lastDiskPruneAt == nil { await pruneDisk(at: now(), keeping: nil) }
        guard !Task.isCancelled else { return .refused }
        let outcome = await fetchRemoteCoalesced(url: key.url)
        guard case .data(let bytes) = outcome, !Task.isCancelled else { return failure(for: key.url) }
        let decoded = await Self.decodeDataAsync(bytes, decode: renderFromData)
        guard !Task.isCancelled else { return .refused }
        if case .failed = decoded {
            recordNegativeCache(for: key.url)
            return .refused
        }
        await writeDisk(bytes, to: fileURL)
        if let image = decoded.value { storeInMemory(image, for: key) }
        return decoded
    }

    private func pruneDiskIfUnpruned() async {
        guard lastDiskPruneAt == nil else { return }
        await pruneDisk(at: now(), keeping: nil)
    }

    @concurrent private static func decodeDataAsync(_ bytes: Data, decode: @Sendable (Data) -> CGImage?)
        async -> ImageAttempt {
        if let image = decode(bytes) { return .loaded(image) }
        return downsample(bytes, maxPixelSize: 1) == nil ? .failed() : .refused
    }

    private static let diskMutations = Mutex(())
    private static let diskTouchInterval: TimeInterval = 3600

    @concurrent private static func decodeDiskFileAsync(at url: URL, timestamp: Date,
                                                        decode: @Sendable (URL) -> CGImage?) async -> ImageAttempt {
        let path = url.path(percentEncoded: false)
        var original = stat()
        guard stat(path, &original) == 0 else { return .failed() }
        if let image = decode(url) {
            let diskMtime = Double(original.st_mtimespec.tv_sec) + Double(original.st_mtimespec.tv_nsec) / 1e9
            if abs(timestamp.timeIntervalSince1970 - diskMtime) >= diskTouchInterval {
                var mutableURL = url
                var values = URLResourceValues()
                values.contentModificationDate = timestamp
                try? mutableURL.setResourceValues(values)
            }
            return .loaded(image)
        }
        // A failed crop does not imply a corrupt source. Another size may also have replaced it.
        if downsample(at: url, maxPixelSize: 1) != nil { return .refused }
        diskMutations.withLock { _ in
            var current = stat()
            if stat(path, &current) == 0, current.st_ino == original.st_ino {
                try? FileManager.default.removeItem(at: url)
            }
        }
        return .failed()
    }

    @concurrent private static func validateImagePayloadAsync(_ bytes: Data, maxBytes: Int) async -> Bool {
        Self.isValidImagePayload(bytes, maxBytes: maxBytes)
    }

    nonisolated private static func frame(at url: URL, canvas: PublicPixelSize, fade: PublicEdgeFade?,
                                          place: @Sendable (CGSize) -> CGRect?) -> CGImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options) else { return nil }
        return frame(source: source, canvas: canvas, fade: fade, place: place)
    }

    nonisolated private static func frame(_ bytes: Data, canvas: PublicPixelSize, fade: PublicEdgeFade?,
                                          place: @Sendable (CGSize) -> CGRect?) -> CGImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(bytes as CFData, options) else { return nil }
        return frame(source: source, canvas: canvas, fade: fade, place: place)
    }

    nonisolated private static func frame(source: CGImageSource, canvas: PublicPixelSize, fade: PublicEdgeFade?,
                                          place: @Sendable (CGSize) -> CGRect?) -> CGImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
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
                                      space: Self.sRGBColorSpace,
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
        if let failure = negativeCache[url] {
            if now() < failure.expiresAt {
                return failure.isFinal ? .cacheableFailure : .transientFailure()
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
        switch outcome {
        case .cacheableFailure: recordNegativeCache(for: url)
        case .transientFailure(let retryAfter?): recordNegativeCache(for: url, retryAfter: retryAfter)
        case .data, .transientFailure: break
        }
        return outcome
    }

    func failure(for url: URL) -> ImageAttempt {
        retryHold(for: url).map { .failed(hold: $0) } ?? .refused
    }

    /// How long to leave `url` alone after a failed load. Nil once it was refused or answered with something that isn't art.
    func retryHold(for url: URL) -> Duration? {
        guard let failure = negativeCache[url] else { return .zero }
        return failure.isFinal ? nil : .seconds(max(0, failure.expiresAt.timeIntervalSince(now())))
    }

    private func recordNegativeCache(for url: URL, retryAfter: TimeInterval? = nil) {
        guard negativeCacheTTL > 0 else { return }
        let timestamp = now()
        if negativeCache.count >= Self.maxNegativeCacheEntries {
            negativeCache = negativeCache.filter { $0.value.expiresAt > timestamp }
            if negativeCache.count >= Self.maxNegativeCacheEntries,
               let oldest = negativeCache.min(by: { $0.value.expiresAt < $1.value.expiresAt })?.key {
                negativeCache.removeValue(forKey: oldest)
            }
        }
        // A server can ask for hours. Held that long, art would stay blank even for a new visit.
        let lifetime = min(retryAfter ?? negativeCacheTTL, negativeCacheTTL)
        negativeCache[url] = (timestamp.addingTimeInterval(lifetime), isFinal: retryAfter == nil)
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
            guard !Task.isCancelled else { return .transientFailure() }
            guard await limiter.acquire() else { return .transientFailure() }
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
                return .transientFailure()
            case .retryable(let retryAfter):
                if attempt == maxRetryAttempts || (retryAfter ?? 0) > Self.maxRetryDelaySeconds {
                    return .transientFailure(retryAfter: retryAfter)
                }
                let backoff = retryBaseDelay * Double(1 << min(attempt, 4))
                let delay = min(max(backoff, retryAfter ?? 0), Self.maxRetryDelaySeconds)
                if delay > 0 {
                    try? await Task.sleep(for: .seconds(delay))
                }
            }
        }
        return .transientFailure()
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
        memory.withLock { $0.insert(image, for: key, countLimit: maxMemoryEntries, byteLimit: maxMemoryBytes) }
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
        let prepareDir = !directoryPrepared
        guard let change = await Self.writeDiskFileAsync(data, to: url, in: directory, timestamp: timestamp,
                                                        prepareDirectory: prepareDir) else {
            directoryPrepared = false
            return
        }
        directoryPrepared = true
        lastDiskAccessByFileName[url.lastPathComponent] = timestamp
        // A different handle wrote since our last count, or concurrent writes completed out of order.
        if change.before == nil || change.before != directoryChange { lastDiskPruneAt = nil }
        directoryChange = change.after
        diskWritesSincePrune += 1
        diskBytesSincePrune += data.count
        if diskPruneInFlight { latestWriteDuringPrune = url }
        if shouldPruneDisk(at: timestamp) { await pruneDisk(at: timestamp, keeping: url) }
    }

    private func pruneDisk(at timestamp: Date, keeping url: URL?) async {
        guard !diskPruneInFlight else { return }
        diskPruneInFlight = true
        defer { diskPruneInFlight = false }
        var protected = url
        repeat {
            latestWriteDuringPrune = nil
            diskWritesSincePrune = 0
            diskBytesSincePrune = 0
            lastDiskPruneAt = timestamp
            let result = await Self.pruneDiskFilesAsync(in: directory, maxDiskBytes: maxDiskBytes,
                                                        keeping: protected, recentAccess: lastDiskAccessByFileName)
            // Writes that finished during enumeration may be missing from its total.
            diskBytesSincePrune += result.totalBytes
            lastDiskAccessByFileName = lastDiskAccessByFileName.filter { name, accessedAt in
                accessedAt > timestamp || result.survivingNames.contains(name)
            }
            protected = latestWriteDuringPrune
        } while protected != nil && shouldPruneDisk(at: timestamp)
    }

    private func shouldPruneDisk(at timestamp: Date) -> Bool {
        lastDiskPruneAt == nil || diskWritesSincePrune >= Self.defaultDiskPruneWriteInterval
            || diskBytesSincePrune > maxDiskBytes
            || lastDiskPruneAt.map { timestamp.timeIntervalSince($0) >= Self.defaultDiskPruneTimeInterval } == true
    }

    @concurrent private static func writeDiskFileAsync(_ data: Data, to url: URL, in directory: URL,
                                                       timestamp: Date, prepareDirectory: Bool) async
        -> (before: DispatchWallTime?, after: DispatchWallTime?)? {
        func change() -> DispatchWallTime? {
            var info = stat()
            guard stat(directory.path(percentEncoded: false), &info) == 0 else { return nil }
            return DispatchWallTime(timespec: info.st_mtimespec)
        }
        func write() throws -> (DispatchWallTime?, DispatchWallTime?) {
            try diskMutations.withLock { _ in
                let before = change()
                try data.write(to: url, options: .atomic)
                return (before, change())
            }
        }
        var result = prepareDirectory ? nil : try? write()
        if result == nil {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            Self.excludeFromBackup(directory)
            result = try? write()
        }
        guard let result else { return nil }
        Self.excludeFromBackup(url)
        try? FileManager.default.setAttributes([.modificationDate: timestamp], ofItemAtPath: url.path(percentEncoded: false))
        return result
    }

    nonisolated private static func excludeFromBackup(_ url: URL) {
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
    }

    @concurrent private static func pruneDiskFilesAsync(
        in directory: URL, maxDiskBytes: Int, keeping protectedURL: URL?, recentAccess: [String: Date]
    ) async -> (totalBytes: Int, survivingNames: Set<String>) {
        Self.pruneDiskFiles(in: directory, maxDiskBytes: maxDiskBytes, keeping: protectedURL, recentAccess: recentAccess)
    }

    nonisolated private static func pruneDiskFiles(
        in directory: URL, maxDiskBytes: Int, keeping protectedURL: URL?, recentAccess: [String: Date]
    ) -> (totalBytes: Int, survivingNames: Set<String>) {
        let dirPath = directory.path(percentEncoded: false)
        guard let dir = opendir(dirPath) else { return (0, []) }
        defer { closedir(dir) }
        Self.excludeFromBackup(directory)
        let dirFD = dirfd(dir)

        struct POSIXItem {
            let name: String
            let size: Int
            let modifiedAt: Double
        }

        var items: [POSIXItem] = []
        var survivingNames: Set<String> = []
        var totalBytes = 0
        while let entry = readdir(dir) {
            let nameLen = Int(entry.pointee.d_namlen)
            guard nameLen > 4 else { continue }
            var info = stat()
            let name = withUnsafePointer(to: &entry.pointee.d_name) { pointer -> String? in
                let namePtr = UnsafeRawPointer(pointer).assumingMemoryBound(to: CChar.self)
                let raw = UnsafeBufferPointer(start: namePtr, count: nameLen)
                guard raw[nameLen - 4] == 0x2E, raw[nameLen - 3] == 0x69,
                      raw[nameLen - 2] == 0x6D, raw[nameLen - 1] == 0x67, // ".img"
                      fstatat(dirFD, namePtr, &info, AT_SYMLINK_NOFOLLOW) == 0,
                      (info.st_mode & S_IFMT) == S_IFREG else { return nil }
                return String(validatingCString: namePtr)
            }
            guard let name else { continue }
            let size = Int(info.st_size)
            let diskMtime = Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9
            let memMtime = recentAccess[name]?.timeIntervalSince1970 ?? -Double.infinity
            items.append(POSIXItem(name: name, size: size, modifiedAt: max(diskMtime, memMtime)))
            survivingNames.insert(name)
            totalBytes += size
        }

        guard totalBytes > maxDiskBytes else { return (totalBytes, survivingNames) }
        let protectedName = protectedURL?.lastPathComponent
        let candidates = items.sorted { lhs, rhs in
            if lhs.modifiedAt != rhs.modifiedAt { return lhs.modifiedAt < rhs.modifiedAt }
            return lhs.name < rhs.name
        }
        for item in candidates where totalBytes > maxDiskBytes {
            if item.name == protectedName { continue }
            let unlinked = diskMutations.withLock { _ in unlinkat(dirFD, item.name, 0) == 0 }
            if unlinked {
                totalBytes -= item.size
                survivingNames.remove(item.name)
            }
        }
        return (totalBytes, survivingNames)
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
