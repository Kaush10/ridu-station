#if DEBUG || TESTFLIGHT
import Foundation
import StationCore
import SwiftUI
import Synchronization

enum CeremonyLabAccountState: String, CaseIterable {
    case welcome, chooseProxy, captcha, missingRecords, noZenlessAccount, notSignedIn, offline, pageFailed, saveFailed
    case showcaseUID, verifyAccount, privateChronicle

    var title: String {
        switch self {
        case .welcome: "Welcome, Proxy"
        case .chooseProxy: "Choose a Proxy"
        case .captcha: "Quick check, then retry"
        case .missingRecords: "Signed in without records"
        case .noZenlessAccount: "No Zenless account"
        case .notSignedIn: "Not signed in yet"
        case .offline: "Can’t reach HoYoLAB"
        case .pageFailed: "Page didn’t load"
        case .saveFailed: "Session didn’t save"
        case .showcaseUID: "Showcase UID"
        case .verifyAccount: "Verify account"
        case .privateChronicle: "Battle Chronicle is private"
        }
    }

    /// The read error a linked account is paused on.
    var pause: HoYoLABError? {
        switch self {
        case .verifyAccount: .captchaRequired(retcode: 1034)
        case .privateChronicle: .chroniclePrivate(retcode: 10102)
        default: nil
        }
    }

    /// Takes a sign-in page that just loaded to this state, through the events the live page sends.
    func play(on station: PublicStation, attempt: UUID) {
        switch self {
        case .offline: station.advanceSignIn(.pageFailed(attempt, offline: true))
        case .pageFailed: station.advanceSignIn(.pageFailed(attempt, offline: false))
        case .notSignedIn: station.advanceSignIn(.noSession(attempt))
        case .missingRecords: station.advanceSignIn(.accountOnly(attempt))
        default: station.advanceSignIn(.cookies(attempt, CeremonyLabAccountHost.jar))
        }
    }
}

/// The app's own account sheets on a station that exists only for the preview. Present it as sheet content.
struct CeremonyLabAccountReplay: View {
    private let state: CeremonyLabAccountState
    @State private var host: CeremonyLabAccountHost
    @State private var played = false

    init(page: PublicAccountPage) {
        switch page {
        case .signIn: self.init(.chooseProxy)
        case .uid: self.init(.showcaseUID)
        case .verify: self.init(.verifyAccount)
        }
    }

    init(_ state: CeremonyLabAccountState) {
        self.state = state
        _host = State(initialValue: CeremonyLabAccountHost(state))
    }

    var body: some View {
        sheet
            .environment(host.station)
            .environment(\.openURL, OpenURLAction { _ in .handled })
            .onChange(of: host.station.signIn) { _, flow in
                // Only the first page is scripted. After a retry the sample page stays, with its own sign-in button.
                guard !played, case .waiting(let attempt) = flow else { return }
                played = true
                state.play(on: host.station, attempt: attempt)
            }
            .task { await host.prepare() }
    }

    @ViewBuilder private var sheet: some View {
        switch state {
        case .welcome: PublicAccountSheet()
        case .showcaseUID: AccountUIDSheet()
        case .verifyAccount, .privateChronicle: AccountVerifySheet()
        default: AccountSignInSheet()
        }
    }
}

/// Owns a station with a temporary archive, an in-memory vault and no network. The folder goes when the preview does.
final class CeremonyLabAccountHost {
    static let jar = HoYoLABCookieJar(cookieHeader:
        "ltoken_v2=sample; ltuid_v2=200000042; cookie_token_v2=sample; account_mid_v2=sample")!
    private static let role = GameRole(uid: GameUID(rawValue: "1000000042")!, region: .america, nickname: "Proxy",
                                       level: 60)

    let folder = URL.temporaryDirectory.appending(path: "CeremonyLab/\(UUID().uuidString)", directoryHint: .isDirectory)
    private let state: CeremonyLabAccountState
    /// Built when its sheet first draws: SwiftUI makes and drops hosts as the Lab redraws.
    private(set) lazy var station = makeStation()

