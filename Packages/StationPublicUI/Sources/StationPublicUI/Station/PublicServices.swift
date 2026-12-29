#if os(iOS)
import ActivityKit
#endif
import Foundation
import StationCore

nonisolated public struct PublicServices: Sendable {
    public let storeFolder: URL
    let legacyFolders: [URL]
    public let vault: PublicKeychainVault
    public let session: URLSession
    public let now: @Sendable () -> Date
    public let eventsFeed: URL
    public let bannersAPI: URL
    public let catalogURL: URL?
    let catalogCacheURL: URL?
    public let fallbackRegion: ServerRegion
    let saveFallbackRegion: @Sendable (ServerRegion) -> Void
    public let companionCacheDirectory: URL
    public let wikiAPIURL: URL
    let prepareCompanionCache: (@Sendable (URL) async -> Void)?
    /// Off in fixtures, so art slots show their drawn stand-ins and nothing loads from a CDN.
    public let remoteArt: Bool
    let loadGate: @Sendable (HoYoLABAccountID) -> HoYoLABReadGate
    let saveGate: @Sendable (HoYoLABReadGate, HoYoLABAccountID) -> Void
    let migrateGate: @Sendable (HoYoLABAccountID) -> Void
    let notifier: any PublicNotifier
    let loadNotify: @Sendable () -> PublicNotifySettings
    let saveNotify: @Sendable (PublicNotifySettings) -> Void
    let liveActivitiesAllowed: @Sendable () -> Bool
    let welcome: PublicWelcomeStore
    let signInCookieDebounce: Duration
    let buildRequestPause: Duration
    let webPages: PublicWebPages
    let diagnostics: StationDiagnosticStore
    let cloudKit: CloudKitBackupAdapter.Capability
    /// Nil where no watch can pair, and in fixtures.
    let watchTransport: @MainActor @Sendable () -> (any WatchSessionTransport)?

    init(storeFolder: URL, vault: PublicKeychainVault, session: URLSession, now: @escaping @Sendable () -> Date,
         eventsFeed: URL, bannersAPI: URL, catalogURL: URL?, fallbackRegion: ServerRegion,
         loadGate: @escaping @Sendable (HoYoLABAccountID) -> HoYoLABReadGate,
         saveGate: @escaping @Sendable (HoYoLABReadGate, HoYoLABAccountID) -> Void,
         migrateGate: @escaping @Sendable (HoYoLABAccountID) -> Void = { _ in },
         remoteArt: Bool = true, notifier: any PublicNotifier = SystemNotifier(),
         loadNotify: @escaping @Sendable () -> PublicNotifySettings = { PublicNotifySettings.load() },
         saveNotify: @escaping @Sendable (PublicNotifySettings) -> Void = { $0.save() },
         webPages: PublicWebPages = .hoyolab, cloudKit: CloudKitBackupAdapter.Capability = .current,
         diagnostics: StationDiagnosticStore = .local,
         legacyFolders: [URL] = [],
         catalogCacheURL: URL? = nil, companionCacheDirectory: URL? = nil,
         wikiAPIURL: URL = PublicBannersFeedClient.apiURL,
         prepareCompanionCache: (@Sendable (URL) async -> Void)? = nil,
         saveFallbackRegion: @escaping @Sendable (ServerRegion) -> Void = { _ in },
         liveActivitiesAllowed: @escaping @Sendable () -> Bool = { true },
         welcome: PublicWelcomeStore = .inMemory(),
         signInCookieDebounce: Duration = .milliseconds(800),
         buildRequestPause: Duration = .milliseconds(200),
         watchTransport: @escaping @MainActor @Sendable () -> (any WatchSessionTransport)? = { nil }) {
        self.storeFolder = storeFolder
        self.legacyFolders = legacyFolders
        self.vault = vault
        self.session = session
        self.now = now
        self.eventsFeed = eventsFeed
        self.bannersAPI = bannersAPI
        self.catalogURL = catalogURL
        self.catalogCacheURL = catalogCacheURL
        self.fallbackRegion = fallbackRegion
        self.saveFallbackRegion = saveFallbackRegion
        self.companionCacheDirectory = companionCacheDirectory
            ?? storeFolder.appending(path: "CompanionCache", directoryHint: .isDirectory)
        self.wikiAPIURL = wikiAPIURL
        self.prepareCompanionCache = prepareCompanionCache
        self.loadGate = loadGate
        self.saveGate = saveGate
        self.migrateGate = migrateGate
        self.remoteArt = remoteArt
        self.notifier = notifier
        self.loadNotify = loadNotify
        self.saveNotify = saveNotify
        self.liveActivitiesAllowed = liveActivitiesAllowed
        self.welcome = welcome
        self.signInCookieDebounce = signInCookieDebounce
        self.buildRequestPause = buildRequestPause
        self.webPages = webPages
        self.cloudKit = cloudKit
        self.diagnostics = diagnostics
        self.watchTransport = watchTransport
    }

    public static func live() -> PublicServices {
        let location = StationPublicStore.location(in: .main)
        let group = location.widgetsCanRead ? StationPublicStore.appGroupIdentifier(in: .main) : nil
        let sharedDefaults = group.flatMap(UserDefaults.init(suiteName:))
        let defaultsBox = SendableUserDefaults(sharedDefaults ?? .standard)
        let preferences: @Sendable () -> UserDefaults = { defaultsBox.defaults }
        if let shared = sharedDefaults {
            StationPublicStore.migratePreferences([PublicNotifySettings.key], from: .standard, to: shared)
            if let legacy = UserDefaults.standard.data(forKey: SavedReadGate.key) {
                if shared.data(forKey: SavedReadGate.key) == nil { shared.set(legacy, forKey: SavedReadGate.key) }
                UserDefaults.standard.removeObject(forKey: SavedReadGate.key)
            }
            if SavedFallbackRegion.load(from: shared) == nil, let region = SavedFallbackRegion.load(from: .standard) {
                SavedFallbackRegion.save(region, to: shared)
            }
        }
        return PublicServices(storeFolder: location.folder,
                       vault: PublicKeychainVault(storage: KeychainSecretStorage()),
                       session: .shared,
                       now: { Date() },
                       eventsFeed: PublicEventsFeedClient.feedURL,
                       bannersAPI: PublicBannersFeedClient.apiURL,
                       catalogURL: PublicCatalog.defaultOTAURL,
                       fallbackRegion: SavedFallbackRegion.load(from: preferences()) ?? .nearest(to: .current),
                       loadGate: { SavedReadGate.load(for: $0, from: preferences()) },
                       saveGate: { SavedReadGate.save($0, for: $1, to: preferences()) },
                       migrateGate: { SavedReadGate.migrate(to: $0, in: preferences()) },
                       loadNotify: { PublicNotifySettings.load(from: preferences()) },
                       saveNotify: { $0.save(to: preferences()) },
                       legacyFolders: location.widgetsCanRead ? StationPublicStore.legacyFolders : [],
                       catalogCacheURL: URL.cachesDirectory.appending(path: "StationCore/public-catalog.plist"),
                       companionCacheDirectory: URL.cachesDirectory.appending(path: "StationCore", directoryHint: .isDirectory),
                       wikiAPIURL: PublicBannersFeedClient.apiURL,
                       saveFallbackRegion: { SavedFallbackRegion.save($0, to: preferences()) },
                       liveActivitiesAllowed: { Self.systemLiveActivitiesAllowed },
                       welcome: .defaults(preferences),
                       watchTransport: { Self.systemWatchTransport })
    }

    public static func savedFallbackRegion(in bundle: Bundle) -> ServerRegion? {
        guard let group = StationPublicStore.appGroupIdentifier(in: bundle), !group.isEmpty,
              let defaults = UserDefaults(suiteName: group) else { return nil }
        return SavedFallbackRegion.load(from: defaults)
    }

    @MainActor private static var systemWatchTransport: (any WatchSessionTransport)? {
        #if os(iOS)
        WCSessionTransport.ifSupported()
        #else
        nil
        #endif
    }

    private static var systemLiveActivitiesAllowed: Bool {
        #if os(iOS)
        ActivityAuthorizationInfo().areActivitiesEnabled
        #else
        true
        #endif
    }
}

