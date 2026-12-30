import CoreGraphics
import Foundation
import Network
import Synchronization
import SwiftUI
import Testing
@testable import StationDesignKit

@MainActor
struct PublicArtRecoveryTests {
    private let url = URL(string: "https://images.example.invalid/recovery.png")!

    @Test(arguments: [StubResponse.error(URLError(.notConnectedToInternet)), .error(URLError(.timedOut)),
                      .error(URLError(.networkConnectionLost)), .error(URLError(.cannotConnectToHost)),
                      .error(URLError(.dnsLookupFailed)), .http(status: 500, headers: [:], data: Data()),
                      .http(status: 429, headers: ["Retry-After": "0"], data: Data())])
    func aFailureThatCanPassIsAskedAgainUntilItDoes(failure: StubResponse) async throws {
        let png = try solidPNG()
        let failing = Mutex(true)
        let stub = Stub(backoff: [.milliseconds(1)]) { _ in
            failing.withLock { $0 } ? failure : .http(status: 200, headers: ["Content-Type": "image/png"], data: png)
        }
        defer { stub.close() }
        let image = await stub.load(url) { failing.withLock { $0 = false } }
        #expect(image != nil)
    }

    @Test(arguments: [StubResponse.http(status: 404, headers: [:], data: Data()),
                      .http(status: 410, headers: [:], data: Data()),
                      .http(status: 200, headers: ["Content-Type": "image/png"], data: Data("not an image".utf8))])
    func aFinalFailureIsAskedOnce(answer: StubResponse) async {
        let requests = Mutex(0)
        let stub = Stub(backoff: [.zero, .zero]) { _ in
            requests.withLock { $0 += 1 }
            return answer
        }
        defer { stub.close() }
        var failures = 0
        #expect(await stub.load(url) { failures += 1 } == nil)
        #expect(failures == 1)
        #expect(requests.withLock { $0 } == 1)
    }

    @Test func retriesStopAfterTheBackoffUntilThereIsAReasonToTryAgain() async throws {
        let recovery = PublicArtRecovery(cache: PublicImageCache(), backoff: [.milliseconds(1), .milliseconds(1)])
        var tries = 0
        let task = Task { await recovery.load(url) { tries += 1; return nil } onFailure: {} }
        try await settles { tries == 3 }
        recovery.retryNow()
        try await settles { tries == 6 }

        let (statuses, network) = AsyncStream.makeStream(of: NWPath.Status.self)
        let watch = Task { await recovery.watch(statuses) }
        // Where the network stood to begin with, and losing it, are no reason to ask.
        for status in [NWPath.Status.satisfied, .unsatisfied] { network.yield(status) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(tries == 6)
        network.yield(.satisfied)
        try await settles { tries == 9 }
        network.finish()
        await watch.value

        task.cancel()
        #expect(await task.value == nil)
        recovery.retryNow()
        try await Task.sleep(for: .milliseconds(100))
        #expect(tries == 9)
    }

    @Test func aReasonToTryAgainDuringAFailingTryIsNotLost() async throws {
        let art = try #require(PublicImageCache.downsample(try solidPNG(), maxPixelSize: 64))
        let recovery = PublicArtRecovery(cache: PublicImageCache(), backoff: [])
        var tries = 0
        let task = Task {
            await recovery.load(url) {
                tries += 1
                if tries == 2 { return art }
                recovery.retryNow()
                return nil
            } onFailure: {}
        }
        try await settles { tries == 2 }
        task.cancel()
    }

    @Test func aFailedCropLeavesTheSourceAvailableToOtherViews() async throws {
        let png = try solidPNG()
        let requests = Mutex(0)
        let stub = Stub(backoff: []) { _ in
            requests.withLock { $0 += 1 }
            return .http(status: 200, headers: ["Content-Type": "image/png"], data: png)
        }
        defer { stub.close() }
        let canvas = try #require(PublicPixelSize(CGSize(width: 40, height: 40), scale: 1))
        for _ in 0..<2 {
            #expect(await stub.cache.framedImage(for: url, canvas: canvas, framing: "crop") { _ in nil } == nil)
        }
        #expect(await stub.cache.image(for: url, maxPixelSize: 64) != nil)
        #expect(requests.withLock { $0 } == 1)
    }

    @Test func cancellationBeforeTheFirstAttemptSkipsTheFetch() async {
        let recovery = PublicArtRecovery(cache: PublicImageCache())
        let load = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await recovery.load({
                Issue.record("Started a cancelled art request")
                return .loaded("art")
            }, onFailure: { Issue.record("Published a cancelled failure") })
        }
        #expect(await load.value == nil)
    }

