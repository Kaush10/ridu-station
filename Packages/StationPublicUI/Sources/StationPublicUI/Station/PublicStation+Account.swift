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

extension PublicStation {
    static let keptPhoneBackups = 7

    func startAccount() {
        inputs.notify = services.loadNotify()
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

    /// The Account sheet opened: whether iOS allows alerts, and the backup facts.
    public func loadAccount() async {
        inputs.notifyPermission = await services.notifier.permission()
        await loadBackupFacts()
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
        advanceSignIn(.youOpen(attempt))
        return attempt
    }

    /// The page set cookies. Only a header with the HoYoLAB session in it moves the flow on.
    public func signInCookies(_ header: String, attempt: UUID) {
        guard let jar = HoYoLABCookieJar(cookieHeader: header) else { return }
        advanceSignIn(.cookies(attempt, jar))
    }

    /// You tapped I'm signed in: the cookie store read again, so a session the watcher missed still lands.
    /// False when it held no session to read.
    @discardableResult
    public func checkSignIn(_ header: String, attempt: UUID) -> Bool {
        if let jar = HoYoLABCookieJar(cookieHeader: header) {
            advanceSignIn(.cookies(attempt, jar))
            return true
        }
        advanceSignIn(HoYoLABCookieJar.isAccountOnly(cookieHeader: header) ? .accountOnly(attempt) : .noSession(attempt))
        return false
    }

    public func advanceSignIn(_ event: PublicSignIn.Event) {
        let before = signIn
        signIn = signIn.on(event)
        guard signIn != before else { return }
        switch signIn {
        case .reading(let attempt, let jar):
            Task { await readRoles(jar, attempt: attempt) }
        case .saving(let attempt, let jar, let roles, let chosen):
            Task { await save(jar, roles: roles, chosen: chosen, attempt: attempt) }
        default:
            break
        }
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

    /// Signing out removes only the session; the profiles, the archive and the widgets keep the last reads.
    public func signOut() {
        guard case .hoyolab(_, let account) = inputs.account else { return }
        try? services.vault.remove(account)
        resolveAccount(inputs.archive.profiles.selected)
        inputs.checkIn = nil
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
        inputs.checkIn = nil
        inputs.agentReads = AgentReads()
        setGate(inputs.gate.on(.youRetried))
    }

    /// Reads the Enka showcase now, unless Enka still caches the last one.
    public func refreshShowcase() async {
        guard let role = inputs.account.role, !inputs.agentReads.isReading else { return }
        inputs.agentReads.isReading = true
        defer { inputs.agentReads.isReading = false }
        await readShowcase(role, force: true)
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
