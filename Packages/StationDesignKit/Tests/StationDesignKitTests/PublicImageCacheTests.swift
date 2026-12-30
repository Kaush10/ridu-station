import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import Synchronization
import Testing
@testable import StationDesignKit

struct PublicImageCacheTests {
    @Test func downsamplesLargeImageToRequestedMaxPixelSize() throws {
        let source = try makePNG(width: 512, height: 256)
        let thumbnail = try #require(PublicImageCache.downsample(source, maxPixelSize: 128))
        #expect(max(thumbnail.width, thumbnail.height) <= 128)
        #expect(thumbnail.width == 128)
        #expect(thumbnail.height == 64)

        let encoded = try #require(PublicImageCache.pngData(from: thumbnail))
        #expect(encoded.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
    }

    @Test func twelveMegapixelImageDownsamplesWithinWidgetAndWatchMemoryBudgets() throws {
        let source = try makeJPEG(width: 4000, height: 3000)
        let dir = tempDir()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "custom-photo.jpg")
        try source.write(to: file)

        let medium = try #require(PublicImageCache.downsample(at: file, maxPixelSize: 680))
        #expect(medium.width == 680)
        #expect(medium.height == 510)
        #expect(medium.bytesPerRow * medium.height <= 2 * 1024 * 1024)

        let small = try #require(PublicImageCache.downsample(at: file, maxPixelSize: 480))
        #expect(small.width == 480)
        #expect(small.height == 360)
        #expect(small.bytesPerRow * small.height <= 1024 * 1024)

        let watch = try #require(PublicImageCache.downsample(source, maxPixelSize: 320))
        #expect(watch.width == 320)
        #expect(watch.height == 240)
        #expect(watch.bytesPerRow * watch.height <= 512 * 1024)

