import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import SwiftUI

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
    public static let defaultMaxDiskBytes = 64 * 1024 * 1024
    public static let defaultDiskPruneWriteInterval = 16
    public static let defaultDiskPruneTimeInterval: TimeInterval = 30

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
    private let now: @Sendable () -> Date
    nonisolated private let fastCache: FastMemoryCache
    private var memory: [MemoryKey: MemoryEntry] = [:]
    private var memoryClock: UInt64 = 0
    private var memoryBytes = 0
    private var inFlight: [MemoryKey: Task<CGImage?, Never>] = [:]
    private var diskWritesSincePrune = 0
    private var diskBytesSincePrune = 0
    private var lastDiskPruneAt: Date?

    public init(
        directory: URL = PublicImageCache.defaultDirectory,
        session: URLSession = .shared,
        maxMemoryEntries: Int = PublicImageCache.defaultMaxMemoryEntries,
        maxMemoryBytes: Int = PublicImageCache.defaultMaxMemoryBytes,
        maxDiskBytes: Int = PublicImageCache.defaultMaxDiskBytes,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        let entryLimit = max(1, maxMemoryEntries)
        let byteLimit = max(1, maxMemoryBytes)
        self.directory = directory
        self.session = session
        self.maxMemoryEntries = entryLimit
        self.maxMemoryBytes = byteLimit
        self.maxDiskBytes = max(0, maxDiskBytes)
        self.now = now
        self.fastCache = FastMemoryCache(countLimit: entryLimit, totalCostLimit: byteLimit)
    }

    nonisolated public static func bucketedPixelSize(_ points: CGSize, scale: CGFloat) -> Int {
        let edge = max(points.width, points.height) * max(scale, 1)
        let raw = Int(edge.rounded(.up))
        let bucket = ((max(raw, 64) + 63) / 64) * 64
        return min(1536, max(64, bucket))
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
        guard !Task.isCancelled, let bytes = await fetchRemote(url: key.url),
              let decoded = await render(bytes), !Task.isCancelled else { return nil }
        await writeDisk(bytes, to: fileURL)
        storeInMemory(decoded, for: key)
        return decoded
    }

    @concurrent private static func decode(_ bytes: Data, maxPixelSize: Int) async -> CGImage? {
        Self.downsample(bytes, maxPixelSize: maxPixelSize)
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
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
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

    private func fetchRemote(url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await session.data(for: request), !data.isEmpty else { return nil }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            return nil
        }
        return data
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
        guard maxDiskBytes > 0, data.count <= maxDiskBytes else { return }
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
        guard (try? data.write(to: url, options: .atomic)) != nil else { return false }
        try? FileManager.default.setAttributes([.modificationDate: timestamp], ofItemAtPath: url.path())
        return true
    }

    @concurrent private static func pruneDiskFilesAsync(in directory: URL, maxDiskBytes: Int, keeping protectedURL: URL?) async -> Int {
        Self.pruneDiskFiles(in: directory, maxDiskBytes: maxDiskBytes, keeping: protectedURL)
    }

    nonisolated private static func pruneDiskFiles(in directory: URL, maxDiskBytes: Int, keeping protectedURL: URL?) -> Int {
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