nonisolated extension ServerRegion {
    public static func nearest(to zone: TimeZone) -> ServerRegion {
        let offset = zone.secondsFromGMT()
        return allCases.min { abs($0.utcOffsetSeconds - offset) < abs($1.utcOffsetSeconds - offset) } ?? .america
    }
}

nonisolated enum SavedFallbackRegion {
    static let key = "StationPublic.fallbackRegion"

    static func load(from defaults: UserDefaults) -> ServerRegion? {
        defaults.string(forKey: key).flatMap(ServerRegion.init(rawValue:))
    }

    static func save(_ region: ServerRegion, to defaults: UserDefaults) {
        defaults.set(region.rawValue, forKey: key)
    }
}

nonisolated enum SavedReadGate {
    static let key = "StationPublic.readGate"

    static func load(for account: HoYoLABAccountID, from defaults: UserDefaults) -> HoYoLABReadGate {
        guard let data = defaults.data(forKey: key(for: account)),
              let gate = try? JSONDecoder().decode(HoYoLABReadGate.self, from: data) else { return .open }
        return gate
    }

    static func save(_ gate: HoYoLABReadGate, for account: HoYoLABAccountID, to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(gate) else { return }
        defaults.set(data, forKey: key(for: account))
    }

    static func migrate(to account: HoYoLABAccountID, in defaults: UserDefaults) {
        guard let legacy = defaults.data(forKey: key) else { return }
        if defaults.data(forKey: key(for: account)) == nil { defaults.set(legacy, forKey: key(for: account)) }
        defaults.removeObject(forKey: key)
    }

    private static func key(for account: HoYoLABAccountID) -> String {
        key + "." + account.rawValue
    }
}

/// `UserDefaults` is documented thread-safe by Foundation; box it once so `live()` closures avoid re-opening the suite.
nonisolated private final class SendableUserDefaults: @unchecked Sendable {
    let defaults: UserDefaults
    init(_ defaults: UserDefaults) { self.defaults = defaults }
}