        let capped = try #require(PublicImageCache.downsample(medium, maxPixelSize: 320))
        #expect(capped.width == 320)
        #expect(capped.height == 240)
    }

    @Test func cancelledPreheatDoesNotDisplaceVisibleArt() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 32, height: 32)
        let session = StubImageProtocol.session { _ in png }
        defer { session.invalidateAndCancel() }
        let cache = PublicImageCache(directory: dir, session: session, maxMemoryEntries: 1)
        let visible = URL(string: "https://images.example.invalid/visible.png")!
        let next = URL(string: "https://images.example.invalid/next.png")!
        let image = try #require(await cache.image(for: visible, maxPixelSize: 32))

        await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await cache.preheat(urls: [next], maxPixelSize: 32)
        }.value
        #expect(cache.cachedImage(for: visible, maxPixelSize: 32) === image)
    }

    @Test func evictsLeastRecentlyUsedMemoryImagesBeyondEntryCap() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 256, height: 256)
        let requests = Mutex<[URL]>([])
        let session = StubImageProtocol.session { url in
            requests.withLock { $0.append(url) }
            return png
        }
        defer { session.invalidateAndCancel() }

        let clock = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
        let cache = PublicImageCache(directory: dir, session: session, maxMemoryEntries: 2,
                                     maxMemoryBytes: 16 * 1024 * 1024, maxDiskBytes: 16 * 1024 * 1024,
                                     now: { clock.withLock { $0 } })
        let a = URL(string: "https://images.example.invalid/a.png")!
        let b = URL(string: "https://images.example.invalid/b.png")!
        let c = URL(string: "https://images.example.invalid/c.png")!

        let imgA = try #require(await cache.image(for: a, maxPixelSize: 128))
        #expect(max(imgA.width, imgA.height) <= 128)
        _ = try #require(await cache.image(for: b, maxPixelSize: 128))
        _ = try #require(await cache.image(for: a, maxPixelSize: 128))
        _ = try #require(await cache.image(for: c, maxPixelSize: 128))

        for file in try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            try FileManager.default.removeItem(at: file)
        }

        _ = try #require(await cache.image(for: a, maxPixelSize: 128))
        _ = try #require(await cache.image(for: c, maxPixelSize: 128))
        #expect(requests.withLock { $0 } == [a, b, c])

        _ = try #require(await cache.image(for: b, maxPixelSize: 128))
        #expect(requests.withLock { $0 } == [a, b, c, b])
    }

    @Test func evictsOldestDiskFilesWhenDiskBudgetIsExceeded() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 256, height: 256)
        let budget = png.count * 2 + 64
        let requests = Mutex<[URL]>([])
        let session = StubImageProtocol.session { url in
            requests.withLock { $0.append(url) }
            return png
        }
        defer { session.invalidateAndCancel() }

        let clock = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
        let cache = PublicImageCache(directory: dir, session: session, maxMemoryEntries: 8,
                                     maxMemoryBytes: 16 * 1024 * 1024, maxDiskBytes: budget,
                                     now: { clock.withLock { $0 } })
        let a = URL(string: "https://images.example.invalid/disk-a.png")!
        let b = URL(string: "https://images.example.invalid/disk-b.png")!
        let c = URL(string: "https://images.example.invalid/disk-c.png")!

        _ = try #require(await cache.image(for: a, maxPixelSize: 128))
        clock.withLock { $0 = $0.addingTimeInterval(10) }
        _ = try #require(await cache.image(for: b, maxPixelSize: 128))
        clock.withLock { $0 = $0.addingTimeInterval(10) }
        _ = try #require(await cache.image(for: c, maxPixelSize: 128))

        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])
        let total = try files.reduce(0) { $0 + (try $1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
        #expect(files.count == 2)
        #expect(total <= budget)

        let fresh = PublicImageCache(directory: dir, session: session, maxMemoryEntries: 8,
                                     maxMemoryBytes: 16 * 1024 * 1024, maxDiskBytes: budget,
                                     now: { clock.withLock { $0 } })
        _ = try #require(await fresh.image(for: b, maxPixelSize: 128))
        _ = try #require(await fresh.image(for: c, maxPixelSize: 128))
        #expect(requests.withLock { $0 } == [a, b, c])

        _ = try #require(await fresh.image(for: a, maxPixelSize: 128))
        #expect(requests.withLock { $0 } == [a, b, c, a])
    }

    @Test func aCorruptEntryIsRemovedEvenWhenTheNetworkIsUnavailable() async throws {
        let dir = tempDir()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = URL(string: "https://images.example.invalid/corrupt.png")!
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        let file = dir.appending(path: name + ".img")
        try Data("corrupt cache entry".utf8).write(to: file)
        let attempts = Mutex(0)
        let session = StubImageProtocol.session { _ in
            attempts.withLock { $0 += 1 }
            return nil
        }
        defer { session.invalidateAndCancel() }

        let cache = PublicImageCache(directory: dir, session: session)
        #expect(await cache.image(for: url, maxPixelSize: 128) == nil)
        #expect(attempts.withLock { $0 } == 1)
        #expect(!FileManager.default.fileExists(atPath: file.path()))
    }

    @Test func failedCropCannotDeleteAReplacementWrittenDuringDecode() async throws {
        let dir = tempDir()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = URL(string: "https://images.example.invalid/replaced.png")!
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        let file = dir.appending(path: name + ".img")
        try makePNG(width: 40, height: 40).write(to: file)
        let replacement = try makePNG(width: 80, height: 40)
        let session = StubImageProtocol.session { _ in nil }
        defer { session.invalidateAndCancel() }
        let cache = PublicImageCache(directory: dir, session: session)
        let canvas = try #require(PublicPixelSize(CGSize(width: 40, height: 40), scale: 1))
        _ = await cache.framedImage(for: url, canvas: canvas, framing: "crop") { _ in
            try? replacement.write(to: file, options: .atomic)
            return nil
        }
        let image = await cache.image(for: url, maxPixelSize: 80)
        #expect(image?.width == 80)
    }

    @Test func startupPrunesExcessDiskBytesWithoutANewWrite() async throws {
        let dir = tempDir()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for name in ["a.img", "b.img"] {
            try Data(repeating: 0, count: 16).write(to: dir.appending(path: name))
        }
        let session = StubImageProtocol.session { _ in nil }
        defer { session.invalidateAndCancel() }
        let cache = PublicImageCache(directory: dir, session: session, maxDiskBytes: 16)
        let missing = URL(string: "https://images.example.invalid/missing.png")!

        #expect(await cache.image(for: missing, maxPixelSize: 128) == nil)
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])
        #expect(files.count == 1)
        #expect(try files.first?.resourceValues(forKeys: [.fileSizeKey]).fileSize == 16)
    }

    @Test func cachedImageReturnsSynchronouslyAndReflectsEvictionAndClearing() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 256, height: 256)
        let session = StubImageProtocol.session { _ in png }
        defer { session.invalidateAndCancel() }

        let cache = PublicImageCache(directory: dir, session: session, maxMemoryEntries: 2,
                                     maxMemoryBytes: 16 * 1024 * 1024, maxDiskBytes: 16 * 1024 * 1024)
        let a = URL(string: "https://images.example.invalid/sync-a.png")!
        let b = URL(string: "https://images.example.invalid/sync-b.png")!
        let c = URL(string: "https://images.example.invalid/sync-c.png")!

        #expect(cache.cachedImage(for: a, maxPixelSize: 128) == nil)

        _ = try #require(await cache.image(for: a, maxPixelSize: 128))
        let syncA = try #require(cache.cachedImage(for: a, maxPixelSize: 128))
        #expect(syncA.width == 128)
        #expect(syncA.height == 128)
        #expect(cache.cachedImage(for: a, maxPixelSize: 256) == nil)

        let detachedHit = await Task.detached(priority: .utility) {
            cache.cachedImage(for: a, maxPixelSize: 128)?.width
        }.value
        #expect(detachedHit == 128)

        _ = try #require(await cache.image(for: b, maxPixelSize: 128))
        _ = try #require(await cache.image(for: c, maxPixelSize: 128))
        #expect(cache.cachedImage(for: a, maxPixelSize: 128) == nil)
        #expect(cache.cachedImage(for: b, maxPixelSize: 128) != nil)
        #expect(cache.cachedImage(for: c, maxPixelSize: 128) != nil)

        // A synchronous first-frame read also keeps that image recent for async loads.
        #expect(cache.cachedImage(for: b, maxPixelSize: 128) != nil)
        _ = try #require(await cache.image(for: a, maxPixelSize: 128))
        #expect(cache.cachedImage(for: b, maxPixelSize: 128) != nil)
        #expect(cache.cachedImage(for: c, maxPixelSize: 128) == nil)

        await cache.clearMemory()
        #expect(cache.cachedImage(for: a, maxPixelSize: 128) == nil)
        #expect(cache.cachedImage(for: b, maxPixelSize: 128) == nil)
        #expect(cache.cachedImage(for: c, maxPixelSize: 128) == nil)
    }

    @Test func alternatingWritersShareOneImageBudget() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 32, height: 32)
        let session = StubImageProtocol.session { _ in png }
        defer { session.invalidateAndCancel() }
        let first = PublicImageCache(directory: dir, session: session, maxDiskBytes: 2 * png.count)
        let second = PublicImageCache(directory: dir, session: session, maxDiskBytes: 2 * png.count)
        for (index, cache) in [first, second, first].enumerated() {
            let url = URL(string: "https://images.example.invalid/alternate-\(index).png")!
            _ = try #require(await cache.image(for: url, maxPixelSize: 32))
        }
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        #expect(files.filter { $0.pathExtension == "img" }.count == 2)
    }

    @Test func concurrentWritesFinishWithinTheDiskBudget() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 32, height: 32)
        let session = StubImageProtocol.session { _ in png }
        defer { session.invalidateAndCancel() }
        let cache = PublicImageCache(directory: dir, session: session, maxDiskBytes: 2 * png.count)
        await withTaskGroup(of: Bool.self) { group in
            for index in 0..<12 {
                let url = URL(string: "https://images.example.invalid/burst-\(index).png")!
                group.addTask { await cache.image(for: url, maxPixelSize: 32) != nil }
            }
            for await loaded in group { #expect(loaded) }
        }
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        #expect(files.filter { $0.pathExtension == "img" }.count == 2)
    }

    @Test func concurrentRequestsDeduplicateInFlightFetchAndRoundTripThroughDisk() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 256, height: 256)
        let requestCount = Mutex(0)
        let session = StubImageProtocol.session { _ in
            requestCount.withLock { $0 += 1 }
            Thread.sleep(forTimeInterval: 0.05)
            return png
        }
        defer { session.invalidateAndCancel() }

        let cache = PublicImageCache(directory: dir, session: session, maxMemoryEntries: 8,
                                     maxMemoryBytes: 16 * 1024 * 1024, maxDiskBytes: 16 * 1024 * 1024)
        let url = URL(string: "https://images.example.invalid/dedupe.png")!

        let images = await withTaskGroup(of: CGImage?.self) { group in
            for _ in 0..<6 {
                group.addTask {
                    await cache.image(for: url, maxPixelSize: 128)
                }
            }
            var results: [CGImage] = []
            for await image in group {
                if let image { results.append(image) }
            }
            return results
        }
        #expect(images.count == 6)
        #expect(images.allSatisfy { $0.width == 128 && $0.height == 128 })
        #expect(requestCount.withLock { $0 } == 1)
        #expect(cache.cachedImage(for: url, maxPixelSize: 128) != nil)

        await cache.clearMemory()
        #expect(cache.cachedImage(for: url, maxPixelSize: 128) == nil)

        let fromDisk = try #require(await cache.image(for: url, maxPixelSize: 128))
        #expect(fromDisk.width == 128)
        #expect(requestCount.withLock { $0 } == 1)
        #expect(cache.cachedImage(for: url, maxPixelSize: 128) != nil)

        let fresh = PublicImageCache(directory: dir, session: session, maxMemoryEntries: 8,
                                     maxMemoryBytes: 16 * 1024 * 1024, maxDiskBytes: 16 * 1024 * 1024)
        #expect(fresh.cachedImage(for: url, maxPixelSize: 128) == nil)
        let freshDisk = try #require(await fresh.image(for: url, maxPixelSize: 128))
        #expect(freshDisk.width == 128)
        #expect(requestCount.withLock { $0 } == 1)
        #expect(fresh.cachedImage(for: url, maxPixelSize: 128) != nil)
    }

    @Test func framedImageHoldsOnlyThePlacedCropAtCanvasSize() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 200, height: 100, right: CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        let session = StubImageProtocol.session { _ in png }
        defer { session.invalidateAndCancel() }
        let cache = PublicImageCache(directory: dir, session: session)
        let url = URL(string: "https://images.example.invalid/framed.png")!
        let canvas = try #require(PublicPixelSize(CGSize(width: 25, height: 25), scale: 2))
        let sources = Mutex<[CGSize]>([])

        let framed = try #require(await cache.framedImage(for: url, canvas: canvas, framing: "right") { source in
            sources.withLock { $0.append(source) }
            return CGRect(x: -50, y: 0, width: 100, height: 50)
        })
        #expect(sources.withLock { $0 } == [CGSize(width: 200, height: 100)])
        #expect(framed.width == 50 && framed.height == 50)
        #expect(try pixel(of: framed, x: framed.width / 2, y: framed.height / 2) == [255, 0, 0, 255])
        #expect(cache.cachedFramedImage(for: url, canvas: canvas, framing: "right") === framed)
        #expect(cache.cachedFramedImage(for: url, canvas: canvas, framing: "left") == nil)
        #expect(cache.cachedImage(for: url, maxPixelSize: 50) == nil)
    }

    @Test func framedImageBakesItsEdgeFadeAndCachesApartFromTheUnfadedCrop() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 200, height: 100)
        let session = StubImageProtocol.session { _ in png }
        defer { session.invalidateAndCancel() }
        let cache = PublicImageCache(directory: dir, session: session)
        let url = URL(string: "https://images.example.invalid/faded.png")!
        let canvas = try #require(PublicPixelSize(CGSize(width: 40, height: 40), scale: 1))

        let faded = try #require(await cache.framedImage(for: url, canvas: canvas, framing: "fill", fade: .overhang) { _ in
            CGRect(x: 0, y: 0, width: 40, height: 40)
        })
        #expect(try pixel(of: faded, x: 0, y: 0)[3] == 0)
        #expect(try pixel(of: faded, x: 39, y: 39)[3] == 0)
        #expect(try pixel(of: faded, x: 20, y: 12)[3] == 255)
        let foot = try pixel(of: faded, x: 20, y: 29)[3]
        #expect((118...138).contains(foot))
        #expect(cache.cachedFramedImage(for: url, canvas: canvas, framing: "fill", fade: .overhang) === faded)
        #expect(cache.cachedFramedImage(for: url, canvas: canvas, framing: "fill") == nil)

        let plain = try #require(await cache.framedImage(for: url, canvas: canvas, framing: "fill") { _ in
            CGRect(x: 0, y: 0, width: 40, height: 40)
        })
        #expect(try pixel(of: plain, x: 0, y: 0)[3] == 255)
    }

    @Test func pixelSizeRejectsSizesNoBitmapCanHold() {
        #expect(PublicPixelSize(CGSize(width: 118, height: 178), scale: 3) == PublicPixelSize(CGSize(width: 354, height: 534), scale: 1))
        #expect(PublicPixelSize(CGSize(width: CGFloat.infinity, height: 10), scale: 3) == nil)
        #expect(PublicPixelSize(CGSize(width: 10, height: CGFloat.nan), scale: 3) == nil)
        #expect(PublicPixelSize(.zero, scale: 3) == nil)
        #expect(PublicPixelSize(CGSize(width: 2000, height: 10), scale: 3) == nil)
    }

    @Test func coalescesInFlightDownloadAcrossDifferentRequestedPixelSizes() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 512, height: 512)
        let requestCount = Mutex(0)
        let session = StubImageProtocol.session { _ in
            requestCount.withLock { $0 += 1 }
            Thread.sleep(forTimeInterval: 0.05)
            return png
        }
        defer { session.invalidateAndCancel() }

        let cache = PublicImageCache(directory: dir, session: session)
        let url = URL(string: "https://images.example.invalid/multi-size.png")!

        async let small = cache.image(for: url, maxPixelSize: 128)
        async let large = cache.image(for: url, maxPixelSize: 256)
        let smallImg = try #require(await small)
        let largeImg = try #require(await large)

        #expect(smallImg.width == 128 && smallImg.height == 128)
        #expect(largeImg.width == 256 && largeImg.height == 256)
        #expect(requestCount.withLock { $0 } == 1)
    }

    @Test func boundsConcurrentNetworkDownloadsToConfiguredLimit() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 128, height: 128)
        let state = Mutex<(active: Int, peak: Int, total: Int)>((0, 0, 0))
        let session = StubImageProtocol.session { _ in
            state.withLock {
                $0.active += 1
                $0.total += 1
                $0.peak = max($0.peak, $0.active)
            }
            Thread.sleep(forTimeInterval: 0.03)
            state.withLock { $0.active -= 1 }
            return png
        }
        defer { session.invalidateAndCancel() }

        let limit = 4
        let cache = PublicImageCache(
            directory: dir,
            session: session,
            maxMemoryEntries: 64,
            maxMemoryBytes: 32 * 1024 * 1024,
            maxDiskBytes: 32 * 1024 * 1024,
            maxConcurrentDownloads: limit
        )
        let urls = (0..<20).map { URL(string: "https://images.example.invalid/grid-\($0).png")! }

        let count = await withTaskGroup(of: Bool.self) { group in
            for url in urls {
                group.addTask {
                    await cache.image(for: url, maxPixelSize: 64) != nil
                }
            }
            var loaded = 0
            for await ok in group where ok { loaded += 1 }
            return loaded
        }

        let metrics = state.withLock { $0 }
        #expect(count == urls.count)
        #expect(metrics.total == urls.count)
        #expect(metrics.peak <= limit)
        #expect(metrics.peak >= 2)
    }

    @Test func diskCacheEvictsLeastRecentlyReadFileAndExcludesFilesFromBackup() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 256, height: 256)
        let budget = png.count * 2 + 64
        let requests = Mutex<[URL]>([])
        let session = StubImageProtocol.session { url in
            requests.withLock { $0.append(url) }
            return png
        }
        defer { session.invalidateAndCancel() }

        let clock = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
        let cache = PublicImageCache(
            directory: dir,
            session: session,
            maxMemoryEntries: 8,
            maxMemoryBytes: 16 * 1024 * 1024,
            maxDiskBytes: budget,
            now: { clock.withLock { $0 } }
        )
        let a = URL(string: "https://images.example.invalid/lru-a.png")!
        let b = URL(string: "https://images.example.invalid/lru-b.png")!
        let c = URL(string: "https://images.example.invalid/lru-c.png")!

        _ = try #require(await cache.image(for: a, maxPixelSize: 128))
        clock.withLock { $0 = $0.addingTimeInterval(10) }
        _ = try #require(await cache.image(for: b, maxPixelSize: 128))

        let dirValues = try dir.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(dirValues.isExcludedFromBackup == true)
        let initialFiles = try FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isExcludedFromBackupKey]
        )
        #expect(initialFiles.count == 2)
        for file in initialFiles {
            #expect(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        }

        // Clear memory and touch A from disk so B becomes the least-recently-used file.
        await cache.clearMemory()
        clock.withLock { $0 = $0.addingTimeInterval(10) }
        _ = try #require(await cache.image(for: a, maxPixelSize: 128))
        #expect(requests.withLock { $0 } == [a, b])

        clock.withLock { $0 = $0.addingTimeInterval(10) }
        _ = try #require(await cache.image(for: c, maxPixelSize: 128))

        let remainingFiles = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        #expect(remainingFiles.count == 2)

        await cache.clearMemory()
        _ = try #require(await cache.image(for: a, maxPixelSize: 128))
        _ = try #require(await cache.image(for: c, maxPixelSize: 128))
        #expect(requests.withLock { $0 } == [a, b, c])

        // B was evicted from disk so fetching it hits the network again.
        _ = try #require(await cache.image(for: b, maxPixelSize: 128))
        #expect(requests.withLock { $0 } == [a, b, c, b])
    }

    @Test func evictsMemoryCacheOnMemoryWarningAndEnforcesDecodedByteBudget() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 256, height: 256)
        let requests = Mutex<[URL]>([])
        let session = StubImageProtocol.session { url in
            requests.withLock { $0.append(url) }
            return png
        }
        defer { session.invalidateAndCancel() }

        // A 128x128 RGBA image costs 65,536 bytes; an 80 KB budget fits one image, not two.
        let cache = PublicImageCache(
            directory: dir,
            session: session,
            maxMemoryEntries: 16,
            maxMemoryBytes: 80 * 1024,
            maxDiskBytes: 16 * 1024 * 1024
        )
        let center = NotificationCenter()
        let warningName = Notification.Name("PublicImageCacheTests.MemoryWarning")
        cache.installMemoryWarningObserver(center: center, name: warningName)

        let first = URL(string: "https://images.example.invalid/mem-first.png")!
        let second = URL(string: "https://images.example.invalid/mem-second.png")!

        let img1 = try #require(await cache.image(for: first, maxPixelSize: 128))
        #expect(img1.bytesPerRow * img1.height >= 65_536)
        #expect(cache.cachedImage(for: first, maxPixelSize: 128) != nil)

        _ = try #require(await cache.image(for: second, maxPixelSize: 128))
        #expect(cache.cachedImage(for: first, maxPixelSize: 128) == nil)
        #expect(cache.cachedImage(for: second, maxPixelSize: 128) != nil)

        center.post(name: warningName, object: nil)
        #expect(cache.cachedImage(for: second, maxPixelSize: 128) == nil)

        for file in try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            try FileManager.default.removeItem(at: file)
        }
        _ = try #require(await cache.image(for: second, maxPixelSize: 128))
        #expect(requests.withLock { $0 } == [first, second, second])
    }

    @Test func retriesTransientServerErrorsRateLimitsAndTimeouts() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 128, height: 128)
        let attemptsByPath = Mutex<[String: Int]>([:])
        let session = StubImageProtocol.customSession { url in
            let attempt = attemptsByPath.withLock { counts -> Int in
                let next = (counts[url.path] ?? 0) + 1
                counts[url.path] = next
                return next
            }
            switch url.path {
            case "/flaky-503.png":
                if attempt < 3 {
                    return .http(status: 503, headers: ["Content-Type": "text/plain"], data: Data("busy".utf8))
                }
                return .http(status: 200, headers: ["Content-Type": "image/png"], data: png)
            case "/rate-429.png":
                if attempt == 1 {
                    return .http(status: 429, headers: ["Retry-After": "0"], data: Data())
                }
                return .http(status: 200, headers: ["Content-Type": "image/png"], data: png)
            case "/timeout.png":
                if attempt == 1 {
                    return .error(URLError(.timedOut))
                }
                return .http(status: 200, headers: ["Content-Type": "image/png"], data: png)
            default:
                return .http(status: 500, headers: ["Content-Type": "text/plain"], data: Data("err".utf8))
            }
        }
        defer { session.invalidateAndCancel() }

        let cache = PublicImageCache(
            directory: dir,
            session: session,
            maxRetryAttempts: 2,
            retryBaseDelay: 0.005,
            negativeCacheTTL: 60
        )

        let flaky = URL(string: "https://images.example.invalid/flaky-503.png")!
        let rateLimited = URL(string: "https://images.example.invalid/rate-429.png")!
        let timedOut = URL(string: "https://images.example.invalid/timeout.png")!
        let always500 = URL(string: "https://images.example.invalid/always-500.png")!

        #expect(await cache.image(for: flaky, maxPixelSize: 128) != nil)
        #expect(await cache.image(for: rateLimited, maxPixelSize: 128) != nil)
        #expect(await cache.image(for: timedOut, maxPixelSize: 128) != nil)
        #expect(await cache.image(for: always500, maxPixelSize: 128) == nil)

        let counts = attemptsByPath.withLock { $0 }
        #expect(counts["/flaky-503.png"] == 3)
        #expect(counts["/rate-429.png"] == 2)
        #expect(counts["/timeout.png"] == 2)
        #expect(counts["/always-500.png"] == 3)
    }

    @Test func negativeCachesNotFoundUntilTTLExpires() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 128, height: 128)
        let state = Mutex<(attempts: Int, shouldSucceed: Bool)>((0, false))
        let session = StubImageProtocol.customSession { _ in
            let succeed = state.withLock {
                $0.attempts += 1
                return $0.shouldSucceed
            }
            if succeed {
                return .http(status: 200, headers: ["Content-Type": "image/png"], data: png)
            }
            return .http(status: 404, headers: ["Content-Type": "text/html"], data: Data("<html>Not Found</html>".utf8))
        }
        defer { session.invalidateAndCancel() }

        let clock = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
        let cache = PublicImageCache(
            directory: dir,
            session: session,
            maxRetryAttempts: 2,
            retryBaseDelay: 0.001,
            negativeCacheTTL: 60,
            now: { clock.withLock { $0 } }
        )
        let url = URL(string: "https://images.example.invalid/missing-404.png")!

        #expect(await cache.image(for: url, maxPixelSize: 128) == nil)
        #expect(state.withLock { $0.attempts } == 1)

        // Within the 60s negative-cache window, repeated requests skip the network completely.
        clock.withLock { $0 = $0.addingTimeInterval(30) }
        #expect(await cache.image(for: url, maxPixelSize: 128) == nil)
        #expect(state.withLock { $0.attempts } == 1)

        // Once the TTL expires, the cache allows a fresh network fetch.
        state.withLock { $0.shouldSucceed = true }
        clock.withLock { $0 = $0.addingTimeInterval(31) }
        let recovered = try #require(await cache.image(for: url, maxPixelSize: 128))
        #expect(recovered.width == 128)
        #expect(state.withLock { $0.attempts } == 2)
    }

    @Test(arguments: [("30", 30), ("3600", 60)])
    func aServerThatNamesALongWaitIsLeftAloneForUpToAMinute(retryAfter: String, hold: Int) async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 128, height: 128)
        let attempts = Mutex(0)
        let session = StubImageProtocol.customSession { _ in
            let attempt = attempts.withLock { count -> Int in
                count += 1
                return count
            }
            return attempt == 1 ? .http(status: 503, headers: ["Retry-After": retryAfter], data: Data())
                : .http(status: 200, headers: ["Content-Type": "image/png"], data: png)
        }
        defer { session.invalidateAndCancel() }
        let clock = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
        let cache = PublicImageCache(directory: dir, session: session, retryBaseDelay: 0.001,
                                     now: { clock.withLock { $0 } })
        let url = URL(string: "https://images.example.invalid/busy-503.png")!

        #expect(await cache.image(for: url, maxPixelSize: 128) == nil)
        #expect(await cache.retryHold(for: url) == .seconds(hold))
        clock.withLock { $0 = $0.addingTimeInterval(TimeInterval(hold - 1)) }
        #expect(await cache.image(for: url, maxPixelSize: 128) == nil)
        #expect(attempts.withLock { $0 } == 1)

        clock.withLock { $0 = $0.addingTimeInterval(1) }
        #expect(await cache.image(for: url, maxPixelSize: 128) != nil)
        #expect(attempts.withLock { $0 } == 2)
    }

    @Test func rejectsHTMLNonImageAndOversizePayloadsBeforeWritingToDisk() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 256, height: 256)
        let html = Data("<!DOCTYPE html><html><body>Access Denied</body></html>".utf8)
        let requests = Mutex<[String: Int]>([:])
        let session = StubImageProtocol.customSession { url in
            requests.withLock { $0[url.path, default: 0] += 1 }
            switch url.path {
            case "/html-mime.png":
                return .http(status: 200, headers: ["Content-Type": "text/html; charset=utf-8"], data: html)
            case "/spoofed-html.png":
                return .http(status: 200, headers: ["Content-Type": "image/png"], data: html)
            case "/oversize.png":
                return .http(status: 200, headers: ["Content-Type": "image/png"], data: png)
            case "/svg.svg":
                return .http(status: 200, headers: ["Content-Type": "image/svg+xml"], data: Data("<svg></svg>".utf8))
            default:
                return .http(status: 404, headers: [:], data: Data())
            }
        }
        defer { session.invalidateAndCancel() }

        #expect(PublicImageCache.defaultMaxDownloadBytes == 16 * 1024 * 1024)
        #expect(PublicImageCache.defaultMaxDiskBytes == 128 * 1024 * 1024)
        #expect(!PublicImageCache.isValidImagePayload(html))
        #expect(PublicImageCache.isValidImagePayload(png))
        #expect(!PublicImageCache.isValidImagePayload(png, maxBytes: max(1, png.count - 1)))

        let cache = PublicImageCache(
            directory: dir,
            session: session,
            maxDownloadBytes: max(1, png.count - 1),
            retryBaseDelay: 0.001,
            negativeCacheTTL: 60
        )

        let htmlURL = URL(string: "https://images.example.invalid/html-mime.png")!
        let spoofedURL = URL(string: "https://images.example.invalid/spoofed-html.png")!
        let oversizeURL = URL(string: "https://images.example.invalid/oversize.png")!
        let svgURL = URL(string: "https://images.example.invalid/svg.svg")!

        #expect(await cache.image(for: htmlURL, maxPixelSize: 128) == nil)
        #expect(await cache.image(for: spoofedURL, maxPixelSize: 128) == nil)
        #expect(await cache.image(for: oversizeURL, maxPixelSize: 128) == nil)
        #expect(await cache.image(for: svgURL, maxPixelSize: 128) == nil)

        // All rejected payloads are negatively cached and none are written to disk.
        #expect(await cache.image(for: htmlURL, maxPixelSize: 128) == nil)
        #expect(await cache.image(for: spoofedURL, maxPixelSize: 128) == nil)
        #expect(await cache.image(for: oversizeURL, maxPixelSize: 128) == nil)
        let counts = requests.withLock { $0 }
        #expect(counts["/html-mime.png"] == 1)
        #expect(counts["/spoofed-html.png"] == 1)
        #expect(counts["/oversize.png"] == 1)
        #expect(counts["/svg.svg"] == 1)

        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        #expect(files.isEmpty)
    }

    @Test func downsamplingRespectsExactPixelBoundsAndRunsOffMainActor() async throws {
        let landscape = try makePNG(width: 800, height: 400)
        let portrait = try makePNG(width: 300, height: 600)
        let small = try makePNG(width: 64, height: 32)

        let downLandscape = try #require(PublicImageCache.downsample(landscape, maxPixelSize: 200))
        #expect(downLandscape.width == 200 && downLandscape.height == 100)

        let downPortrait = try #require(PublicImageCache.downsample(portrait, maxPixelSize: 150))
        #expect(downPortrait.width == 75 && downPortrait.height == 150)

        let keptSmall = try #require(PublicImageCache.downsample(small, maxPixelSize: 256))
        #expect(keptSmall.width <= 64 && keptSmall.height <= 32)

        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let session = StubImageProtocol.session { _ in landscape }
        defer { session.invalidateAndCancel() }
        let cache = PublicImageCache(directory: dir, session: session)
        let url = URL(string: "https://images.example.invalid/off-main.png")!
        let canvas = try #require(PublicPixelSize(CGSize(width: 100, height: 50), scale: 1))
        let ranOnMain = Mutex<Bool?>(nil)

        let framed = try #require(await cache.framedImage(for: url, canvas: canvas, framing: "bg") { size in
            ranOnMain.withLock { $0 = Thread.isMainThread }
            return CGRect(x: 0, y: 0, width: 100, height: 100 * size.height / size.width)
        })
        #expect(framed.width == 100 && framed.height == 50)
        #expect(ranOnMain.withLock { $0 } == false)
    }

    @Test func parsesTrimmedNumericAndRFC9110HTTPDateRetryAfterHeaders() throws {
        let fixedNow = try Date.ISO8601FormatStyle().parse("2026-12-04T14:41:00Z")

        #expect(PublicImageCache.parseRetryAfter("0", now: fixedNow) == 0)
        #expect(PublicImageCache.parseRetryAfter("  0.25  ", now: fixedNow) == 0.25)
        #expect(PublicImageCache.parseRetryAfter("3", now: fixedNow) == 3)
        #expect(PublicImageCache.parseRetryAfter("-2", now: fixedNow) == nil)
        #expect(PublicImageCache.parseRetryAfter("NaN", now: fixedNow) == nil)
        #expect(PublicImageCache.parseRetryAfter("inf", now: fixedNow) == nil)
        #expect(PublicImageCache.parseRetryAfter("   ", now: fixedNow) == nil)
        #expect(PublicImageCache.parseRetryAfter("not-a-date", now: fixedNow) == nil)

        // IMF-fixdate (RFC 9110), RFC 850, and asctime formats.
        #expect(PublicImageCache.parseRetryAfter("Fri, 04 Dec 2026 14:41:07 GMT", now: fixedNow) == 7)
        #expect(PublicImageCache.parseRetryAfter("Fri, 04 Dec 2026 14:40:00 GMT", now: fixedNow) == 0)
        #expect(PublicImageCache.parseRetryAfter("Friday, 04-Dec-26 14:41:09 GMT", now: fixedNow) == 9)
        #expect(PublicImageCache.parseRetryAfter("Fri Dec  4 14:41:04 2026", now: fixedNow) == 4)
    }

    @Test func retries429WithTrimmedSecondsAndHTTPDateRetryAfterHeaders() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 128, height: 128)
        let fixedNow = try Date.ISO8601FormatStyle().parse("2026-12-04T14:41:00Z")
        let attempts = Mutex(0)
        let session = StubImageProtocol.customSession { _ in
            let current = attempts.withLock { count -> Int in
                count += 1
                return count
            }
            switch current {
            case 1:
                return .http(status: 429, headers: ["Retry-After": "  0.01  "], data: Data())
            case 2:
                // Past HTTP-date clamps to 0s and retries immediately after base backoff.
                return .http(status: 429, headers: ["Retry-After": "Fri, 04 Dec 2026 14:40:55 GMT"], data: Data())
            default:
                return .http(status: 200, headers: ["Content-Type": "image/png"], data: png)
            }
        }
        defer { session.invalidateAndCancel() }

        let cache = PublicImageCache(
            directory: dir,
            session: session,
            maxRetryAttempts: 2,
            retryBaseDelay: 0.005,
            negativeCacheTTL: 60,
            now: { fixedNow }
        )
        let url = URL(string: "https://images.example.invalid/retry-after-http-date.png")!
        let image = try #require(await cache.image(for: url, maxPixelSize: 128))
        #expect(image.width == 128 && image.height == 128)
        #expect(attempts.withLock { $0 } == 3)
    }

    @Test func reinstallingMemoryWarningObserverReplacesPreviousTokenSafely() async throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = try makePNG(width: 128, height: 128)
        let session = StubImageProtocol.session { _ in png }
        defer { session.invalidateAndCancel() }

        let cache = PublicImageCache(directory: dir, session: session)
        let firstCenter = NotificationCenter()
        let secondCenter = NotificationCenter()
        let warningName = Notification.Name("PublicImageCacheTests.ReplacedMemoryWarning")

        cache.installMemoryWarningObserver(center: firstCenter, name: warningName)
        cache.installMemoryWarningObserver(center: secondCenter, name: warningName)

        let url = URL(string: "https://images.example.invalid/reinstalled-warning.png")!
        _ = try #require(await cache.image(for: url, maxPixelSize: 64))
        #expect(cache.cachedImage(for: url, maxPixelSize: 64) != nil)

        // The detached first center must no longer evict cached entries.
        firstCenter.post(name: warningName, object: nil)
        #expect(cache.cachedImage(for: url, maxPixelSize: 64) != nil)

        // The active second center evicts cached entries immediately.
        secondCenter.post(name: warningName, object: nil)
        #expect(cache.cachedImage(for: url, maxPixelSize: 64) == nil)
    }

    private func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "image-cache-\(UUID())", directoryHint: .isDirectory)
    }

    private func pixel(of image: CGImage, x: Int, y: Int) throws -> [UInt8] {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: -CGFloat(x), y: -CGFloat(image.height - 1 - y),
                                       width: CGFloat(image.width), height: CGFloat(image.height)))
        return pixel
    }

    private func makePNG(width: Int, height: Int, right: CGColor? = nil) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: width * 4, space: colorSpace, bitmapInfo: bitmapInfo))
        context.setFillColor(CGColor(srgbRed: 0.2, green: 0.6, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        if let right {
            context.setFillColor(right)
            context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        }
        let cgImage = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, cgImage, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func makeJPEG(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 0.15, green: 0.35, blue: 0.65, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let cgImage = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, cgImage, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
}

nonisolated enum StubResponse: Sendable {
    case http(status: Int, headers: [String: String], data: Data)
    case error(URLError)
}

nonisolated final class StubImageProtocol: URLProtocol, @unchecked Sendable {
    private static let handlers = Mutex<[String: @Sendable (URL) -> StubResponse]>([:])
    private static let tokenHeader = "X-StubImage-Token"
    private let stopped = Mutex(false)

    static func session(handler: @escaping @Sendable (URL) -> Data?) -> URLSession {
        customSession { url in
            guard let data = handler(url) else { return .error(URLError(.cannotFindHost)) }
            return .http(status: 200, headers: ["Content-Type": "image/png"], data: data)
        }
    }

    static func customSession(handler: @escaping @Sendable (URL) -> StubResponse) -> URLSession {
        let token = UUID().uuidString
        handlers.withLock { $0[token] = handler }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubImageProtocol.self]
        config.httpAdditionalHeaders = [tokenHeader: token]
        config.httpMaximumConnectionsPerHost = 16
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let token = request.value(forHTTPHeaderField: Self.tokenHeader),
              let handler = Self.handlers.withLock({ $0[token] })
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = handler(url)
            guard !self.stopped.withLock({ $0 }) else { return }
            switch outcome {
            case .error(let error):
                self.client?.urlProtocol(self, didFailWithError: error)
            case .http(let status, let headers, let data):
                let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!
                self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                if !data.isEmpty {
                    self.client?.urlProtocol(self, didLoad: data)
                }
                self.client?.urlProtocolDidFinishLoading(self)
            }
        }
    }

    override func stopLoading() {
        stopped.withLock { $0 = true }
    }
}
