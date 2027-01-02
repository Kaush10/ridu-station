import Foundation
import Observation
import StationCore
import StationDesignKit

/// How far the first launch has come. The launch hatch opens only onto a first screen that is complete, so it never
/// rearranges under the user: at once from the launch cache when that holds everything Today's first screen shows,
/// otherwise once the feeds and the linked account's HoYoLAB reads (the pass, the battery and the check-in card) have
/// landed or failed.
nonisolated public enum PublicLaunchReadiness: Hashable, Sendable {
    /// The archive is opening or the launch reads are still out.
    case booting
    /// The archive and the launch cache hold the whole first screen. The reads update it in place.
    case cachedReady
    /// Every launch read landed.
    case liveReady
    /// The launch reads ran without a network: Today draws from cached and bundled data.
    case offlineReady

    public var isReady: Bool { self != .booting }

    /// Once every launch read has landed or failed.
    static func settled(offline: Bool) -> PublicLaunchReadiness {
        offline ? .offlineReady : .liveReady
    }
}

/// The cold launch's real stages, for the hatch's progress readout: the archive (the cache), the feeds and the
/// account's HoYoLAB refresh (the sync), then the check-in read. A stage that failed still counts as resolved.
nonisolated public struct PublicLaunchProgress: Hashable, Sendable {
    public var cache = false
    public var feeds = false
    public var refresh = false
    public var checkIn = false
    /// Without a linked account there is no HoYoLAB refresh or check-in to wait for.
    public var linked = true
    /// Today has laid out its first screen from everything the readiness promised, art included. The launch hatch
    /// opens only after this, never on readiness alone.
    public var drawn = false

    public init() {}

    public var sync: Bool { feeds && (refresh || !linked) }
    /// How many stages the readout shows: cache and sync, plus the check-in for a linked account.
    public var steps: Int { linked ? 3 : 2 }
    /// How many of them are in, in order.
    public var done: Int {
        guard cache else { return 0 }
        guard sync else { return 1 }
        return linked && !checkIn ? 2 : steps
    }
}

nonisolated public enum CheckInAction: Hashable, Sendable {
    case idle
    case signing
    case failed(HoYoLABError)
}

@Observable
public final class PublicStation {
    private struct OpenedArchive: Sendable {
        let store: StationPublicStore
        let archive: PublicArchive
        let sessions: [HoYoLABAccountID: HoYoLABCookieJar]
    }

    public internal(set) var inputs: PublicInputs
    public private(set) var checkInAction = CheckInAction.idle
    public private(set) var launchReadiness = PublicLaunchReadiness.booting
    public private(set) var launchProgress = PublicLaunchProgress()
    /// Settled as soon as the archive opens, without waiting for a feed or HoYoLAB.
    public private(set) var welcomeState = PublicWelcomeState.loading
    #if DEBUG || TESTFLIGHT
    /// The launch hatch hears each readiness and progress change the moment it happens, not on SwiftUI's next pass:
    /// on a cold launch that pass waits behind Today's first layout.
    @ObservationIgnored public var onLaunchChange: ((PublicLaunchReadiness, PublicLaunchProgress) -> Void)?
    /// The sections Today drew in the pass that proved its first screen, for the launch logs and the UI tests.
    @ObservationIgnored public private(set) var launchSections: [String] = []
    #endif
    /// The last write that failed, or the archive that could not open: then nothing is read from or written to disk.
    public internal(set) var writeError: StationPublicStoreError?

    /// The snapshot the widgets read, as the store last wrote it; nil until the first write or without a store.
    public internal(set) var widgetSnapshot: PublicWidgetSnapshot?
    var pullImport = PullImportFlow.idle
    var pullSyncReceipt: PullSyncReceipt?
    var isSavingPullImport = false
    public internal(set) var signIn = PublicSignIn.idle
    public internal(set) var uidLookup = PublicUIDLookup.editing
    public internal(set) var backupImport = PublicBackupImport.idle
    public internal(set) var backupExportIssue: PublicBackupExportIssue?
    public let watchBridge: WatchCompanionBridge

