import Foundation
import Observation
import StationCore

extension PublicStation {
    public var signInPage: PublicWebPage { services.webPages.signIn }

    /// You tap Sign in or reload the page: a new attempt, so answers for the page you left never land.
    public func openSignIn() -> UUID {
        let attempt = UUID()
        advanceSignIn(.youOpen(attempt))
        return attempt
    }

    /// The page set cookies. Holds partial sessions (`ltoken_v2` without `cookie_token_v2`) until `canRedeemCodes`,
    /// navigation to `act.hoyolab.com` + short debounce, or manual confirmation.
    public func signInCookies(_ header: String, attempt: UUID) {
        applySignInCookieDecision(cookieGate.receive(header, attempt: attempt))
    }

    func signInNavigationStarted(attempt: UUID) {
        guard cookieGate.attempt == attempt else { return }
        cookieGate.navigationStarted(attempt: attempt)
        cancelSignInCookieDebounce()
    }

    /// The sign-in web view finished navigating to `url`.
    public func signInNavigated(to url: URL?, attempt: UUID) {
        applySignInCookieDecision(cookieGate.navigated(to: url, attempt: attempt))
    }

    /// You tapped I'm signed in: the cookie store read again, so a session the watcher missed still lands immediately.
    /// False when it held no session to read.
    @discardableResult
    public func checkSignIn(_ header: String, attempt: UUID) -> Bool {
        guard signIn.attempt == attempt, signIn.canCheck else { return false }
        let decision = cookieGate.manualCheck(header, attempt: attempt)
        if case .commit = decision {
            applySignInCookieDecision(decision)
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
        case (_, .loading(let attempt)):
            cancelSignInCookieDebounce()
            cookieGate.reset(attempt: attempt)
            pendingVerifyJar = nil
        case (.choosing(let attempt, let jar, _), .waiting):
            cookieGate.reset(attempt: attempt, pending: jar)
        case (.reading(let attempt, let jar), .failed(.roles(let error))) where error.canRetryWithSignInSession:
            cookieGate.pauseForRetry(attempt: attempt)
            pendingVerifyJar = jar
        case (_, .idle), (_, .reading), (_, .failed):
            cancelSignInCookieDebounce()
            cookieGate.reset(attempt: nil)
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
        guard case .failed(.roles(.captchaRequired)) = signIn else { return nil }
        return pendingVerifyJar.map(services.webPages.verify)
    }

    /// Merges refreshed cookies from a sign-in verification sheet into the pending sign-in session.
    public func mergeSignInVerifyCookies(_ header: String, attempt: UUID? = nil) {
        guard case .failed(.roles(.captchaRequired)) = signIn, let jar = pendingVerifyJar,
              attempt == nil || attempt == cookieGate.retryAttempt else { return }
        pendingVerifyJar = jar.merging(cookieHeader: header)
    }

    /// Retries role lookup after solving a CAPTCHA during sign-in without asking the player to sign in again.
    @discardableResult
    public func retrySignInAfterVerify(attempt: UUID? = nil) -> UUID? {
        guard case .failed(.roles(.captchaRequired)) = signIn, let current = cookieGate.retryAttempt else { return nil }
        return retrySignInRoleRead(attempt: attempt ?? current)
    }

    /// Retry only the failed request. Reload remains available for signing in with another account.
    @discardableResult
    func retrySignInRoleRead(attempt failed: UUID) -> UUID? {
        guard cookieGate.retryAttempt == failed, let jar = pendingVerifyJar else { return nil }
        let attempt = openSignIn()
        advanceSignIn(.cookies(attempt, jar))
        return attempt
    }

    private func readRoles(_ jar: HoYoLABCookieJar, attempt: UUID) async {
        guard signIn == .reading(attempt, jar) else { return }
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
        admit()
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
    @discardableResult
    public func mergeVerifyCookies(_ header: String) -> Bool {
        guard !isChangingAccount, case .hoyolab(_, let account) = inputs.account,
              let existing = try? services.vault.load(account)
        else { return false }
        let merged = existing.merging(cookieHeader: header)
        guard merged != existing else { return true }
        do throws(HoYoLABVaultError) {
            try services.vault.save(merged)
        } catch {
            StationLog.record(.auth(.verifiedSessionSaveFailed))
            return false
        }
        resolveAccount()
        return true
    }

    /// Signing out the last linked account shows the welcome, whichever Proxy is selected; its Proxies stay.
    @discardableResult
    public func signOut(_ account: HoYoLABAccountID? = nil) async -> Bool {
        await openArchiveIfNeeded()
        guard let store, !isChangingAccount,
              let account = account ?? inputs.archive.profiles.selected?.linkedAccount else { return false }
        isChangingAccount = true
        accountChangeError = nil
        defer { isChangingAccount = false }
        let isLastAccount = Set(inputs.archive.profiles.all.compactMap(\.linkedAccount)) == [account]
        // Saved before the unlink, so the next launch shows the welcome even if the app dies before this returns.
        // Until the unlink reaches the archive, the linked account outranks it.
        if isLastAccount { services.welcome.save(.welcome) }
        do throws(StationPublicStoreError) {
            try await store.unlinkHoYoLAB(account, in: services.vault)
        } catch {
            if isLastAccount { admit() }
            StationLog.record(.auth(.sessionRemovalFailed))
            accountChangeError = error
            return false
        }
        services.saveGate(.open, account)
        await adoptArchive(from: store)
        if isLastAccount { showWelcome() }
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
        await restoreCachedCheckInAsync()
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
        let revision = UUID()
        uidLookupRevision = revision
        let tables = await enkaTables.tables
        guard !Task.isCancelled, uidLookupRevision == revision, uidLookup == .looking(uid) else { return }
        let client = EnkaZZZClient(session: services.session, tables: tables, now: services.now)
        let result: Result<EnkaShowcase, EnkaError>
        do throws(EnkaError) {
            result = .success(try await client.showcase(uid: uid))
        } catch {
            result = .failure(error)
        }
        // The UID alone can't tell this answer from a later lookup of the same UID.
        guard uidLookupRevision == revision else { return }
        uidLookup = uidLookup.on(.answered(uid, result))
    }

    /// Adds the showcase you looked up as a Proxy without HoYoLAB, keeping a sign-in it already had.
    public func addLookedUpProxy() async {
        guard !isChangingAccount, case .found(let showcase) = uidLookup, let role = showcase.role else { return }
        isChangingAccount = true
        let readAt = services.now()
        let catalog = inputs.catalog
        let saved = await write { [clock = services.now] (archive: inout PublicArchive) throws(PublicArchiveError) in
            archive.profiles.upsert(role, linkedAccount: archive.profiles[role.uid]?.linkedAccount)
            try archive.profiles.select(role.uid)
            archive.recordShowcase(showcase, for: role.uid, readAt: readAt, now: clock(), catalog: catalog)
        }
        isChangingAccount = false
        guard saved else { return }
        uidLookup = uidLookup.on(.added(role))
        admit()
        await reloadSelectedProfile()
    }
}

private extension HoYoLABError {
    var canRetryWithSignInSession: Bool {
        switch self {
        case .captchaRequired, .offline, .cancelled, .maintenance, .rateLimited: true
        case .httpError(let status): status < 0 || status == 408 || status >= 500
        case .sessionExpired, .chroniclePrivate, .decodeError: false
        }
    }
}