    init(_ state: CeremonyLabAccountState) {
        self.state = state
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Links the sample account that the verification sheets are paused on.
    func prepare() async {
        guard state.pause != nil, !station.inputs.account.isLinked else { return }
        await station.openArchiveIfNeeded()
        try? station.services.vault.save(Self.jar)
        station.inputs.archive.profiles.upsert(Self.role, linkedAccount: Self.jar.accountID)
        try? station.inputs.archive.profiles.select(Self.role.uid)
        station.resolveAccount(force: true)
    }

    private func makeStation() -> PublicStation {
        let gate = state.pause.map { HoYoLABReadGate.paused($0, since: Date()) } ?? .open
        let station = PublicStation(services: PublicServices(
            storeFolder: folder,
            vault: PublicKeychainVault(storage: CeremonyLabVault(failsWrites: state == .saveFailed)),
            session: CeremonyLabNetwork.session(roleReplies: CeremonyLabNetwork.roleReplies(for: state)),
            now: { Date() }, eventsFeed: CeremonyLabNetwork.site, bannersAPI: CeremonyLabNetwork.site, catalogURL: nil,
            fallbackRegion: .america, loadGate: { _ in gate }, saveGate: { _, _ in }, remoteArt: false,
            notifier: CeremonyLabNotifier(), loadNotify: { PublicNotifySettings() }, saveNotify: { _ in },
            webPages: CeremonyLabNetwork.webPages, cloudKit: .noEntitlement, wikiAPIURL: CeremonyLabNetwork.site,
            liveActivitiesAllowed: { false }))
        // The verification sheet words itself from the gate, which would otherwise arrive with the archive.
        station.inputs.gate = gate
        return station
    }
}

private nonisolated struct CeremonyLabNotifier: PublicNotifier {
    func permission() async -> PublicNotifyPermission { .denied }
    func requestPermission() async -> PublicNotifyPermission { .denied }
    func replace(with requests: [PublicNotification]) async {}
}

private nonisolated final class CeremonyLabVault: SecretStorage {
    private let secrets = Mutex<[String: Data]>([:])
    private let failsWrites: Bool

    init(failsWrites: Bool) {
        self.failsWrites = failsWrites
    }

    func write(_ secret: Data, account: String) throws(HoYoLABVaultError) {
        if failsWrites { throw .keychain(status: -25_308) }
        secrets.withLock { $0[account] = secret }
    }

    func read(account: String) throws(HoYoLABVaultError) -> Data? {
        secrets.withLock { $0[account] }
    }

    func remove(account: String) throws(HoYoLABVaultError) {
        _ = secrets.withLock { $0.removeValue(forKey: account) }
    }

    func accounts() throws(HoYoLABVaultError) -> [String] {
        secrets.withLock { $0.keys.sorted() }
    }
}

/// Answers every request itself: sample Proxies, a sample showcase, and offline for everything else.
private nonisolated final class CeremonyLabNetwork: URLProtocol, @unchecked Sendable {
    static let site = URL(string: "https://ceremony-lab.invalid/")!
    private static let header = "X-Ceremony-Lab"
    private static let queues = Mutex<[String: [String]]>([:])
    private var delay: Timer?

    /// `roleReplies` answer the first role lookups in order. Later lookups find three Proxies.
    static func session(roleReplies: [String]) -> URLSession {
        let id = UUID().uuidString
        queues.withLock { $0[id] = roleReplies }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CeremonyLabNetwork.self]
        configuration.httpAdditionalHeaders = [header: id]
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }

    static func roleReplies(for state: CeremonyLabAccountState) -> [String] {
        switch state {
        case .captcha: [#"{"retcode":1034,"message":"Sample check","data":null}"#]
        case .noZenlessAccount: [roles([])]
        case .saveFailed: [roles([america])]
        default: []
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        // A timer on this loading thread's run loop, so each waiting state stays up long enough to look at.
        let timer = Timer(timeInterval: 0.9, repeats: false) { [weak self] _ in self?.answer() }
        RunLoop.current.add(timer, forMode: .common)
        delay = timer
    }

    override func stopLoading() {
        delay?.invalidate()
    }

    private func answer() {
        guard let url = request.url,
              let body = Self.body(for: url, session: request.value(forHTTPHeaderField: Self.header) ?? ""),
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                             headerFields: ["Content-Type": "application/json"]) else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func body(for url: URL, session: String) -> String? {
        if url.host() == "enka.network" { return showcase }
        guard url.lastPathComponent == "getUserGameRolesByCookie" else { return nil }
        return queues.withLock { queues in
            guard var replies = queues[session], !replies.isEmpty else { return roles([america, europe, asia]) }
            let reply = replies.removeFirst()
            queues[session] = replies
            return reply
        }
    }

    private static let america = role("1000000042", "prod_gf_us", "Proxy", 60)
    private static let europe = role("1500000042", "prod_gf_eu", "Wise", 41)
    private static let asia = role("1300000042", "prod_gf_jp", "Belle", 38)
    private static let showcase =
        #"{"ttl":60,"PlayerInfo":{"SocialDetail":{"ProfileDetail":{"Nickname":"Sample Proxy","Level":60}}}}"#

    private static func role(_ uid: String, _ region: String, _ name: String, _ level: Int) -> String {
        #"{"game_biz":"nap_global","region":"\#(region)","game_uid":"\#(uid)","nickname":"\#(name)","level":\#(level)}"#
    }

    private static func roles(_ rows: [String]) -> String {
        #"{"retcode":0,"message":"OK","data":{"list":[\#(rows.joined(separator: ","))]}}"#
    }

    static let webPages: PublicWebPages = {
        let verify = page("""
            <h1>Quick check</h1><p>Sample puzzle. Tap Done to continue.</p>
            """)
        return PublicWebPages(signIn: page("""
            <h1>Sample sign-in</h1><p>This page is on your phone. HoYoLAB never opens from the Lab.</p>
            <button onclick="for (const name of ['ltoken_v2=sample', 'ltuid_v2=200000042', 'cookie_token_v2=sample',
                'account_mid_v2=sample']) document.cookie = name + '; path=/; secure'">Sign in with sample data</button>
            """), verify: { _ in verify })
    }()

    private static func page(_ body: String) -> PublicWebPage {
        PublicWebPage(source: .inline(html: """
            <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1"><style>
            body { margin: 0; padding: 40px 24px; background: #fff; color: #16181c; font: 17px/1.4 -apple-system; }
            h1 { font-size: 26px; margin: 0 0 8px; } p { color: #5f6368; margin: 0 0 28px; }
            button { width: 100%; border: 0; border-radius: 12px; padding: 15px; background: #16181c; color: #fff;
                     font: 600 17px -apple-system; }
            </style></head><body>\(body)</body></html>
            """, baseURL: site), cookieDomains: ["ceremony-lab.invalid"])
    }
}
#endif