    @ObservationIgnored lazy var enkaTables = EnkaTableLoader(cacheDirectory: services.companionCacheDirectory)
    @ObservationIgnored let services: PublicServices
    @ObservationIgnored private(set) var store: StationPublicStore?
    @ObservationIgnored private var opening: Task<Result<OpenedArchive, StationPublicStoreError>, Never>?
    @ObservationIgnored private let catalogStore: Task<PublicCatalogStore, Never>
    @ObservationIgnored private var jar: HoYoLABCookieJar?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var refreshedAt: Date?
    @ObservationIgnored private var lastHoYoLABReadAt: Date?
    @ObservationIgnored let redeemQueue = EventsRedeemQueue()
    @ObservationIgnored private(set) var accountRevision = UUID()
    /// When a code last went to HoYoLAB or came back. It outlives account changes: the cooldown is HoYoLAB's, not ours.
    @ObservationIgnored private(set) var lastRedemptionRequest: ContinuousClock.Instant?
    private struct RedemptionAttempt: Hashable {
        let uid: GameUID
        let code: CodeRedemption.Code
    }
    @ObservationIgnored private var pendingRedemptions: Set<RedemptionAttempt> = []
    @ObservationIgnored private var gateRevision: UInt64 = 0
    @ObservationIgnored private var hoYoLABRefresh: (id: UUID, task: Task<Void, Never>, inBackground: Bool)?
    @ObservationIgnored var cancelPendingBackgroundRefresh: (() -> Void)?
    @ObservationIgnored private var activityBackfill: Task<Void, Never>?
    @ObservationIgnored var backupReadRevision = UUID()
    @ObservationIgnored var uidLookupRevision = UUID()
    @ObservationIgnored private var feedRevision = UUID()
    @ObservationIgnored var regionRevision = UUID()
    @ObservationIgnored private var catalogRefresh: Task<Void, Never>?
    @ObservationIgnored var assaultBriefsTask: Task<Void, Never>?
    @ObservationIgnored var companionDetailTasks: [CompanionDetailLoadKey: Task<Void, Never>] = [:]
    var authenticatedUIDs: [GameUID] = []
    var isChangingAccount = false
    var accountChangeError: StationPublicStoreError?
    @ObservationIgnored var cookieGate = PublicSignInCookieGate()
    @ObservationIgnored var cookieDebounceTask: Task<Void, Never>?
    @ObservationIgnored var pendingVerifyJar: HoYoLABCookieJar?
    public internal(set) var liveActivitySystemAllowed: Bool
    public internal(set) var notifyPermission = PublicNotifyPermission.unknown
    public internal(set) var backupFacts = PublicBackupFacts()
    public internal(set) var quarantinedArchive: URL?
    var diagnosticExport: String?
    @ObservationIgnored var pullImportTask: Task<Void, Never>?
    @ObservationIgnored var scheduledNotifications: [PublicNotification]?
    @ObservationIgnored var cachedGates: [HoYoLABAccountID: HoYoLABReadGate] = [:]
    @ObservationIgnored var cachedGatesRevision: UInt64 = 0
    @ObservationIgnored let widgetFactsMemo = WidgetFactsMemo()
    @ObservationIgnored private(set) var todayBoardMemo = TodayBoard.Memo()
    @ObservationIgnored private let todayScreenMemo = TodayScreenProjection.Memo()
    @ObservationIgnored private let publicActivityMemo = PublicActivity.Memo()
    @ObservationIgnored private(set) var codexBoardMemo = StationLiveMemo<CodexBoard.Input, CodexBoard.Projection>()
    @ObservationIgnored private(set) var agentsBoardMemo = StationLiveMemo<AgentsBoard.Input, AgentsBoard>()
    @ObservationIgnored private let agentsGradeCache = AgentsBoard.GradeCache()
    @ObservationIgnored private(set) var eventsBoardMemo = EventsBoard.Memo()
    @ObservationIgnored private(set) var endgameBoardMemo = StationLiveMemo<EndgameBoard.Input, EndgameBoard>()
    @ObservationIgnored private let endgameCoreMemo = EndgameBoard.CoreMemo()
    @ObservationIgnored private var pullAdvisorCache: (context: PullAdvisorContext, board: PullAdvisorBoard)?
    @ObservationIgnored let pullsBoardMemo = PullsBoard.Memo()

    static let resumeAfter: TimeInterval = 15 * 60

    public init(services: PublicServices) {
        self.services = services
        opening = Self.openArchive(services)
        catalogStore = Task.detached(priority: .userInitiated) {
            PublicCatalogStore(cacheURL: services.catalogCacheURL, now: services.now)
        }
        Task.detached(priority: .utility) {
            _ = EnkaTables.bundled
        }
        inputs = PublicInputs(now: services.now(), isReading: true,
                              fallbackRegion: services.fallbackRegion)
        liveActivitySystemAllowed = services.liveActivitiesAllowed()
        watchBridge = WatchCompanionBridge(transport: services.watchTransport())
        inputs.notify = services.loadNotify()
        inputs.remoteArt = services.remoteArt
        watchBridge.start(self)
    }

    deinit {
        activityBackfill?.cancel()
    }

    public func now() -> Date { services.now() }

    var todayBoard: TodayBoard {
        let inputs = inputs
        let activityMemo = publicActivityMemo
        return todayBoardMemo.value(for: inputs, activityMemo: activityMemo) {
            StationPerf.boardBuild.withIntervalSignpost("TodayBoard") { TodayBoard(inputs, activityMemo: activityMemo) }
        }
    }

    var todayScreen: TodayScreenProjection {
        let inputs = inputs
        let board = todayBoard
        return todayScreenMemo.value(
            board: board,
            slowGeneration: todayBoardMemo.slowGeneration,
            boardGeneration: todayBoardMemo.boardGeneration,
            inputs: inputs
        )
    }

    func gate(for account: HoYoLABAccountID) -> HoYoLABReadGate {
        if account == inputs.account.hoYoLABID { return inputs.gate }
        if let cached = cachedGates[account] { return cached }
        let loaded = services.loadGate(account)
        cachedGates[account] = loaded
        return loaded
    }

    func persistGate(_ gate: HoYoLABReadGate, for account: HoYoLABAccountID) {
        cachedGates[account] = gate
        cachedGatesRevision &+= 1
        services.saveGate(gate, account)
    }

    func invalidateCachedGates() {
        cachedGates.removeAll()
        cachedGatesRevision &+= 1
    }

    var codexBoard: CodexBoard { codex.board }

    /// The search engine reads the catalog, the cycles and the boss intel, all part of the board's input.
    var codex: CodexBoard.Projection {
        let inputs = inputs
        let input = CodexBoard.Input(inputs)
        return codexBoardMemo.value(for: input) {
            let board = StationPerf.boardBuild.withIntervalSignpost("CodexBoard") { CodexBoard(input, inputs: inputs) }
            let surface = CodexSearchSurface(engine: CodexSearchEngine(inputs), remoteArt: inputs.remoteArt)
            return CodexBoard.Projection(board: board, surface: surface)
        }
    }

    var agentsBoard: AgentsBoard {
        let input = AgentsBoard.Input(inputs)
        let gradeCache = agentsGradeCache
        return agentsBoardMemo.value(for: input) {
            StationPerf.boardBuild.withIntervalSignpost("AgentsBoard") { AgentsBoard(input, gradeCache: gradeCache) }
        }
    }

    var eventsBoard: EventsBoard {
        let inputs = inputs
        return eventsBoardMemo.value(for: inputs) {
            StationPerf.boardBuild.withIntervalSignpost("EventsBoard") { EventsBoard(inputs) }
        }
    }

    var endgameBoard: EndgameBoard {
        let inputs = inputs
        let coreMemo = endgameCoreMemo
        return endgameBoardMemo.value(for: EndgameBoard.Input(inputs)) {
            StationPerf.boardBuild.withIntervalSignpost("EndgameBoard") { EndgameBoard(inputs, coreMemo: coreMemo) }
        }
    }

    func cachedPullAdvisor(for context: PullAdvisorContext) -> PullAdvisorBoard? {
        guard let cached = pullAdvisorCache, cached.context == context else { return nil }
        return cached.board
    }

