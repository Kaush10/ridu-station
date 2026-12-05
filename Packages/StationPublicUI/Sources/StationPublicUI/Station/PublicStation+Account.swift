import Foundation
import Observation
import StationCore

nonisolated public struct PublicBackupFacts: Hashable, Sendable {
    public var lastExport: BackupRecord?
    public var archiveBytes: Int?
    public var cloudKit: BackupAvailability

    public init(lastExport: BackupRecord? = nil, archiveBytes: Int? = nil,
                cloudKit: BackupAvailability = .unavailable(.entitlementMissing)) {
        self.lastExport = lastExport
        self.archiveBytes = archiveBytes
        self.cloudKit = cloudKit
    }
}

nonisolated public enum PublicBackupImport: Equatable, Sendable {
    case idle
    case confirm(PublicBackup, fileName: String)
    case failed(PublicBackupError, fileName: String)
    case imported(PublicBackupCodec.ImportMode)
}

@Observable
private final class StationAccountRuntime {
    var liveActivitySystemAllowed: Bool
    @ObservationIgnored var cookieGate = PublicSignInCookieGate()
    @ObservationIgnored var cookieDebounceTask: Task<Void, Never>?
    @ObservationIgnored var pendingVerifyJar: HoYoLABCookieJar?

    init(liveActivitySystemAllowed: Bool) {
        self.liveActivitySystemAllowed = liveActivitySystemAllowed
    }
}

private let stationAccountRuntimes = NSMapTable<PublicStation, StationAccountRuntime>.weakToStrongObjects()

extension PublicStation {
    static let keptPhoneBackups = 7

    private var accountRuntime: StationAccountRuntime {
        if let existing = stationAccountRuntimes.object(forKey: self) {
            return existing
        }
        let runtime = StationAccountRuntime(liveActivitySystemAllowed: services.liveActivitiesAllowed())
        stationAccountRuntimes.setObject(runtime, forKey: self)
        return runtime
    }

    public var liveActivitySystemAllowed: Bool {
        accountRuntime.liveActivitySystemAllowed
    }

    func startAccount() {
        inputs.notify = services.loadNotify()
        accountRuntime.liveActivitySystemAllowed = services.liveActivitiesAllowed()
        Task { [weak self] in
            let plans = Observations<[PublicNotification], Never>.untilFinished { [weak self] in
                guard let self else { return .finish }
                return .next(PublicNotifyPlan.requests(inputs))
            }
            for await plan in plans {
                await self?.schedule(plan)
            }
        }
    }

    private func schedule(_ plan: [PublicNotification]) async {
        guard plan != scheduledNotifications else { return }
        scheduledNotifications = plan
        await services.notifier.replace(with: plan)
    }

    /// Refreshes OS-level notification and Live Activity authorization states (e.g. on foreground resume).
    public func refreshSystemPermissions() async {
        inputs.notifyPermission = await services.notifier.permission()
        accountRuntime.liveActivitySystemAllowed = services.liveActivitiesAllowed()
    }

    /// The Account sheet opened: whether iOS allows alerts and Live Activities, and the backup facts.
    public func loadAccount() async {
        await refreshSystemPermissions()
        await loadBackupFacts()
    }

    /// Persists the guest's manual Server Region choice and reloads region-dependent feeds when no Proxy is linked.
    public func setFallbackRegion(_ region: ServerRegion) async {
        guard region != inputs.fallbackRegion else { return }
        inputs.fallbackRegion = region
        services.saveFallbackRegion(region)
        guard inputs.account == .none else { return }
        regionRevision = UUID()
        assaultBriefsTask?.cancel()
        assaultBriefsTask = nil
        inputs.companion.isLoadingCycle = false
        inputs.companion.recentAssaultBriefs = []
        inputs.companion.currentAssaultBrief = nil
        inputs.banners = nil
        await refresh()
    }

