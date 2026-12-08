import Foundation
import Observation
import StationCore

extension PublicStation {
    public var signInPage: PublicWebPage { services.webPages.signIn }

    /// You tap Sign in or reload the page: a new attempt, so answers for the page you left never land.
    public func openSignIn() -> UUID {
        let attempt = UUID()
        cancelSignInCookieDebounce()
        cookieGate.reset(attempt: attempt)
        pendingVerifyJar = nil
        advanceSignIn(.youOpen(attempt))
        return attempt
    }

    /// The page set cookies. Holds partial sessions (`ltoken_v2` without `cookie_token_v2`) until `canRedeemCodes`,
    /// navigation to `act.hoyolab.com` + short debounce, or manual confirmation.
    public func signInCookies(_ header: String, attempt: UUID, pageURL: URL? = nil) {
        guard let jar = HoYoLABCookieJar(cookieHeader: header) else { return }
        if cookieGate.attempt != attempt, signIn.attempt == attempt {
            cookieGate.reset(attempt: attempt)
        }
        applySignInCookieDecision(cookieGate.receive(jar, attempt: attempt, pageURL: pageURL))
    }

    /// The sign-in web view finished navigating to `url`.
    public func signInNavigated(to url: URL?, attempt: UUID) {
        if cookieGate.attempt != attempt, signIn.attempt == attempt {
            cookieGate.reset(attempt: attempt)
        }
        applySignInCookieDecision(cookieGate.navigated(to: url, attempt: attempt))
    }

    /// You tapped I'm signed in: the cookie store read again, so a session the watcher missed still lands immediately.
    /// False when it held no session to read.
    @discardableResult
    public func checkSignIn(_ header: String, attempt: UUID) -> Bool {
        if let jar = HoYoLABCookieJar(cookieHeader: header) {
            if cookieGate.attempt != attempt, signIn.attempt == attempt {
                cookieGate.reset(attempt: attempt)
            }
            cancelSignInCookieDebounce()
            applySignInCookieDecision(cookieGate.manualCheck(jar, attempt: attempt))
            return true
        }
        if cookieGate.attempt == attempt, let pending = cookieGate.pending {
            cancelSignInCookieDebounce()
            applySignInCookieDecision(cookieGate.manualCheck(pending, attempt: attempt))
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
            cookieDebounceTask = Task { [weak self] in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self else { return }
                let fired = cookieGate.debounceFired(attempt: attempt)
                cookieDebounceTask = nil
                applySignInCookieDecision(fired)
            }
        case .commit(let attempt, let jar):
            cancelSignInCookieDebounce()
            advanceSignIn(.cookies(attempt, jar))
        }
    }

    private func cancelSignInCookieDebounce() {
        cookieDebounceTask?.cancel()
        cookieDebounceTask = nil
    }

    public func advanceSignIn(_ event: PublicSignIn.Event) {
        let before = signIn
        signIn = signIn.on(event)
        guard signIn != before else { return }
        switch (before, signIn) {
        case (.reading(_, let jar), .failed(.roles(.captchaRequired))):
            pendingVerifyJar = jar
        case (_, .idle), (_, .loading), (_, .signedIn):
            cancelSignInCookieDebounce()
            if case .loading = signIn {} else { cookieGate.reset(attempt: nil) }
            pendingVerifyJar = nil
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
        pendingVerifyJar.map(services.webPages.verify)
    }

    /// Merges refreshed cookies from a sign-in verification sheet into the pending sign-in session.
    public func mergeSignInVerifyCookies(_ header: String) {
        guard let jar = pendingVerifyJar else { return }
        pendingVerifyJar = jar.merging(cookieHeader: header)
    }

    /// Retries role lookup after solving a CAPTCHA during sign-in without asking the player to sign in again.
    public func retrySignInAfterVerify() {
        guard let jar = pendingVerifyJar else { return }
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
        await openArchiveIfNeeded()
        guard signIn.attempt == attempt else { return }
        guard let store, !isChangingAccount else {
            advanceSignIn(.saveFailed(attempt, .archive))
            return
        }
        isChangingAccount = true
        do throws(StationPublicStoreError) {
            try await store.linkHoYoLAB(jar, roles: roles, selecting: chosen.uid, in: services.vault)
        } catch {
            isChangingAccount = false
            switch error {
            case .keychain:
                StationLog.record(.auth(.sessionSaveFailed))
                advanceSignIn(.saveFailed(attempt, .keychain))
            default:
                writeError = error
                advanceSignIn(.saveFailed(attempt, .archive))
            }
            return
        }
        services.saveGate(.open, jar.accountID)
        await adoptArchive(from: store, forceAccountResolution: true)
        isChangingAccount = false
        setGate(.open)
        writeError = nil
        advanceSignIn(.saved(attempt))
        await reloadSelectedProfile()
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
        guard !isChangingAccount, case .hoyolab(_, let account) = inputs.account,
              let existing = try? services.vault.load(account)
        else { return }
        let merged = existing.merging(cookieHeader: header)
        guard merged != existing else { return }
        do throws(HoYoLABVaultError) {
            try services.vault.save(merged)
        } catch {
            StationLog.record(.auth(.verifiedSessionSaveFailed))
            return
        }
        resolveAccount()
    }

    @discardableResult
    public func signOut(_ account: HoYoLABAccountID? = nil) async -> Bool {
        await openArchiveIfNeeded()
        guard let store, !isChangingAccount,
              let account = account ?? inputs.archive.profiles.selected?.linkedAccount else { return false }
        isChangingAccount = true
        accountChangeError = nil
        defer { isChangingAccount = false }
        do throws(StationPublicStoreError) {
            try await store.unlinkHoYoLAB(account, in: services.vault)
        } catch {
            StationLog.record(.auth(.sessionRemovalFailed))
            accountChangeError = error
            return false
        }
        services.saveGate(.open, account)
        await adoptArchive(from: store)
        await publishWidgetFacts()
        watchBridge.syncSelection()
        return true
    }

    public func selectProfile(_ uid: GameUID) async {
        await openArchiveIfNeeded()
        guard uid != inputs.uid, !isChangingAccount else { return }
        isChangingAccount = true
        let saved = await write { (archive: inout PublicArchive) throws(PublicArchiveError) in try archive.profiles.select(uid) }
        isChangingAccount = false
        guard saved else { return }
        await reloadSelectedProfile()
    }

    func reloadSelectedProfile() async {
        watchBridge.syncSelection()
        await publishWidgetFacts()
        await refresh()
        await publishWidgetFacts()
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
        let tables = await enkaTables.tables
        guard !Task.isCancelled, uidLookup == .looking(uid) else { return }
        let client = EnkaZZZClient(session: services.session, tables: tables, now: services.now)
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
        guard !isChangingAccount, case .found(let showcase) = uidLookup, let role = showcase.role else { return }
        isChangingAccount = true
        let readAt = services.now()
        let catalog = inputs.catalog
        let saved = await write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            archive.profiles.upsert(role, linkedAccount: archive.profiles[role.uid]?.linkedAccount)
            try archive.profiles.select(role.uid)
            archive.recordShowcase(showcase, for: role.uid, readAt: readAt, catalog: catalog)
        }
        isChangingAccount = false
        guard saved else { return }
        uidLookup = uidLookup.on(.added(role))
        await reloadSelectedProfile()
    }
}