    func cachePullAdvisor(_ board: PullAdvisorBoard, for context: PullAdvisorContext) {
        pullAdvisorCache = (context, board)
    }

    func pullsBoard(horizon: GameDay? = nil) -> PullsBoard {
        pullsBoardMemo.value(for: inputs, horizon: horizon)
    }

    func preparePullsOdds(_ simulation: PullsBoard.Simulation, horizon: GameDay? = nil) async {
        await pullsBoardMemo.prepare(simulation) { self.pullsBoard(horizon: horizon).simulation == simulation }
    }

    /// Runs once per launch: loads the archive, then reads the feeds and, with a linked account, HoYoLAB.
    public func start() async {
        guard !started else { return }
        started = true
        refreshedAt = services.now()
        // iOS can start the process before the phone is first unlocked, when nothing saved can be read. Read again.
        inputs.notify = services.loadNotify()
        async let catalogHandle = catalogStore.value
        if case .failure(.fileSystem)? = await opening?.value { opening = Self.openArchive(services) }
        await openArchiveIfNeeded()
        let catalog = await catalogHandle
        if case let .live(fetchedAt) = await catalog.origin {
            inputs.catalog = await catalog.catalog
            inputs.catalogCheckedAt = fetchedAt
        }
        await restoreLaunchCacheAsync()
        launchProgress.cache = true
        launchProgress.linked = inputs.account.isLinked
        if holdsFirstScreen { launchReadiness = .cachedReady }
        launchChanged(launchReadiness.isReady ? "archive-opened cached-ready" : "archive-opened")
        startNotifications()
        publishWidgetFactsWhenTheyChange()
        if let prepare = services.prepareCompanionCache {
            await prepare(services.companionCacheDirectory)
        }
        async let feeds: Void = refreshLaunchFeeds()
        async let reads: Void = refreshLaunchReads()
        async let permissions: Void = refreshSystemPermissions()
        _ = await (feeds, reads)
        if !launchReadiness.isReady {
            launchReadiness = .settled(offline: inputs.isOffline)
            launchChanged("ready")
        }
        await permissions
    }

    private var launchCache: PublicLaunchCache {
        PublicLaunchCache(folder: services.companionCacheDirectory.appending(path: "Launch", directoryHint: .isDirectory))
    }

    /// The feeds and check-in from the last session, decoded off the main actor until this launch's reads land.
    private func restoreLaunchCacheAsync() async {
        #if DEBUG
        // Measures the launch as 1af46c5 gated it: no cache, so readiness waits on the reads.
        if UserDefaults.standard.bool(forKey: "PublicLaunchCacheOff") { return }
        #endif
        let cache = launchCache
        let needEvents = inputs.events == nil
        let needBanners = inputs.banners == nil
        let account: HoYoLABAccountID? = if inputs.checkIn == nil, case .hoyolab(_, let id) = inputs.account { id } else { nil }
        guard needEvents || needBanners || account != nil else { return }
        let now = inputs.now
        let region = inputs.region
        let day = inputs.clock.day(containing: now)
        let loaded = await Task.detached(priority: .userInitiated) {
            let events = needEvents ? PublicEventsFeedClient.cached(at: cache.events) : nil
            let banners = needBanners ? PublicBannersFeedClient.cached(at: cache.banners, now: now, on: region) : nil
            let checkIn = account.flatMap { cache.checkIn(for: $0, on: day) }
            return (events: events, banners: banners, checkIn: checkIn)
        }.value
        if inputs.events == nil, let events = loaded.events { inputs.events = events }
        if inputs.banners == nil, inputs.region == region, let banners = loaded.banners { inputs.banners = banners }
        if inputs.checkIn == nil, inputs.clock.day(containing: inputs.now) == day,
           case .hoyolab(_, let currentAccount) = inputs.account, currentAccount == account,
           let checkIn = loaded.checkIn {
            inputs.checkIn = checkIn
        }
    }

    func restoreCachedCheckInAsync() async {
        guard inputs.checkIn == nil, case .hoyolab(_, let account) = inputs.account else { return }
        let cache = launchCache
        let day = inputs.clock.day(containing: inputs.now)
        let loaded = await Task.detached(priority: .userInitiated) {
            cache.checkIn(for: account, on: day)
        }.value
        if inputs.checkIn == nil, inputs.clock.day(containing: inputs.now) == day,
           case .hoyolab(_, let currentAccount) = inputs.account, currentAccount == account,
           let loaded {
            inputs.checkIn = loaded
        }
    }

    /// An earlier session's archive and launch cache draw every card Today's first screen shows.
    private var holdsFirstScreen: Bool {
        store != nil && !inputs.archive.isEmpty && inputs.events != nil && inputs.banners != nil
            && (!inputs.account.isLinked || inputs.checkIn != nil)
    }

    private func keepCheckIn(_ checkIn: CheckIn) async {
        if let current = inputs.checkIn {
            if current == checkIn { return }
            // A successful status read can arrive without its calendar. Keep the matching receipt intact.
            if checkIn.rewards.isEmpty, current.signedToday == checkIn.signedToday,
               current.totalDays == checkIn.totalDays { return }
        }
        inputs.checkIn = checkIn
        guard case .hoyolab(_, let account) = inputs.account else { return }
        let cache = launchCache
        let day = inputs.clock.day(containing: inputs.now)
        await Task.detached(priority: .utility) {
            cache.keep(checkIn, for: account, on: day)
        }.value
    }

    nonisolated private static func openArchive(_ services: PublicServices)
        -> Task<Result<OpenedArchive, StationPublicStoreError>, Never> {
        Task.detached(priority: .userInitiated) {
            do throws(StationPublicStoreError) {
                let store = try StationPublicStore(folder: services.storeFolder, migratingFrom: services.legacyFolders,
                                                   now: services.now)
                return .success(await Self.openedArchive(from: store, vault: services.vault))
            } catch {
                return .failure(error)
            }
        }
    }

