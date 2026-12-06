import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import SwiftUI

nonisolated public enum CRTDepth: Hashable, Sendable {
    case strip, tile, card, hero

    var sheen: UInt32 { self == .hero ? 0xFFFFFF1F : 0xFFFFFF24 }
    var sheenEnd: CGFloat { self == .hero ? 0.30 : 0.32 }

    var shadows: [PublicShadow] {
        switch self {
        case .strip: [.inset(0, 0, 10, 0, 0x00000080), .inset(0, 0, 0, 1, 0x00000099), .inset(0, 1, 0, 0, 0xFFFFFF1F)]
        case .tile: [.inset(0, 0, 18, 0, 0x00000080), .inset(0, 0, 0, 1, 0x00000099), .inset(0, 1, 0, 0, 0xFFFFFF1F)]
        case .card: [.inset(0, 0, 24, 0, 0x00000080), .inset(0, 0, 0, 1, 0x00000099), .inset(0, 1, 0, 0, 0xFFFFFF1F)]
        case .hero: [.inset(0, 0, 40, 0, 0x000000A6), .inset(0, 2, 6, 0, 0x000000CC), .inset(0, 1, 0, 0, 0xFFFFFF1F)]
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

    public var body: some View {
        let radius = radius, depth = depth
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let shape = PublicShape.rounded(radius)
            let outline = shape.path(in: rect)
            PublicDraw.fill(&context, outline, in: rect, with: .stripes(angle: 180, color: Color(rgba: 0x0000002E), from: 0, to: 1, period: 3))
            PublicDraw.fill(&context, outline, in: rect, with: .linear(angle: 160, stops: [.init(color: Color(rgba: depth.sheen), location: 0),
                                                                                         .init(color: .clear, location: depth.sheenEnd)]))
            PublicDraw.insetShadows(&context, in: rect, shape: shape, shadows: depth.shadows)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

public extension View {
    func crtGlass(radius: CGFloat, depth: CRTDepth = .tile) -> some View {
        overlay { CRTGlass(radius: radius, depth: depth).equatable() }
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
    @State private var pixelSize = 0
    @State private var loaded: (url: URL, image: CGImage)?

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
            guard !Task.isCancelled, let fetched else { return }
            withAnimation(PublicMotion.unfold) {
                loaded = (url, fetched)
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

public extension PublicRemoteImage where Placeholder == EmptyView {
    init(_ url: URL?, focus: UnitPoint = .center, fit: Bool = false) {
        self.init(url, focus: focus, fit: fit) { EmptyView() }
    }
}

public actor PublicImageCache {
    public static let shared = PublicImageCache()

    public static let defaultMaxMemoryEntries = 128
    public static let defaultMaxMemoryBytes = 32 * 1024 * 1024
    public static let defaultMaxDiskBytes = 64 * 1024 * 1024
    public static let defaultDiskPruneWriteInterval = 16
    public static let defaultDiskPruneTimeInterval: TimeInterval = 30

    private struct MemoryKey: Hashable, Sendable {
        let url: URL
        let maxPixelSize: Int
    }

    private struct MemoryEntry {
        let image: CGImage
        let cost: Int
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
    private var memoryOrder: [MemoryKey] = []
    private var memoryBytes = 0
    private var inFlight: [MemoryKey: Task<CGImage?, Never>] = [:]
    private var diskWritesSincePrune = 0
    private var diskBytesSincePrune = 0
    private var lastDiskPruneAt: Date?
    private var isPruningDisk = false

    public init(
        directory: URL = URL.cachesDirectory.appending(path: "StationDesignKit/Images", directoryHint: .isDirectory),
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
        let limit = max(1, maxPixelSize)
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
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
        return fastCache.image(forKey: Self.fastKey(url: url, maxPixelSize: limit))
    }

    public func clearMemory() {
        memory.removeAll()
        memoryOrder.removeAll()
        memoryBytes = 0
        fastCache.removeAll()
    }

    public func image(for url: URL, maxPixelSize: Int) async -> CGImage? {
        let limit = max(1, maxPixelSize)
        let key = MemoryKey(url: url, maxPixelSize: limit)
        if let cached = memory[key] {
            touchMemoryKey(key)
            fastCache.setImage(cached.image, forKey: Self.fastKey(url: key.url, maxPixelSize: key.maxPixelSize), cost: cached.cost)
            return cached.image
        }
        if let running = inFlight[key] {
            return await running.value
        }
        let task = Task<CGImage?, Never> {
            await self.loadAndStore(key: key)
        }
        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        return result
    }

    private func loadAndStore(key: MemoryKey) async -> CGImage? {
        let fileURL = diskURL(for: key.url)
        let bytes: Data?
        if let cachedBytes = await readDisk(at: fileURL) {
            bytes = cachedBytes
        } else {
            bytes = await fetchRemote(url: key.url, savingTo: fileURL)
        }
        guard let bytes, !Task.isCancelled else { return nil }
        let limit = key.maxPixelSize
        let decoded = await Task.detached(priority: .utility) {
            Self.downsample(bytes, maxPixelSize: limit)
        }.value
        guard let decoded else { return nil }
        storeInMemory(decoded, for: key)
        return decoded
    }

    private func fetchRemote(url: URL, savingTo fileURL: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await session.data(for: request), !data.isEmpty else { return nil }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            return nil
        }
        await writeDisk(data, to: fileURL)
        return data
    }

    private func storeInMemory(_ image: CGImage, for key: MemoryKey) {
        let cost = max(1, image.bytesPerRow * image.height)
        if let existing = memory.removeValue(forKey: key) {
            memoryBytes = max(0, memoryBytes - existing.cost)
            if let index = memoryOrder.firstIndex(of: key) {
                memoryOrder.remove(at: index)
            }
            fastCache.removeImage(forKey: Self.fastKey(url: key.url, maxPixelSize: key.maxPixelSize))
        }
        if cost > maxMemoryBytes { return }
        while (memory.count + 1 > maxMemoryEntries || memoryBytes + cost > maxMemoryBytes), !memoryOrder.isEmpty {
            let oldest = memoryOrder.removeFirst()
            if let evicted = memory.removeValue(forKey: oldest) {
                memoryBytes = max(0, memoryBytes - evicted.cost)
                fastCache.removeImage(forKey: Self.fastKey(url: oldest.url, maxPixelSize: oldest.maxPixelSize))
            }
        }
        memory[key] = MemoryEntry(image: image, cost: cost)
        memoryOrder.append(key)
        memoryBytes += cost
        fastCache.setImage(image, forKey: Self.fastKey(url: key.url, maxPixelSize: key.maxPixelSize), cost: cost)
    }

    private func touchMemoryKey(_ key: MemoryKey) {
        if let index = memoryOrder.firstIndex(of: key) {
            memoryOrder.remove(at: index)
        }
        memoryOrder.append(key)
    }

    nonisolated private static func fastKey(url: URL, maxPixelSize: Int) -> String {
        "\(maxPixelSize)|\(url.absoluteString)"
    }

    private func diskURL(for url: URL) -> URL {
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: name + ".img")
    }

    private func readDisk(at url: URL) async -> Data? {
        let timestamp = now()
        return await Task.detached(priority: .utility) {
            Self.readDiskFile(at: url, timestamp: timestamp)
        }.value
    }

    private func writeDisk(_ data: Data, to url: URL) async {
        guard maxDiskBytes > 0, data.count <= maxDiskBytes else { return }
        let directory = self.directory
        let timestamp = now()
        let wrote = await Task.detached(priority: .utility) {
            Self.writeDiskFile(data, to: url, in: directory, timestamp: timestamp)
        }.value
        guard wrote else { return }
        diskWritesSincePrune += 1
        diskBytesSincePrune += data.count
        guard !isPruningDisk, shouldPruneDisk(at: timestamp) else { return }
        isPruningDisk = true
        diskWritesSincePrune = 0
        diskBytesSincePrune = 0
        lastDiskPruneAt = timestamp
        let maxDiskBytes = self.maxDiskBytes
        let remainingBytes = await Task.detached(priority: .utility) {
            Self.pruneDiskFiles(in: directory, maxDiskBytes: maxDiskBytes, keeping: url)
        }.value
        isPruningDisk = false
        diskBytesSincePrune += remainingBytes
    }

    private func shouldPruneDisk(at timestamp: Date) -> Bool {
        diskWritesSincePrune >= Self.defaultDiskPruneWriteInterval
            || diskBytesSincePrune > maxDiskBytes
            || lastDiskPruneAt.map { timestamp.timeIntervalSince($0) >= Self.defaultDiskPruneTimeInterval } == true
    }

    nonisolated private static func readDiskFile(at url: URL, timestamp: Date) -> Data? {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: timestamp], ofItemAtPath: url.path())
        return data
    }

    nonisolated private static func writeDiskFile(_ data: Data, to url: URL, in directory: URL, timestamp: Date) -> Bool {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard (try? data.write(to: url, options: .atomic)) != nil else { return false }
        try? FileManager.default.setAttributes([.modificationDate: timestamp], ofItemAtPath: url.path())
        return true
    }

    nonisolated private static func pruneDiskFiles(in directory: URL, maxDiskBytes: Int, keeping protectedURL: URL) -> Int {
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
        let protectedPath = protectedURL.standardizedFileURL.path()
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

private struct PublicReveal: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.opacity(phase.isIdentity ? 1 : 0)
    }
}

private extension UnitPoint {
    var horizontalAlignment: HorizontalAlignment { x < 0.34 ? .leading : x > 0.66 ? .trailing : .center }
    var verticalAlignment: VerticalAlignment { y < 0.34 ? .top : y > 0.66 ? .bottom : .center }
}
