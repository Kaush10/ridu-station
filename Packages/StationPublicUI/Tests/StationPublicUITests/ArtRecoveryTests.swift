import CoreGraphics
import Foundation
import ImageIO
import StationCore
import StationDesignKit
import SwiftUI
import Synchronization
import Testing
import UniformTypeIdentifiers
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
        let station = try await openScene(.agents)
        await station.readAgents()
        station.inputs.remoteArt = true
        station.inputs.catalog = try offlineCatalog(station.inputs.catalog)
        let id = AgentID(1311)
        let engine = try #require(BuildBoard(station.inputs, agent: id)?.engine?.art)
        let art = try OfflineArt(at: engine)
        defer { art.close() }

        // Only the render puts the engine's icon on the card, so magenta in the preview means the image was drawn again.
        let screen = Screen(ShareSheet(agent: id).environment(station).environment(PublicNavigation()))
        defer { screen.close() }
        try await settles { art.requests > 0 }
        try await Task.sleep(for: .milliseconds(500))
        #expect(try screen.magentaPixels() == 0)
        art.goOnline()
        try await settles { try screen.magentaPixels() > 100 }
    }

    @Test func aTicketThatFailedOfflineArrivesWhileTodayStaysOpen() async throws {
        let pass = try #require(TodayPass(in: try await openScene(.todayPass).inputs))
        let ticket = InterKnotTicketCatalog.ticket(for: pass.projection.today)
        let wiki = OfflineWiki([ticket.sourceImage.path(): try InterKnotTicketDecodeTests.syntheticOriginal(
            for: ticket, body: [255, 0, 255, 255])])
        defer { wiki.close() }
        let screen = Screen(try deck(pass, on: wiki))
        defer { screen.close() }
        try await settles { !wiki.requests.isEmpty }
        try await Task.sleep(for: .milliseconds(500))
        #expect(try screen.magentaPixels() == 0)
        wiki.goOnline()
        try await settles { try screen.magentaPixels() > 1000 }
    }

    /// The deck gets the next day's ticket ready once it gives up on this one.
    @Test func aTicketTheWikiLacksIsAskedForOnceAndTheNextOneFollows() async throws {
        let pass = try #require(TodayPass(in: try await openScene(.todayPass).inputs))
        let today = pass.projection.today
        let file = { InterKnotTicketCatalog.ticket(for: $0).sourceImage.path() }
        let wiki = OfflineWiki([:], online: true)
        defer { wiki.close() }
        let screen = Screen(try deck(pass, on: wiki))
        defer { screen.close() }
        try await settles { wiki.requests.contains(file(today.adding(days: 1))) }
        #expect(wiki.requests.filter { $0 == file(today) }.count == 1)
    }

    private func deck(_ pass: TodayPass, on wiki: OfflineWiki) throws -> some View {
        let choice = TodayDeckChoice(defaults: nil)
        choice.choose(.pass)
        return TodayBroadcastDeck(channels: [], battery: nil, pass: pass, now: pass.nextReset, choice: choice) {}
            .environment(try InterKnotTicketDecodeTests.makeStation(wiki.session))
            .environment(PublicNavigation())
    }

    @Test func anAnimatedDiscThatFailedOfflineArrivesWhileItsSheetStaysOpen() async throws {
        let engine = try #require(PublicCatalog.bundled.wEngine(14137))
        let page = #"{"list":[{"key":"Interface Animation","img":"https://act-upload.hoyoverse.com/disc.gif"}]}"#
        let gallery = ["page": ["modules": [["components": [["component_id": "gallery_character", "data": page]]]]]]
        let list: [String: Any] = ["list": [["entry_page_id": "1", "name": engine.name]], "total": "1"]
        func envelope(_ data: Any) throws -> Data {
            try JSONSerialization.data(withJSONObject: ["retcode": 0, "data": data])
        }
        let wiki = OfflineWiki(["/hoyowiki/zzz/wapi/get_entry_page_list": try envelope(list),
                                "/hoyowiki/zzz/wapi/entry_page": try envelope(gallery),
                                "/disc.gif": try magentaImage(as: .gif)])
        defer { wiki.close() }
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        // The item icon is missing for good, so magenta can only be the disc.
        let icon = URL(string: "https://\(OfflineArtProtocol.host)/\(UUID().uuidString).png")
        let screen = Screen(WEngineDiscArt(engine: engine, fallback: icon, name: engine.name,
                                           artwork: CodexArtwork(cacheDirectory: folder, session: wiki.session)))
        defer { screen.close() }
        try await settles { !wiki.requests.isEmpty }
        try await Task.sleep(for: .milliseconds(500))
        #expect(try screen.magentaPixels() == 0)
        wiki.goOnline()
        try await settles { try screen.magentaPixels() > 1000 }
    }

    @Test func aLiveActivityPortraitThatFailedOfflineIsSavedOnceItLoads() async throws {
        let station = try await openScene(.today)
        await station.publishWidgetFacts()
        let trial = try #require(station.widgetSnapshot?.selected?.endgame?.assault?.runs?.first)
        let name = try #require(trial.name)
        let catalog = try offlineCatalog(station.inputs.catalog)
        let art = try OfflineArt(at: try #require(catalog.bossPortrait(named: name)))
        defer { art.close() }
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = WidgetLibrary(folder: folder)
        let preparing = Task { await library.preparePortrait(for: trial, in: catalog) }
        defer { preparing.cancel() }
        try await settles { art.requests > 0 }
        try await Task.sleep(for: .milliseconds(200))
        #expect(library.livePortrait(for: trial) == nil)
        art.goOnline()
        try await settles { library.livePortrait(for: trial) != nil }
    }

    /// Every picture moves to the stubbed host, so none of them reaches the network.
    private func offlineCatalog(_ catalog: PublicCatalog) throws -> PublicCatalog {
        let host = "https://\(OfflineArtProtocol.host)/\(UUID().uuidString)/"
        let json = String(decoding: try JSONEncoder().encode(catalog), as: UTF8.self)
            .replacing("\\/", with: "/").replacing("https://", with: host)
        return try JSONDecoder().decode(PublicCatalog.self, from: Data(json.utf8))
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

private func magentaImage(as type: UTType) throws -> Data {
    let context = try #require(CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(red: 1, green: 0, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
    let data = NSMutableData()
    let output = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(output, try #require(context.makeImage()), nil)
    try #require(CGImageDestinationFinalize(output))
    return data as Data
}

/// A wiki session with no connection until `goOnline`. It then answers the given paths and has nothing else.
private struct OfflineWiki {
    private struct State {
        var online: Bool
        var requests: [String] = []
    }

    private final class Answers: Sendable {
        let state: Mutex<State>

        init(online: Bool) { state = Mutex(State(online: online)) }
    }

    let session: URLSession
    private let answers: Answers

    init(_ files: [String: Data], online: Bool = false) {
        let answers = Answers(online: online)
        self.answers = answers
        session = PublicFixtureProtocol.session { request in
            let path = request.url?.path() ?? ""
            let online = answers.state.withLock { state in
                state.requests.append(path)
                return state.online
            }
            guard online else { return .failure(.notConnectedToInternet) }
            return files[path].map { .data($0) } ?? .status(404)
        }
    }

    var requests: [String] { answers.state.withLock { $0.requests } }

    func goOnline() {
        answers.state.withLock { $0.online = true }
        PublicArtRecovery.shared.retryNow()
    }

    func close() { session.invalidateAndCancel() }
}

/// One magenta picture on a made-up host that has no connection until `goOnline`. The host's other addresses are missing.
private struct OfflineArt {
    let url: URL

    init(at url: URL = URL(string: "https://\(OfflineArtProtocol.host)/\(UUID().uuidString).png")!) throws {
        self.url = url
        let png = try magentaImage(as: .png)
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

    static let host = "art-recovery.example.invalid"
    static let state = Mutex(State())

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host() == host }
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