    private static func openedArchive(from store: isolated StationPublicStore, vault: PublicKeychainVault) -> OpenedArchive {
        do {
            try store.removeUnlinkedSessions(from: vault)
        } catch {
            StationLog.record(.auth(.sessionRemovalFailed))
        }
        let archive = store.archive
        return OpenedArchive(store: store, archive: archive, sessions: linkedSessions(in: archive.profiles, vault: vault))
    }

    func openArchiveIfNeeded() async {
        guard store == nil else { return }
        if opening == nil {
            switch writeError {
            case .fileSystem, .unreadableArchive, .unreadableMigrationFile:
                opening = Self.openArchive(services)
            default: return
            }
        }
        guard let opening else { return }
        let result = await opening.value
        guard self.opening == opening else { return }
        self.opening = nil
        switch result {
        case .success(let opened):
            writeError = nil
            store = opened.store
            if case .setAsideCorruptFile(let url) = opened.store.opening {
                quarantinedArchive = url
            }
            inputs.archive = opened.archive
            if let account = opened.archive.profiles.selected?.linkedAccount {
                services.migrateGate(account)
            }
            invalidateCachedGates()
            resolveAccount(sessions: opened.sessions, force: true)
            catchUpClock(toReadsIn: opened.archive)
            settleWelcome()
        case .failure(let error):
            writeError = error
            StationLog.record(.store(.archiveOpenFailed))
            inputs.archive = PublicArchive()
            resolveAccount(sessions: [:], force: true)
            // An archive that won't open belongs to someone. Nothing is saved, and the next opening settles it.
            welcomeState = services.welcome.load() == .welcome ? .welcome : .admitted
        }
    }

    /// A linked account outranks the saved decision: a sign-in or sign-out the app died in the middle of follows what
    /// reached the archive. Without a decision, only an install with nothing saved is new.
    private func settleWelcome() {
        let decision = services.welcome.load()
        let isLinked = inputs.archive.profiles.all.contains { $0.linkedAccount != nil }
        let isReturning = quarantinedArchive != nil || !inputs.archive.isEmpty
        if isLinked || decision == .admitted || (decision == nil && isReturning) {
            admit()
        } else {
            welcomeState = .welcome
        }
    }

    /// Call once the change that lets you in is saved, before any read of the new account.
    func admit() {
        services.welcome.save(.admitted)
        if welcomeState != .admitted { welcomeState = .admitted }
    }

    /// Enters without an account. The plans, claims and Proxies on this phone stay as they are.
    public func continueAsGuest() {
        guard welcomeState == .welcome else { return }
        advanceSignIn(.youClose)
        admit()
    }

    /// The last HoYoLAB account signed out. Closes a sign-in left open, so its answer can't link an account behind the
    /// welcome.
    func showWelcome() {
        services.welcome.save(.welcome)
        advanceSignIn(.youClose)
        resetUIDLookup()
        welcomeState = .welcome
    }

    public var nextBackgroundRefresh: Date? {
        get async {
            await openArchiveIfNeeded()
            guard store != nil, inputs.account.isLinked else { return nil }
            let earliest = services.now().addingTimeInterval(30 * 60)
            switch inputs.gate {
            case .open: return earliest
            case .retryLater(_, let date):
                return inputs.gate.allowsBackgroundRead(at: services.now()) ? earliest : max(date, earliest)
            case .paused: return nil
            }
        }
    }

    public func backgroundRefresh() async {
        await openArchiveIfNeeded()
        let now = services.now()
        guard !Task.isCancelled, store != nil, inputs.account.isLinked, hoYoLABRefresh == nil,
              accountReadDue(at: now, since: lastHoYoLABReadAt) else { return }
        tick()
        StationLog.record(.refresh(.accountRefreshStarted))
        await refreshHoYoLAB(inBackground: true)
        if !Task.isCancelled { await publishWidgetFacts() }
    }

    func retryConnection() async {
        if case .retryLater(.offline, _) = inputs.gate {
            dropHoYoLABRefresh()
            setGate(.open)
        }
        await refresh()
    }

    public func refresh() async {
        PublicArtRecovery.shared.retryNow()
        await openArchiveIfNeeded()
        invalidateCachedGates()
        recoverSession()
        tick()
        refreshedAt = services.now()
        async let feeds: Void = refreshFeeds()
        async let reads: Void = refreshHoYoLAB()
        _ = await (feeds, reads)
    }

    // A background refresh can make the account fresher than the feeds. A server reset or
    // elapsed retry deadline supersedes the ordinary fifteen-minute interval.
    private func accountReadDue(at now: Date, since last: Date?) -> Bool {
        guard inputs.account.isLinked, inputs.gate.allowsBackgroundRead(at: now) else { return false }
        if case .retryLater = inputs.gate { return true }
        guard let last else { return true }
        return !now.isWithin(Self.resumeAfter, of: last)
            || inputs.clock.day(containing: last) != inputs.clock.day(containing: now)
    }

    public func resumed() async {
        PublicArtRecovery.shared.retryNow()
        invalidateCachedGates()
        async let permissions: Void = refreshSystemPermissions()
        let recovered = recoverSession()
        tick()
        if let refreshedAt {
            let now = inputs.now
            let readsDue = recovered || accountReadDue(at: now, since: lastHoYoLABReadAt ?? refreshedAt)
            async let reads: Void = readsDue ? refreshHoYoLAB() : ()
            // Feeds that failed offline are still owed. Waiting out the interval would hold the station offline.
            let feedsMissed = inputs.events?.origin == .bundled(fallbackFrom: .offline)
            if feedsMissed || !now.isWithin(Self.resumeAfter, of: refreshedAt) {
                self.refreshedAt = now
                await refreshFeeds()
            }
            await reads
        }
        await permissions
    }

    /// The player asked to read again after a pause (verify, sign in again, private chronicle).
    public func retryReads() async {
        PublicArtRecovery.shared.retryNow()
        await openArchiveIfNeeded()
        recoverSession()
        StationLog.record(.refresh(.readsRetried))
        let gate = inputs.gate.on(.youRetried)
        // Reopening the gate discards the answer of a read already in flight, so joining that read would retry nothing.
        if gate != inputs.gate { dropHoYoLABRefresh() }
        setGate(gate)
        await refreshHoYoLAB()
    }