    func loadBackupFacts() async {
        let archive = services.storeFolder.appending(path: StationPublicStore.archiveFileName)
        let size = (try? FileManager.default.attributesOfItem(atPath: archive.path()))?[.size] as? NSNumber
        let ledger = DocumentExportBackupAdapter(storeFolder: services.storeFolder)
        inputs.backup = PublicBackupFacts(lastExport: try? await ledger.lastBackup(), archiveBytes: size?.intValue,
                                          cloudKit: CloudKitBackupAdapter(capability: services.cloudKit).availability)
    }

    public var signInPage: PublicWebPage { services.webPages.signIn }

    /// You tap Sign in or reload the page: a new attempt, so answers for the page you left never land.
    public func openSignIn() -> UUID {
        let attempt = UUID()
        cancelSignInCookieDebounce()
        accountRuntime.cookieGate.reset(attempt: attempt)
        accountRuntime.pendingVerifyJar = nil
        advanceSignIn(.youOpen(attempt))
        return attempt
    }

    /// The page set cookies. Holds partial sessions (`ltoken_v2` without `cookie_token_v2`) until `canRedeemCodes`,
    /// navigation to `act.hoyolab.com` + short debounce, or manual confirmation.
    public func signInCookies(_ header: String, attempt: UUID, pageURL: URL? = nil) {
        guard let jar = HoYoLABCookieJar(cookieHeader: header) else { return }
        if accountRuntime.cookieGate.attempt != attempt, signIn.attempt == attempt {
            accountRuntime.cookieGate.reset(attempt: attempt)
        }
        applySignInCookieDecision(accountRuntime.cookieGate.receive(jar, attempt: attempt, pageURL: pageURL))
    }

    /// The sign-in web view finished navigating to `url`.
    public func signInNavigated(to url: URL?, attempt: UUID) {
        if accountRuntime.cookieGate.attempt != attempt, signIn.attempt == attempt {
            accountRuntime.cookieGate.reset(attempt: attempt)
        }
        applySignInCookieDecision(accountRuntime.cookieGate.navigated(to: url, attempt: attempt))
    }

    /// You tapped I'm signed in: the cookie store read again, so a session the watcher missed still lands immediately.
    /// False when it held no session to read.
    @discardableResult
    public func checkSignIn(_ header: String, attempt: UUID) -> Bool {
        if let jar = HoYoLABCookieJar(cookieHeader: header) {
            if accountRuntime.cookieGate.attempt != attempt, signIn.attempt == attempt {
                accountRuntime.cookieGate.reset(attempt: attempt)
            }
            cancelSignInCookieDebounce()
            applySignInCookieDecision(accountRuntime.cookieGate.manualCheck(jar, attempt: attempt))
            return true
        }
        if accountRuntime.cookieGate.attempt == attempt, let pending = accountRuntime.cookieGate.pending {
            cancelSignInCookieDebounce()
            applySignInCookieDecision(accountRuntime.cookieGate.manualCheck(pending, attempt: attempt))
            return true
        }
        advanceSignIn(HoYoLABCookieJar.isAccountOnly(cookieHeader: header) ? .accountOnly(attempt) : .noSession(attempt))
        return false
    }

    private func applySignInCookieDecision(_ decision: PublicSignInCookieGate.Decision) {
        switch decision {
        case .wait:
            break
        case .scheduleDebounce(let attempt):
            cancelSignInCookieDebounce()
            let delay = services.signInCookieDebounce
            accountRuntime.cookieDebounceTask = Task { [weak self] in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self else { return }
                let fired = accountRuntime.cookieGate.debounceFired(attempt: attempt)
                accountRuntime.cookieDebounceTask = nil
                applySignInCookieDecision(fired)
            }
        case .commit(let attempt, let jar):
            cancelSignInCookieDebounce()
            advanceSignIn(.cookies(attempt, jar))
        }
    }

    private func cancelSignInCookieDebounce() {
        accountRuntime.cookieDebounceTask?.cancel()
        accountRuntime.cookieDebounceTask = nil
    }

