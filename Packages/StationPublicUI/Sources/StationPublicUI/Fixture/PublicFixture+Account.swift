#if DEBUG
import Foundation
import StationCore
import Synchronization

extension PublicFixtureScene {
    var accountLink: PublicLink {
        switch self {
        case .settings: PublicLink(root: .today, showsSettings: true)
        case .accountSignIn: PublicLink(root: .today, sheet: .accountPage(.signIn))
        case .accountUID: PublicLink(root: .today, sheet: .accountPage(.uid))
        case .accountVerify: PublicLink(root: .today, sheet: .accountPage(.verify))
        default: PublicLink(root: .today, sheet: .account)
        }
    }

    func accountSetup(_ setup: inout PublicFixture.Setup) {
        var sheet = PublicFixture.AccountSetup()
        switch self {
        case .accountMulti:
            sheet.multiAccount = true
        case .accountColdStart, .accountSignIn, .accountUID, .accountOffline:
            setup.account = false
            setup.history = false
            sheet.offline = self == .accountOffline
        case .accountExpired:
            setup.note = "note-signed-out.json"
            setup.earlierRead = .init(hour: 6, minute: 29, battery: 182, fullAt: (12, 17), engagement: 120)
        case .accountVerify:
            setup.gate = .paused(.captchaRequired(retcode: 1034), since: PublicFixture.at(day: 4, hour: 8, minute: 53))
            setup.earlierRead = .init(hour: 8, minute: 53, battery: 174, fullAt: (15, 29), engagement: 400)
        default:
            break
        }
        if setup.account { setup.endgameHistory = .season }
        setup.accountSheet = sheet
    }
}

extension PublicFixture {
    struct AccountSetup {
        var offline = false
        var multiAccount = false
        var notify = PublicNotifySettings(batteryBeforeCap: true, endgameClosing: true, doubleDrops: false,
                                          liveActivity: true)

        static let showcaseRole = GameRole(uid: GameUID(rawValue: "1300002186")!, region: .asia, nickname: "Proxy",
                                           level: 52)
        static let multiPrimaryRole = GameRole(uid: GameUID(rawValue: "1000000082")!, region: .america,
                                               nickname: "kaushreverse", level: 60)
        static let multiEuropeRole = GameRole(uid: GameUID(rawValue: "1500000031")!, region: .europe,
                                              nickname: "kaush_eu", level: 41)
        static let multiSecondRole = GameRole(uid: GameUID(rawValue: "1300000007")!, region: .asia,
                                              nickname: "sixthstreet", level: 52)
        static let multiShowcaseRole = GameRole(uid: GameUID(rawValue: "1000000045")!, region: .america,
                                                nickname: "Belle_main", level: 58)
        static let secondJar = HoYoLABCookieJar(cookieHeader:
            "ltoken_v2=fixture-ltoken-2; ltuid_v2=200000086; cookie_token_v2=fixture-cookie-token-2; account_mid_v2=fixture-mid-2")!
        static let showcaseAt = PublicFixture.at(day: 4, hour: 7, minute: 41)
        static let exportedAt = PublicFixture.at(day: 4, hour: 9, minute: 38)
        static let stats = HoYoLABAccountStats(activeDays: 345, agentsOwned: 36, bangboosOwned: 14, achievements: 355,
                                               shiyuFrontiers: 7, reputation: "Lv. 60")
        static let multiStats = HoYoLABAccountStats(activeDays: 354, agentsOwned: 38, bangboosOwned: 24,
                                                    achievements: 359, shiyuFrontiers: 7, reputation: "Lv. 60")
    }

    static func seedAccount(_ setup: Setup, on archive: inout PublicArchive) throws {
        guard setup.account, let sheet = setup.accountSheet else { return }
        let readAt = setup.earlierRead.map { at(day: 4, hour: $0.hour, minute: $0.minute) } ?? at(day: 4, hour: 6, minute: 0)
        if sheet.multiAccount {
            archive.profiles = PublicProfiles()
            archive.profiles.upsert(AccountSetup.multiPrimaryRole, linkedAccount: jar.accountID)
            archive.profiles.upsert(AccountSetup.multiEuropeRole, linkedAccount: jar.accountID)
            archive.profiles.upsert(AccountSetup.multiSecondRole, linkedAccount: AccountSetup.secondJar.accountID)
            archive.profiles.upsert(AccountSetup.multiShowcaseRole, linkedAccount: nil)
            try archive.profiles.select(AccountSetup.multiPrimaryRole.uid)
            archive.roster.recordStats(AccountSetup.multiStats, for: AccountSetup.multiPrimaryRole.uid, readAt: readAt)
            if let data = FixtureFiles.data("agents-enka.json") {
                let showcase = try EnkaShowcase(response: data, uid: AccountSetup.multiPrimaryRole.uid,
                                                calculator: StatCalculator(tables: .bundled),
                                                fetchedAt: AccountSetup.showcaseAt)
                archive.recordShowcase(showcase, for: AccountSetup.multiPrimaryRole.uid, readAt: AccountSetup.showcaseAt)
            }
            return
        }
        archive.profiles.upsert(AccountSetup.showcaseRole, linkedAccount: nil)
        archive.roster.recordStats(AccountSetup.stats, for: role.uid, readAt: readAt)
        guard let data = FixtureFiles.data("agents-enka.json") else { return }
        let showcase = try EnkaShowcase(response: data, uid: role.uid, calculator: StatCalculator(tables: .bundled),
                                        fetchedAt: AccountSetup.showcaseAt)
        archive.recordShowcase(showcase, for: role.uid, readAt: AccountSetup.showcaseAt)
    }