    @Test func artFromElsewhereIsAskedAgainOnlyWhileItCanStillArrive() async {
        let recovery = PublicArtRecovery(cache: PublicImageCache(), backoff: [.zero, .zero])
        var answers: [PublicArtRecovery.Attempt<String>] = [.failed(), .loaded("art"), .loaded("later")]
        var failures = 0
        #expect(await recovery.load({ answers.removeFirst() }, onFailure: { failures += 1 }) == "art")
        #expect(failures == 1)
        #expect(answers.count == 1)

        answers = [.failed(), .refused, .loaded("later")]
        #expect(await recovery.load({ answers.removeFirst() }, onFailure: { failures += 1 }) == nil)
        #expect(failures == 3)
        #expect(answers.count == 1)
    }

    @Test func aFailedTryLeavesTheServerAloneForItsHold() async {
        let recovery = PublicArtRecovery(cache: PublicImageCache(), backoff: [.zero])
        var answers: [PublicArtRecovery.Attempt<String>] = [.failed(hold: .milliseconds(300)), .loaded("art")]
        let waited = await ContinuousClock().measure {
            #expect(await recovery.load({ answers.removeFirst() }, onFailure: {}) == "art")
        }
        #expect(waited >= .milliseconds(300))
    }

    /// Fails the test unless `condition` turns true, and holds, within a few seconds.
    private func settles(_ condition: () -> Bool) async throws {
        for _ in 0..<300 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(100))
        try #require(condition())
    }

    @MainActor private struct Stub {
        let directory = FileManager.default.temporaryDirectory.appending(path: "art-recovery-\(UUID())")
        let session: URLSession
        let cache: PublicImageCache
        let recovery: PublicArtRecovery

        init(backoff: [Duration], answer: @escaping @Sendable (URL) -> StubResponse) {
            session = StubImageProtocol.customSession(handler: answer)
            cache = PublicImageCache(directory: directory, session: session, retryBaseDelay: 0.001)
            recovery = PublicArtRecovery(cache: cache, backoff: backoff)
        }

        func load(_ url: URL, onFailure: () -> Void) async -> CGImage? {
            await recovery.load(url, fetch: { await cache.image(for: url, maxPixelSize: 64) }, onFailure: onFailure)
        }

        func close() {
            session.invalidateAndCancel()
            try? FileManager.default.removeItem(at: directory)
        }
    }
}