    /// The Keychain can refuse a read that works a moment later. While the archive still links the selected Proxy, a
    /// missing session is asked for again instead of staying signed out until the next launch.
    @discardableResult
    private func recoverSession() -> Bool {
        guard store != nil, !isChangingAccount, jar == nil,
              inputs.archive.profiles.selected?.linkedAccount != nil else { return false }
        resolveAccount()
        return jar != nil
    }

    private func dropHoYoLABRefresh() {
        hoYoLABRefresh?.task.cancel()
        hoYoLABRefresh = nil
        inputs.isReading = false
    }

    public func tick() {
        advanceClock(to: services.now())
    }

    /// A live read stamps its snapshot with the read's own clock. Today projects the pass only for reads at or before
    /// `inputs.now`, so the station's clock catches up to every adopted read instead of waiting for the next minute.
    private func catchUpClock(toReadsIn archive: PublicArchive) {
        tick()
        guard let uid = inputs.uid, let readAt = archive.today[uid]?.readAt, readAt > inputs.now else { return }
        advanceClock(to: readAt)
    }

    private func advanceClock(to now: Date) {
        guard now != inputs.now else { return }
        let dayChanged = inputs.clock.day(containing: now) != inputs.clock.day(containing: inputs.now)
        inputs.now = now
        if dayChanged {
            inputs.checkIn = nil
            if case .failed = checkInAction { checkInAction = .idle }
        }
        inputs.redemptions = inputs.redemptions.mapValues { $0.on(.clockTicked(now)) }
    }

    public func signCheckIn() async {
        await performCheckIn { StationSound.play($0) }
    }

    /// Nil when HoYoLAB took no sign-in for this account; `checkInAction` then says why when it refused.
    @discardableResult
    func performCheckIn(onResult: (StationSound) -> Void = { _ in }) async -> CheckIn.SignOutcome? {
        guard let client, !isChangingAccount, checkInAction != .signing,
              inputs.gate.allowsBackgroundRead(at: services.now()) else { return nil }
        tick()
        if inputs.checkIn?.signedToday == true { return .alreadySigned }
        let day = inputs.clock.day(containing: inputs.now)
        let revision = accountRevision
        let readGateRevision = gateRevision
        checkInAction = .signing
        defer {
            if accountRevision == revision, checkInAction == .signing { checkInAction = .idle }
        }
        var outcome: CheckIn.SignOutcome?
        func answered() -> CheckIn.SignOutcome? { accountRevision == revision ? outcome : nil }
        do throws(HoYoLABError) {
            outcome = try await client.signCheckIn()
            guard !Task.isCancelled, accountRevision == revision else { return answered() }
            if outcome == .signed { onResult(.receipt) }
            // HoYoLAB has accepted the claim. The calendar read reconciles the count and mustn't undo the receipt.
            if let previous = inputs.checkIn, !previous.signedToday, (0..<day.day).contains(previous.totalDays),
               day == inputs.clock.day(containing: services.now()) {
                await keepCheckIn(CheckIn(signedToday: true, totalDays: previous.totalDays + 1, rewards: previous.rewards,
                                          lastReachableDay: previous.lastReachableDay))
                checkInAction = .idle
            }
            // A read that failed meanwhile stops the next request, not the receipt.
            guard gateRevision == readGateRevision else { return answered() }
            let checkIn = try await client.checkIn()
            guard !Task.isCancelled, accountRevision == revision, gateRevision == readGateRevision else { return answered() }
            tick()
            if checkIn.signedToday, day == inputs.clock.day(containing: inputs.now) { await keepCheckIn(checkIn) }
        } catch {
            guard !Task.isCancelled, accountRevision == revision, gateRevision == readGateRevision else { return answered() }
            if outcome == nil {
                checkInAction = .failed(error)
                if error != .cancelled { onResult(.softError) }
            }
            if error.isGlobalFailure {
                setGate(inputs.gate.on(.readFailed(error, at: services.now())))
            }
        }
        return answered()
    }

    public func redeem(_ code: CodeRedemption.Code) async {
        _ = await performRedemption(code)
    }

    /// Only an answer to this attempt counts toward a batch, never a cached redemption.
    func performRedemption(_ code: CodeRedemption.Code) async -> CodeRedemption.Answer? {
        guard !Task.isCancelled, !isChangingAccount, inputs.canRedeemCodes, let client,
              case .hoyolab(let role, let account) = inputs.account else { return nil }
        let revision = accountRevision
        let state = inputs.redemption(of: code)
        // Renewing a session clears the transient row while its original request may still be in flight.
        let attempt = RedemptionAttempt(uid: role.uid, code: code)
        guard state.canSend, !inputs.archive.claims.settledCodes(of: role.uid).contains(code),
              pendingRedemptions.insert(attempt).inserted else { return nil }
        defer { pendingRedemptions.remove(attempt) }
        let pending = state.on(.youTapRedeem)
        inputs.redemptions[code] = pending
        lastRedemptionRequest = .now
        let answer = await client.redeem(code, for: role)
        lastRedemptionRequest = .now
        if accountRevision == revision {
            inputs.redemptions[code] = pending.on(.serverAnswered(answer))
            if case .rateLimited(let until) = answer { tick(at: until) }
        }
        let at = services.now()
        await write { archive in
            guard archive.profiles[role.uid]?.linkedAccount == account else { return }
            archive.claims.logRedemption(of: code, answer: answer, at: at, for: role.uid)
        }
        // A new session can still receive the same Proxy’s answer. Only the original session updates its request state.
        guard !Task.isCancelled, inputs.uid == role.uid, inputs.account.hoYoLABID == account else { return nil }
        return answer
    }

    public func setClaimed(_ claimed: Bool, eventID: String) async {
        await setClaimed(claimed, eventID: eventID, for: inputs.uid)
    }

    func setClaimed(_ claimed: Bool, eventID: String, for uid: GameUID?) async {
        await write { archive in
            guard uid.map({ archive.profiles[$0] != nil }) ?? (archive.profiles.selectedUID == nil) else { return }
            archive.claims.setClaimed(claimed, eventID: eventID, for: uid)
        }
    }