    public func advanceSignIn(_ event: PublicSignIn.Event) {
        let before = signIn
        signIn = signIn.on(event)
        guard signIn != before else { return }
        switch (before, signIn) {
        case (.reading(_, let jar), .failed(.roles(.captchaRequired))):
            accountRuntime.pendingVerifyJar = jar
        case (_, .idle), (_, .loading), (_, .signedIn):
            cancelSignInCookieDebounce()
            if case .loading = signIn {} else { accountRuntime.cookieGate.reset(attempt: nil) }
            accountRuntime.pendingVerifyJar = nil
        default:
            break
        }
        switch signIn {
        case .reading(let attempt, let jar):
            Task { await readRoles(jar, attempt: attempt) }
        case .saving(let attempt, let jar, let roles, let chosen):
            Task { await save(jar, roles: roles, chosen: chosen, attempt: attempt) }
        default:
            break
        }
    }

    /// A Battle Chronicle verification page for a sign-in attempt whose role lookup hit CAPTCHA (`1034`/`10035`).
    public func signInVerifyPage() -> PublicWebPage? {
        accountRuntime.pendingVerifyJar.map(services.webPages.verify)
    }

    /// Merges refreshed cookies from a sign-in verification sheet into the pending sign-in session.
    public func mergeSignInVerifyCookies(_ header: String) {
        guard let jar = accountRuntime.pendingVerifyJar else { return }
        accountRuntime.pendingVerifyJar = jar.merging(cookieHeader: header)
    }

    /// Retries role lookup after solving a CAPTCHA during sign-in without asking the player to sign in again.
    public func retrySignInAfterVerify() {
        guard let jar = accountRuntime.pendingVerifyJar else { return }
        let attempt = openSignIn()
        advanceSignIn(.cookies(attempt, jar))
    }

    private func readRoles(_ jar: HoYoLABCookieJar, attempt: UUID) async {
        let client = HoYoLABPublicClient(session: services.session, jar: jar, now: services.now)
        do throws(HoYoLABError) {
            advanceSignIn(.rolesRead(attempt, try await client.gameRoles()))
        } catch {
            advanceSignIn(.rolesFailed(attempt, error))
        }
    }