private func solidPNG() throws -> Data {
    let context = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 64 * 4,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(srgbRed: 230 / 255, green: 40 / 255, blue: 30 / 255, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
    let image = try #require(context.makeImage())
    return try #require(PublicImageCache.pngData(from: image))
}

#if os(macOS)
/// Art on screen loads through the shared cache, so these stub the shared session for one host.
@MainActor
@Suite(.serialized)
struct ArtOnScreenRecoveryTests {
    @Test func retryingMissingArtDoesNotRepeatARejectedPlacement() async throws {
        let png = try solidPNG()
        let url = ArtHostStub.url { .success(png) }
        let size = CGSize(width: 40, height: 40)
        let placements = Mutex(0)
        let screen = Screen(PublicFramedImage(url, framing: "missing", knownSize: size) { _, _ in
            placements.withLock { $0 += 1 }
            return nil
        } placeholder: { Color.clear }, size: size)
        defer { screen.close() }
        try #require(try await screen.settles { placements.withLock { $0 } == 1 })
        PublicArtRecovery.shared.retryNow()
        try await Task.sleep(for: .milliseconds(200))
        #expect(placements.withLock { $0 } == 1)
    }

    @Test func artThatFailedOfflineAppearsWithoutLeavingTheScreen() async throws {
        let png = try solidPNG()
        let online = Mutex(false)
        let url = ArtHostStub.url {
            online.withLock { $0 } ? .success(png) : .failure(URLError(.notConnectedToInternet))
        }
        let size = CGSize(width: 40, height: 40)
        let screen = Screen(HStack(spacing: 0) {
            PublicRemoteImage(url, knownSize: size) { Color.clear }
            PublicRemoteImage(url) { Color.clear }.frame(width: 41, height: 40)
            PublicFramedImage(url, framing: "rest", knownSize: size) { _, frame in
                CGRect(origin: .zero, size: frame)
            } placeholder: { Color.clear }
            PublicFramedImage(url, framing: "live", live: true, knownSize: size) { _, frame in
                CGRect(origin: .zero, size: frame)
            } placeholder: { Color.clear }
        }, size: CGSize(width: 161, height: 40))
        defer { screen.close() }
        #expect(try await screen.settles { ArtHostStub.attempts(url) > 0 })
        // Long enough for all four to have failed.
        try await Task.sleep(for: .milliseconds(300))
        #expect(try screen.red(at: [20, 60, 101, 141]) == [false, false, false, false])
        online.withLock { $0 = true }
        #expect(try await screen.settles { try screen.red(at: [20, 60, 101, 141]) == [true, true, true, true] })
    }

    @Test func missingArtKeepsItsPlaceholderWhenItsFrameStartsToMove() async throws {
        let answers = Mutex(true)
        let url = ArtHostStub.url {
            answers.withLock { $0 } ? .failure(URLError(.notConnectedToInternet)) : nil
        }
        let size = CGSize(width: 40, height: 40)
        func art(live: Bool) -> some View {
            PublicFramedImage(url, framing: "card", live: live, knownSize: size) { _, frame in
                CGRect(origin: .zero, size: frame)
            } placeholder: { Color(red: 230 / 255, green: 40 / 255, blue: 30 / 255) }
        }
        let screen = Screen(art(live: false), size: size)
        defer { screen.close() }
        #expect(try await screen.settles { try screen.red(at: [20]) == [true] })
        answers.withLock { $0 = false }
        let tries = ArtHostStub.attempts(url)
        screen.show(art(live: true))
        #expect(try await screen.settles { ArtHostStub.attempts(url) > tries })
        #expect(try screen.red(at: [20]) == [true])
    }

    @Test func goingBackToArtThatFailedShowsItLoadingAgain() async throws {
        let png = try solidPNG()
        let answers = Mutex(false)
        let flaky = ArtHostStub.url {
            // The second visit never answers, so it stays loading.
            answers.withLock { $0 } ? nil : .failure(URLError(.notConnectedToInternet))
        }
        let steady = ArtHostStub.url { .success(png) }
        _ = try #require(await PublicImageCache.shared.image(for: steady, maxPixelSize: 64))
        let pending = Mutex(-1)
        func art(_ url: URL) -> some View {
            PublicRemoteImage(url, knownSize: CGSize(width: 40, height: 40)) { Color.clear }
                .environment(\.displayScale, 1)
                .onPreferenceChange(PublicRemoteImagePending.self) { count in pending.withLock { $0 = count } }
        }
        let screen = Screen(art(flaky), size: CGSize(width: 40, height: 40))
        defer { screen.close() }
        #expect(try await screen.settles { ArtHostStub.attempts(flaky) > 0 && pending.withLock { $0 } == 0 })
        screen.show(art(steady))
        #expect(try await screen.settles { try screen.red(at: [20]) == [true] })
        answers.withLock { $0 = true }
        screen.show(art(flaky))
        #expect(try await screen.settles { pending.withLock { $0 } == 1 })
    }

    @MainActor private final class Screen {
        private let host: NSHostingView<AnyView>
        private let window: NSWindow

        init(_ view: some View, size: CGSize) {
            _ = NSApplication.shared
            host = NSHostingView(rootView: AnyView(view))
            window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless,
                              backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
        }

        func show(_ view: some View) { host.rootView = AnyView(view) }

        func close() { window.contentView = nil }

        func red(at points: [CGFloat]) throws -> [Bool] {
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            return try points.map { x in
                let color = try #require(bitmap.colorAt(x: Int(x / host.bounds.width * CGFloat(bitmap.pixelsWide)),
                                                        y: bitmap.pixelsHigh / 2))
                return color.alphaComponent > 0.99 && color.redComponent > 0.8 && color.blueComponent < 0.3
            }
        }

        func settles(_ condition: () throws -> Bool) async throws -> Bool {
            for _ in 0..<120 {
                host.layoutSubtreeIfNeeded()
                if try condition() { return true }
                try await Task.sleep(for: .milliseconds(50))
            }
            return false
        }
    }
}

/// Answers `URLSession.shared` for one made-up host and leaves every other request alone.
nonisolated private final class ArtHostStub: URLProtocol, @unchecked Sendable {
    typealias Answer = @Sendable () -> Result<Data, URLError>?

    private static let host = "art-recovery.example.invalid"
    private static let routes = Mutex<[URL: (attempts: Int, answer: Answer)]>([:])
    private static let registered: Bool = URLProtocol.registerClass(ArtHostStub.self)

    /// A new address whose requests get `answer`. Nil leaves the request open.
    static func url(_ answer: @escaping Answer) -> URL {
        _ = registered
        let url = URL(string: "https://\(host)/\(UUID().uuidString).png")!
        routes.withLock { $0[url] = (0, answer) }
        return url
    }

    static func attempts(_ url: URL) -> Int { routes.withLock { $0[url]?.attempts ?? 0 } }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host() == host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let route = Self.routes.withLock { routes in
            routes[url]?.attempts += 1
            return routes[url]
        }
        guard let answer = route?.answer() else { return }
        switch answer {
        case .success(let data):
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                           headerFields: ["Content-Type": "image/png"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let error):
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
#endif