    public func setNotoriousHuntClears(_ clears: Int) async {
        guard let uid = inputs.uid else { return }
        let now = services.now()
        await write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            try archive.setNotoriousHuntClears(clears, for: uid, at: now)
        }
    }

    /// The Engagement value the bar is about to show, so today's rise to it plays once.
    public func recordEngagementPresented(_ value: Int) async {
        guard let uid = inputs.uid else { return }
        let now = services.now()
        await write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            try archive.recordEngagementPresented(value, for: uid, at: now)
        }
    }

    public func acknowledgeAssaultBeat(boss: String, stars: Int, score: Int, isNewBest: Bool,
                                       deltaScore: Int = 0, cycleID: Int) async {
        guard let uid = inputs.uid else { return }
        await write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            archive.endgame.acknowledgeAssaultBeat(boss: boss, stars: stars, score: score, isNewBest: isNewBest,
                                                   deltaScore: deltaScore, cycleID: cycleID, for: uid)
        }
    }

    public func acknowledgeAssaultCycleComplete(cycleID: Int) async {
        guard let uid = inputs.uid else { return }
        await write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            archive.endgame.acknowledgeAssaultCycleComplete(cycleID: cycleID, for: uid)
        }
    }

    public func recordEndgameScan(_ scan: EndgameScanRecord, revision: UUID) async {
        guard !Task.isCancelled, revision == accountRevision, let uid = inputs.uid else { return }
        await write { archive in
            guard !Task.isCancelled, archive.profiles.selectedUID == uid else { return }
            archive.recordScan(scan, for: uid)
        }
    }

    var client: HoYoLABPublicClient? {
        guard case .hoyolab(_, let account) = inputs.account, let jar, jar.accountID == account else { return nil }
        return HoYoLABPublicClient(session: services.session, jar: jar, now: services.now,
                                   buildRequestPause: services.buildRequestPause)
    }

    func resolveAccount(force: Bool = false) {
        resolveAccount(sessions: Self.linkedSessions(in: inputs.archive.profiles, vault: services.vault), force: force)
    }

    nonisolated private static func linkedSessions(in profiles: PublicProfiles, vault: PublicKeychainVault)
        -> [HoYoLABAccountID: HoYoLABCookieJar] {
        Set(profiles.all.compactMap(\.linkedAccount)).reduce(into: [:]) { sessions, account in
            sessions[account] = try? vault.load(account)
        }
    }

    /// A renewed session invalidates the old requests, but rewards belong to the linked Proxy.
    func invalidateAccountWork(for next: PublicAccount) {
        accountRevision = UUID()
        cancelCompanionDetailLoads()
        if next.isLinked, next.hoYoLABID == inputs.account.hoYoLABID, next.role?.uid == inputs.uid {
            redeemQueue.sessionRenewed()
        } else {
            redeemQueue.reset()
        }
    }

    private func resolveAccount(sessions: [HoYoLABAccountID: HoYoLABCookieJar], force: Bool) {
        let profile = inputs.archive.profiles.selected
        let session = profile?.linkedAccount.flatMap { sessions[$0] }
        let account = PublicAccount(profile: profile, hasCookies: session != nil)
        authenticatedUIDs = inputs.archive.profiles.all.compactMap { profile in
            profile.linkedAccount.flatMap { sessions[$0] }.map { _ in profile.uid }
        }
        guard force || account != inputs.account || session != jar else { return }
        let previousRegion = inputs.region
        let wasLinked = inputs.account.isLinked
        let uidChanged = account.role?.uid != inputs.uid
        invalidateAccountWork(for: account)
        gateRevision &+= 1
        dropHoYoLABRefresh()
        lastHoYoLABReadAt = nil
        activityBackfill?.cancel()
        activityBackfill = nil
        inputs.checkIn = nil
        checkInAction = .idle
        inputs.agentReads = AgentReads()
        if uidChanged { pullSyncReceipt = nil }
        if inputs.account != account {
            inputs.redemptions.removeAll()
        } else {
            let canRedeem = session?.canRedeemCodes == true
            inputs.redemptions = inputs.redemptions.filter { $0.value.phase != .redeeming }
                .mapValues { canRedeem ? $0.on(.accountLinked) : $0 }
        }
        jar = session
        inputs.account = account
        inputs.canRedeemCodes = session?.canRedeemCodes == true
        inputs.gate = session.map {
            let loaded = services.loadGate($0.accountID)
            cachedGates[$0.accountID] = loaded
            cachedGatesRevision &+= 1
            return loaded
        } ?? .open
        if (wasLinked && !account.isLinked) || !inputs.gate.allowsBackgroundRead(at: services.now()) {
            cancelPendingBackgroundRefresh?()
        }
        if inputs.region != previousRegion {
            regionRevision = UUID()
            assaultBriefsTask?.cancel()
            assaultBriefsTask = nil
            inputs.companion.isLoadingCycle = false
            inputs.companion.recentAssaultBriefs = []
            inputs.companion.currentAssaultBrief = nil
            inputs.banners = nil
        }
    }

    private func refreshLaunchFeeds() async {
        await refreshFeeds()
        launchProgress.feeds = true
        launchChanged("feeds-done")
    }

    private func refreshLaunchReads() async {
        await refreshHoYoLAB()
        launchProgress.refresh = true
        launchProgress.checkIn = true
        launchChanged("hoyolab-reads-done")
    }

    #if DEBUG || TESTFLIGHT
    /// Today laid out a pass. The first one that ran after readiness, with no art still loading, proves the first
    /// screen drawn: the hatch may open onto it. Earlier passes drew from data the readiness had not yet vouched for.
    func todayDrew(_ screen: TodayFirstScreen) {
        guard screen.ready, screen.artPending == 0, launchReadiness.isReady, !launchProgress.drawn else { return }
        launchProgress.drawn = true
        launchSections = screen.sections
        launchChanged("today-drawn " + screen.sections.joined(separator: " "))
    }
    #endif

    /// Tells the launch hatch, and the `-visorPerfLog` timeline, that the launch moved on.
    private func launchChanged(_ mark: String) {
        #if DEBUG || TESTFLIGHT
        PublicLaunchTimeline.mark(mark)
        onLaunchChange?(launchReadiness, launchProgress)
        #endif
    }

    private func refreshFeeds() async {
        let revision = UUID()
        feedRevision = revision
        let events = PublicEventsFeedClient(session: services.session, now: services.now, url: services.eventsFeed)
        let banners = PublicBannersFeedClient(session: services.session, now: services.now, api: services.bannersAPI)
        let region = inputs.region
        let cache = launchCache
        async let eventsFeed = events.fetch(caching: cache.events)
        async let bannersFeed = banners.banners(on: region, caching: cache.banners)
        async let catalog: Void = refreshCatalog()
        async let companion: Void = loadAssaultBriefs()
        async let stickers: Void = loadRiduStrollIfRemoteArt()
        let (eventResult, bannerResult) = await (eventsFeed, bannersFeed)
        if !Task.isCancelled, revision == feedRevision, region == inputs.region {
            inputs.events = Self.keepingCached(inputs.events, over: eventResult)
            inputs.banners = Self.keepingCached(inputs.banners, over: bannerResult)
            if inputs.remoteArt {
                await loadEventArtwork(for: eventResult.content.current(at: inputs.now, on: region),
                                       fallback: eventResult.content.versionCover)
            }
        }
        await catalog
        await companion
        await stickers
    }

    /// A failed read falls back to the bundled feed. When a feed is already on screen (the launch cache's), it stays:
    /// the screen keeps what it showed, and the fallback's origin still marks the station offline.
    nonisolated static func keepingCached<Content>(_ shown: CatalogFeed<Content>?, over result: CatalogFeed<Content>)
        -> CatalogFeed<Content> {
        guard case .bundled = result.origin, let shown else { return result }
        return CatalogFeed(content: shown.content, origin: result.origin)
    }

    private func loadRiduStrollIfRemoteArt() async {
        guard inputs.remoteArt else { return }
        await loadRiduStroll()
    }

    func readCodex() async -> Bool {
        async let briefs: Void = loadAssaultBriefs()
        if inputs.catalogCheckedAt == nil { await refreshCatalog() }
        await briefs
        return inputs.catalogCheckedAt != nil || inputs.companion.currentAssaultBrief != nil
    }

    private func refreshCatalog() async {
        if let catalogRefresh {
            await catalogRefresh.value
            return
        }
        guard let url = services.catalogURL else { return }
        let task = Task {
            defer { catalogRefresh = nil }
            do {
                inputs.catalog = try await catalogStore.value.refresh(session: services.session, from: url)
                inputs.catalogCheckedAt = services.now()
            } catch {}
        }
        catalogRefresh = task
        await task.value
    }

    private func refreshHoYoLAB(inBackground: Bool = false) async {
        let revision = accountRevision
        while let work = hoYoLABRefresh {
            await work.task.value
            guard !inBackground, work.inBackground, work.task.isCancelled,
                  !Task.isCancelled, accountRevision == revision else { return }
        }
        guard !Task.isCancelled, inputs.gate.allowsBackgroundRead(at: services.now()),
              let client, let role = inputs.account.role else { return }
        inputs.isReading = true
        let id = UUID()
        let task = Task { [weak self] in
            guard let self else { return }
            await readHoYoLAB(client, for: role, includeHistory: !inBackground, account: revision)
            if hoYoLABRefresh?.id == id {
                hoYoLABRefresh = nil
                inputs.isReading = false
            }
        }
        hoYoLABRefresh = (id, task, inBackground)
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func readHoYoLAB(_ client: HoYoLABPublicClient, for role: GameRole, includeHistory: Bool,
                             account revision: UUID) async {
        guard case .hoyolab(_, let account) = inputs.account else { return }
        let previous = inputs.today
        let startingGateRevision = gateRevision
        let refresh = await client.refresh(role, gate: inputs.gate)
        if !launchProgress.refresh {
            launchProgress.refresh = true
            launchChanged("hoyolab-refresh")
        }
        guard !Task.isCancelled, accountRevision == revision, gateRevision == startingGateRevision else { return }
        setGate(refresh.gate)
        let readGateRevision = gateRevision
        if let today = refresh.today { lastHoYoLABReadAt = today.readAt }
        guard !refresh.reads.isEmpty else { return }
        let readAt = services.now()
        let reads = refresh.reads
        await write { [clock = services.now] (archive: inout PublicArchive) throws(PublicArchiveError) in
            guard !Task.isCancelled, archive.profiles[role.uid]?.linkedAccount == account else { return }
            let now = clock()
            for read in reads {
                switch read {
                case .today(let snapshot):
                    try archive.recordToday(Self.keepingCapTime(snapshot, previous: previous), now: now)
                case .shiyu(let cycles, let complete):
                    archive.endgame.recordShiyuRead(cycles, for: role.uid, readAt: readAt, complete: complete, now: now)
                case .assault(let cycles, let complete):
                    archive.endgame.recordAssaultRead(cycles, for: role.uid, readAt: readAt, complete: complete,
                                                      now: now)
                case .agents(let agents):
                    archive.roster.recordAgents(agents, for: role.uid, readAt: readAt, now: now)
                case .bangboos(let bangboos):
                    archive.roster.recordBangboos(bangboos, for: role.uid, readAt: readAt, now: now)
                case .stats(let stats):
                    archive.roster.recordStats(stats, for: role.uid, readAt: readAt, now: now)
                }
            }
        }
        guard !Task.isCancelled, accountRevision == revision, gateRevision == readGateRevision,
              refresh.gate == .open else { return }
        do throws(HoYoLABError) {
            // Never file a reply from before reset under the next day. Retry the status once.
            for _ in 0..<2 {
                let day = inputs.clock.day(containing: inputs.now)
                let wasSigned = inputs.checkIn?.signedToday == true
                let checkIn = try await client.checkIn()
                guard !Task.isCancelled, accountRevision == revision, gateRevision == readGateRevision else { return }
                tick()
                guard day == inputs.clock.day(containing: inputs.now) else { continue }
                let signedWhileReading = !wasSigned && inputs.checkIn?.signedToday == true
                if checkIn.signedToday || !signedWhileReading { await keepCheckIn(checkIn) }
                break
            }
            if !launchProgress.checkIn {
                launchProgress.checkIn = true
                launchChanged("check-in")
            }
        } catch {
            guard !Task.isCancelled, accountRevision == revision, gateRevision == readGateRevision else { return }
            if error.isGlobalFailure {
                setGate(inputs.gate.on(.readFailed(error, at: services.now())))
                return
            }
        }
        guard includeHistory, refresh.today != nil else { return }
        startActivityBackfill(for: role)
    }

    private func startActivityBackfill(for role: GameRole) {
        guard activityBackfill == nil, store != nil, inputs.archive.activity.needsBackfill(for: role.uid),
              case .hoyolab(_, let account) = inputs.account, let jar else { return }
        let includeCheckInHistory = inputs.archive.profiles.all.count { $0.linkedAccount == account } == 1
        let revision = accountRevision
        let readGateRevision = gateRevision
        let configuration = services.session.configuration
        activityBackfill = Task { [weak self, now = services.now] in
            guard !Task.isCancelled else { return }
            let session = URLSession(configuration: configuration)
            defer { session.finishTasksAndInvalidate() }
            let client = HoYoLABPublicClient(session: session, jar: jar, now: now)
            let result = await client.readActivityHistory(for: role, includeCheckInHistory: includeCheckInHistory)
            guard let self, accountRevision == revision else { return }
            defer { if accountRevision == revision { activityBackfill = nil } }
            guard !Task.isCancelled else { return }
            if gateRevision == readGateRevision, let error = result.globalFailure {
                setGate(inputs.gate.on(.readFailed(error, at: services.now())))
            }
            guard let history = result.backfill else { return }
            await write { archive in
                guard !Task.isCancelled, archive.profiles[role.uid]?.linkedAccount == account else { return }
                archive.activity.mergeBackfill(history, for: role.uid)
            }
        }
    }

    /// A capped read reports zero seconds to full, which would forget when the battery filled. The previous
    /// read's full time is the earliest the cap can have started, so a capped read keeps it.
    nonisolated static func keepingCapTime(_ snapshot: TodaySnapshot, previous: TodaySnapshot?) -> TodaySnapshot {
        let battery = snapshot.battery
        guard battery.current >= battery.max, let previous, previous.uid == snapshot.uid,
              previous.battery.max == battery.max, previous.battery.fullAt < battery.fullAt
        else { return snapshot }
        return TodaySnapshot(uid: snapshot.uid, readAt: snapshot.readAt,
                             battery: BatteryReading(current: battery.current, max: battery.max,
                                                     fullAt: previous.battery.fullAt, provenance: battery.provenance),
                             engagement: snapshot.engagement, scratchCard: snapshot.scratchCard,
                             videoStore: snapshot.videoStore, interKnotPass: snapshot.interKnotPass,
                             riduWeekly: snapshot.riduWeekly, lostVoidBounty: snapshot.lostVoidBounty,
                             memberCardClaimedToday: snapshot.memberCard.claimedToday)
    }

    func setGate(_ gate: HoYoLABReadGate) {
        guard gate != inputs.gate else { return }
        gateRevision &+= 1
        inputs.gate = gate
        if let account = jar?.accountID { persistGate(gate, for: account) }
        switch gate {
        case .paused:
            StationLog.record(.refresh(.readsPaused))
            cancelPendingBackgroundRefresh?()
        case .retryLater:
            StationLog.record(.refresh(.readsDeferred))
        case .open:
            break
        }
    }

    @discardableResult
    func write(_ change: @escaping @Sendable (inout PublicArchive) throws(PublicArchiveError) -> Void) async -> Bool {
        await openArchiveIfNeeded()
        guard let store else { return false }
        do {
            try await store.update(change)
            await adoptArchive(from: store)
            writeError = nil
            return true
        } catch {
            StationLog.record(.store(.archiveSaveFailed))
            writeError = error
            return false
        }
    }

    func adoptArchive(from store: StationPublicStore, forceAccountResolution: Bool = false) async {
        let archive = await store.archive
        if forceAccountResolution || archive.profiles != inputs.archive.profiles {
            let opened = await Self.openedArchive(from: store, vault: services.vault)
            let previousUID = inputs.uid
            inputs.archive = opened.archive
            resolveAccount(sessions: opened.sessions, force: forceAccountResolution)
            if inputs.uid != previousUID, !isSavingPullImport { closeImport() }
        } else {
            inputs.archive = archive
        }
        catchUpClock(toReadsIn: inputs.archive)
        let written = await store.widget
        if written != widgetSnapshot { widgetSnapshot = written }
    }

    public func runForegroundClock() async {
        while !Task.isCancelled {
            let seconds = Date().timeIntervalSince1970
            do { try await Task.sleep(for: .seconds(60 - seconds.truncatingRemainder(dividingBy: 60))) }
            catch { return }
            await foregroundMinute()
        }
    }

    func foregroundMinute() async {
        let day = inputs.clock.day(containing: inputs.now)
        tick()
        if inputs.account.isLinked, case .retryLater(let reason, _) = inputs.gate,
           inputs.gate.allowsBackgroundRead(at: inputs.now) {
            if reason == .offline { await refresh() } else { await refreshHoYoLAB() }
        } else if day != inputs.clock.day(containing: inputs.now) {
            await refreshHoYoLAB()
        }
    }

    private func tick(at instant: Date) {
        Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(max(0, instant.timeIntervalSince(services.now()))))
            tick()
        }
    }
}

extension Date {
    /// Whether this is less than `interval` after `earlier`. False when `earlier` is still ahead: the phone's clock was
    /// set back since, so how long ago it was can't be told.
    func isWithin(_ interval: TimeInterval, of earlier: Date) -> Bool {
        (0..<interval).contains(timeIntervalSince(earlier))
    }
}
