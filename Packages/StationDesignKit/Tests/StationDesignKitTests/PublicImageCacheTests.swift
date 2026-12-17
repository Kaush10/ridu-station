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

        await cache.clearMemory()
        #expect(cache.cachedImage(for: b, maxPixelSize: 128) == nil)
        #expect(cache.cachedImage(for: c, maxPixelSize: 128) == nil)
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

nonisolated private final class StubImageProtocol: URLProtocol, @unchecked Sendable {
    private static let handlers = Mutex<[String: @Sendable (URL) -> Data?]>([:])
    private static let tokenHeader = "X-StubImage-Token"

    static func session(handler: @escaping @Sendable (URL) -> Data?) -> URLSession {
        let token = UUID().uuidString
        handlers.withLock { $0[token] = handler }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubImageProtocol.self]
        config.httpAdditionalHeaders = [tokenHeader: token]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let token = request.value(forHTTPHeaderField: Self.tokenHeader),
              let handler = Self.handlers.withLock({ $0[token] }),
              let data = handler(url)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "image/png"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
