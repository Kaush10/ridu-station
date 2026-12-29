import CoreGraphics
import Foundation
import StationCore
import StationDesignKit
import SwiftUI
import Synchronization
import Testing
@testable import StationPublicUI

@Suite(.serialized)
struct ArtRecoveryTests {
    @Test(arguments: ["resumed", "refresh", "retryReads"])
    func comingForwardOrRefreshingAsksForMissingArtAtOnce(path: String) async throws {
        let station = try await openScene(.today)
        let url = URL(string: "https://art-recovery.example.invalid/\(UUID().uuidString).png")!
        var tries = 0
        let load = Task { await PublicArtRecovery.shared.load(url) { tries += 1; return nil } onFailure: {} }
        defer { load.cancel() }
        try await settles { tries > 0 }
        try await Task.sleep(for: .milliseconds(100))
        let before = tries
        let hook = Task {
            switch path {
            case "resumed": await station.resumed()
            case "refresh": await station.refresh()
            default: await station.retryReads()
            }
        }
        // Left alone, the first retry comes after two seconds.
        try await settles(within: .seconds(1)) { tries > before }
        await hook.value
    }

    @Test func aWEngineIconThatFailedOfflineArrivesWhileItsDiscIsOnScreen() async throws {
        let art = try OfflineArt()
        defer { art.close() }
        let pixels = PublicImageCache.bucketedPixelSize(CGSize(width: 160, height: 160), scale: 1)
        let screen = Screen(WEngineDiscArt(engine: nil, fallback: art.url, name: "Test"))
        defer { screen.close() }
        try await settles { art.requests > 0 }
        try await Task.sleep(for: .milliseconds(200))
        art.goOnline()
        try await settles { PublicImageCache.shared.cachedImage(for: art.url, maxPixelSize: pixels) != nil }
    }

    @Test func artTheShareCardWentWithoutIsDrawnOnceItArrives() async throws {
        let art = try OfflineArt()
        defer { art.close() }
        let station = try await openScene(.agents)
        await station.readAgents()
        station.inputs.remoteArt = true
        let id = AgentID(1311)
        let engine = try #require(BuildBoard(station.inputs, agent: id)?.engine?.art)
        let catalog = station.inputs.catalog
        let engines = try catalog.wEngines.map { item in
            guard item.icon == engine else { return item }
            var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as? [String: Any])
            fields["icon"] = art.url.absoluteString
            return try JSONDecoder().decode(CatalogWEngine.self, from: JSONSerialization.data(withJSONObject: fields))
        }
        station.inputs.catalog = try PublicCatalog(generatedAt: catalog.generatedAt, agents: catalog.agents, wEngines: engines,
                                                   bangboos: catalog.bangboos, discSets: catalog.discSets,
                                                   coming: catalog.coming, codes: catalog.codes)
        try #require(BuildBoard(station.inputs, agent: id)?.engine?.art == art.url)

        // Only the render puts the engine's icon on the card, so magenta in the preview means the image was drawn again.
        let screen = Screen(ShareSheet(agent: id).environment(station).environment(PublicNavigation()))
        defer { screen.close() }
        try await settles { art.requests > 0 }
        try await Task.sleep(for: .milliseconds(500))
        #expect(try screen.magentaPixels() == 0)
        art.goOnline()
        try await settles { try screen.magentaPixels() > 100 }
    }

    private func settles(within limit: Duration = .seconds(5), _ condition: () throws -> Bool) async throws {
        let deadline = ContinuousClock.now + limit
        while try !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        try #require(try condition())
    }
}

/// A view on screen at 1× in an active scene.
private struct Screen {
    #if os(iOS)
    private let window: UIWindow
    #else
    private let window: NSWindow
    #endif

    init(_ view: some View) {
        let root = view.environment(\.scenePhase, .active).environment(\.displayScale, 1)
        let size = CGSize(width: 390, height: 800)
        #if os(iOS)
        window = makeHostedWindow(rootView: root, size: size)
        #else
        _ = NSApplication.shared
        window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered,
                          defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: root)
        window.contentView?.layoutSubtreeIfNeeded()
        #endif
    }

    func close() {
        #if os(iOS)
        window.rootViewController = nil
        window.isHidden = true
        #else
        window.contentView = nil
        #endif
    }

    func magentaPixels() throws -> Int {
        #if os(iOS)
        window.layoutIfNeeded()
        let image = try renderedFrame(of: window)
        #else
        let view = try #require(window.contentView)
        view.layoutSubtreeIfNeeded()
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let image = try #require(bitmap.cgImage)
        #endif
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
                                             bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return stride(from: 0, to: bytes.count, by: 4).count { bytes[$0] > 200 && bytes[$0 + 1] < 60 && bytes[$0 + 2] > 200 }
    }
}

/// One magenta picture on a shared session that has no connection until `goOnline`. Every other address is missing.
private struct OfflineArt {
    let url = URL(string: "https://art-recovery.example.invalid/\(UUID().uuidString).png")!

    init() throws {
        let context = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 1, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let image = try #require(context.makeImage())
        let png = try #require(PublicImageCache.pngData(from: image))
        OfflineArtProtocol.state.withLock { $0 = .init(url: url, png: png) }
        URLProtocol.registerClass(OfflineArtProtocol.self)
    }

    var requests: Int { OfflineArtProtocol.state.withLock { $0.requests } }

    func goOnline() {
        OfflineArtProtocol.state.withLock { $0.online = true }
        PublicArtRecovery.shared.retryNow()
    }

    func close() { URLProtocol.unregisterClass(OfflineArtProtocol.self) }
}

nonisolated private final class OfflineArtProtocol: URLProtocol, @unchecked Sendable {
    struct State {
        var url: URL?
        var png = Data()
        var online = false
        var requests = 0
    }

    static let state = Mutex(State())

    override class func canInit(with request: URLRequest) -> Bool { request.url?.scheme == "https" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let (status, png) = Self.state.withLock { state -> (Int?, Data) in
            guard url == state.url else { return (404, Data()) }
            state.requests += 1
            return state.online ? (200, state.png) : (nil, Data())
        }
        guard let status, let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                                         headerFields: ["Content-Type": "image/png"]) else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: png)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