    static func recordExport(_ setup: Setup, _ archive: PublicArchive, in folder: URL) throws {
        guard setup.account, setup.accountSheet != nil else { return }
        let file = try PublicBackupCodec.export(archive, exportedAt: AccountSetup.exportedAt, timeZone: region.timeZone)
        let drive = URL(filePath: "/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/Ridu Station")
        try DocumentExportBackupAdapter(storeFolder: folder)
            .recordExport(of: file, to: drive.appending(path: file.fileName), at: AccountSetup.exportedAt)
    }

    static func accountRouter(_ setup: Setup) -> @Sendable (URLRequest) -> FixtureReply? {
        let files = router(setup.files)
        guard let sheet = setup.accountSheet else { return files }
        if sheet.offline { return { _ in .failure(.notConnectedToInternet) } }
        return { request in request.url?.host() == "enka.network" ? .file("agents-enka.json") : files(request) }
    }

    static func accountServices(_ setup: Setup) -> (notifier: FixtureNotifier, notify: FixtureNotifySettings) {
        (FixtureNotifier(), FixtureNotifySettings(setup.accountSheet?.notify ?? PublicNotifySettings()))
    }

    nonisolated static let pageBase = URL(string: "https://account.stationpublic.invalid/")!

    static let webPages = PublicWebPages(
        signIn: PublicWebPage(source: .inline(html: page(signInBody), baseURL: pageBase),
                              cookieDomains: ["stationpublic.invalid"]),
        verify: { _ in
            PublicWebPage(source: .inline(html: page(verifyBody), baseURL: pageBase),
                          cookieDomains: ["stationpublic.invalid"])
        })

    nonisolated private static func page(_ body: String) -> String {
        """
        <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
        body { margin: 0; padding: 40px 24px; background: #fff; color: #16181c;
               font: 17px/1.4 -apple-system, sans-serif; }
        h1 { font-size: 26px; margin: 0 0 8px; } p { color: #5f6368; margin: 0 0 28px; }
        .field { border: 1px solid #d9dce1; border-radius: 10px; padding: 14px; margin-bottom: 12px; color: #9aa0a6; }
        button { width: 100%; border: 0; border-radius: 12px; padding: 15px; background: #16181c; color: #fff;
                 font: 600 17px -apple-system, sans-serif; margin-top: 12px; }
        </style></head><body>\(body)</body></html>
        """
    }

    nonisolated private static let signInBody = """
        <h1>Sign in</h1><p>Fixture page on this phone. Nothing here reaches HoYoLAB.</p>
        <div class="field">Email</div><div class="field">Password</div>
        <button id="sign-in" onclick="signIn()">Sign in as the fixture Proxy</button>
        <script>
        function signIn() {
          for (const pair of ["ltoken_v2=fixture-ltoken", "ltuid_v2=200000042", "cookie_token_v2=fixture-cookie-token",
                              "account_mid_v2=fixture-mid"]) {
            document.cookie = pair + "; path=/; secure";
          }
        }
        </script>
        """

    nonisolated private static let verifyBody = """
        <h1>Quick check</h1><p>Fixture puzzle. Tap Done when it's solved.</p>
        <div class="field">Slide the piece into place</div>
        """
}

nonisolated final class FixtureNotifier: PublicNotifier {
    private let answer: PublicNotifyPermission
    private let state = Mutex((asked: 0, scheduled: [PublicNotification]()))

    init(answer: PublicNotifyPermission = .allowed) {
        self.answer = answer
    }

    var scheduled: [PublicNotification] { state.withLock { $0.scheduled } }
    var timesAsked: Int { state.withLock { $0.asked } }

    func permission() async -> PublicNotifyPermission { answer }

    func requestPermission() async -> PublicNotifyPermission {
        state.withLock { $0.asked += 1 }
        return answer
    }

    func replace(with requests: [PublicNotification]) async {
        state.withLock { $0.scheduled = requests }
    }
}

nonisolated final class FixtureNotifySettings: Sendable {
    private let value: Mutex<PublicNotifySettings>

    init(_ settings: PublicNotifySettings) {
        value = Mutex(settings)
    }

    func load() -> PublicNotifySettings { value.withLock { $0 } }

    func save(_ settings: PublicNotifySettings) {
        value.withLock { $0 = settings }
    }
}
#endif