    private func save(_ jar: HoYoLABCookieJar, roles: [GameRole], chosen: GameRole, attempt: UUID) async {
        do throws(HoYoLABVaultError) {
            try services.vault.save(jar)
        } catch {
            advanceSignIn(.saveFailed(attempt))
            return
        }
        let account = jar.accountID
        await write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            for role in roles { archive.profiles.upsert(role, linkedAccount: account) }
            try archive.profiles.select(chosen.uid)
        }
        switchedAccount()
        advanceSignIn(.saved(attempt))
        await refresh()
    }

    /// The puzzle page for a paused read, with this account's session in its cookie store.
    public func verifyPage() -> PublicWebPage? {
        guard case .hoyolab(_, let account) = inputs.account, let jar = try? services.vault.load(account) else {
            return nil
        }
        return services.webPages.verify(jar)
    }

    /// Merges refreshed cookies observed in the Battle Chronicle verification sheet back into Keychain and active session.
    public func mergeVerifyCookies(_ header: String) {
        guard case .hoyolab(_, let account) = inputs.account,
              let existing = try? services.vault.load(account)
        else { return }
        let merged = existing.merging(cookieHeader: header)
        guard merged != existing else { return }
        try? services.vault.save(merged)
        resolveAccount(inputs.archive.profiles.selected)
    }

    public func signOut() {
        guard case .hoyolab(_, let account) = inputs.account else { return }
        try? services.vault.remove(account)
        switchedAccount()
        signIn = .idle
    }

    public func selectProfile(_ uid: GameUID) async {
        guard uid != inputs.uid else { return }
        await write { (archive: inout PublicArchive) throws(PublicArchiveError) in try archive.profiles.select(uid) }
        switchedAccount()
        await refresh()
    }

    private func switchedAccount() {
        resolveAccount(inputs.archive.profiles.selected)
        setGate(inputs.gate.on(.youRetried))
    }

    /// Reads the Enka showcase now, unless Enka still caches the last one.
    public func refreshShowcase() async {
        guard let role = inputs.account.role, !inputs.agentReads.isReading else { return }
        let revision = accountRevision
        inputs.agentReads.isReading = true
        defer { if accountRevision == revision { inputs.agentReads.isReading = false } }
        await readShowcase(role, force: true, revision: revision)
    }

    public func editUID() {
        uidLookup = uidLookup.on(.youEdit)
    }

    public func resetUIDLookup() {
        uidLookup = .editing
    }

    public func lookUpUID(_ uid: GameUID) async {
        uidLookup = uidLookup.on(.youLookUp(uid))
        guard uidLookup == .looking(uid) else { return }
        let client = EnkaZZZClient(session: services.session, tables: .bundled, now: services.now)
        let result: Result<EnkaShowcase, EnkaError>
        do throws(EnkaError) {
            result = .success(try await client.showcase(uid: uid))
        } catch {
            result = .failure(error)
        }
        uidLookup = uidLookup.on(.answered(uid, result))
    }

    /// Adds the showcase you looked up as a Proxy without HoYoLAB, keeping a sign-in it already had.
    public func addLookedUpProxy() async {
        guard case .found(let showcase) = uidLookup, let role = showcase.role else { return }
        let readAt = services.now()
        await write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            archive.profiles.upsert(role, linkedAccount: archive.profiles[role.uid]?.linkedAccount)
            try archive.profiles.select(role.uid)
            archive.recordShowcase(showcase, for: role.uid, readAt: readAt)
        }
        uidLookup = uidLookup.on(.added(role))
        switchedAccount()
        await refresh()
    }

    /// Turning on the first alert asks iOS; a refusal turns the alerts back off and keeps the Live Activity setting.
    public func setNotify(_ settings: PublicNotifySettings) async {
        let asks = settings.wantsAlerts && !inputs.notify.wantsAlerts
        inputs.notify = settings
        if asks, inputs.notifyPermission != .allowed {
            inputs.notifyPermission = await services.notifier.requestPermission()
        }
        if inputs.notifyPermission == .denied {
            inputs.notify = PublicNotifySettings(liveActivity: inputs.notify.liveActivity)
        }
        services.saveNotify(inputs.notify)
    }

    public func backupFile() throws(PublicBackupError) -> PublicBackupFile {
        try PublicBackupCodec.export(inputs.archive, exportedAt: services.now(), timeZone: inputs.region.timeZone)
    }

    /// The exporter wrote `file` to `url`; the ledger remembers where, and a copy stays in the app's Backups folder.
    public func recordExport(_ file: PublicBackupFile, to url: URL) async {
        let ledger = DocumentExportBackupAdapter(storeFolder: services.storeFolder)
        _ = try? ledger.recordExport(of: file, to: url, at: services.now())
        if let phone = LocalFolderBackupAdapter(storeFolder: services.storeFolder, keep: Self.keptPhoneBackups) {
            _ = try? await phone.deliver(file)
        }
        await loadBackupFacts()
    }

    public func readBackup(at url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent
        guard let data = try? Data(contentsOf: url) else {
            backupImport = .failed(.unreadable, fileName: name)
            return
        }
        do throws(PublicBackupError) {
            backupImport = .confirm(try PublicBackupCodec.decode(data), fileName: name)
        } catch {
            backupImport = .failed(error, fileName: name)
        }
    }

    public func importBackup(_ mode: PublicBackupCodec.ImportMode) async {
        guard case .confirm(let backup, _) = backupImport else { return }
        await write { $0 = PublicBackupCodec.applying(backup, to: $0, mode: mode) }
        switchedAccount()
        backupImport = .imported(mode)
        await loadBackupFacts()
    }

    public func dismissBackupImport() {
        backupImport = .idle
    }
}
