import Foundation
import StationCore
import Synchronization
import Testing
@testable import StationPublicUI

/// Two stations made from the same services share the folder, the vault and the decision: the second is the next launch.
struct WelcomeLifecycleTests {
    private let session = "ltoken_v2=fixture-ltoken; ltuid_v2=200000042; cookie_token_v2=fixture-cookie-token; account_mid_v2=fixture-mid"

    // MARK: First run

    @Test func aNewInstallWaitsAtTheWelcomeUntilYouContinueAsAGuest() async throws {
        let services = try PublicFixture.services(for: .todayColdStart, welcome: .inMemory())
        let station = PublicStation(services: services)
        #expect(station.welcomeState == .loading)
        station.continueAsGuest()
        #expect(station.welcomeState == .loading)

        await station.start()
        #expect(station.welcomeState == .welcome)
        #expect(await launch(services).welcomeState == .welcome)

        station.continueAsGuest()
        #expect(station.welcomeState == .admitted)
        #expect(station.inputs.account == .none)
        #expect(await launch(services).welcomeState == .admitted)
    }

    @Test func theWelcomeComesFromTheArchiveWhileEveryFeedIsStillOut() async throws {
        // Left open: a feed that opens its request on a closed session raises and ends the whole test process.
        let held = PublicFixtureProtocol.session { _ in .hold }
        let services = replacing(try PublicFixture.services(for: .accountSignIn, welcome: .inMemory()), session: held)
        let station = PublicStation(services: services)
        let opening = Task { await station.start() }
        defer { opening.cancel() }

        try await until { station.welcomeState != .loading }
        #expect(station.welcomeState == .welcome)
        #expect(station.launchReadiness == .booting)
    }

    @Test func anInstallFromBeforeTheWelcomeKeepsItsProfilesAndGuestPlans() async throws {
        let linked = try PublicFixture.services(for: .account, welcome: .inMemory())
        #expect(await launch(linked).welcomeState == .admitted)

        let guest = try PublicFixture.services(for: .todayColdStart)
        await launch(guest).stepPity(on: .exclusive, by: 12)
        let updated = await launch(replacing(guest, welcome: .inMemory()))
        #expect(updated.welcomeState == .admitted)
        #expect(updated.inputs.uid == nil)
        #expect(await PullsBoard(updated.inputs).dials[0].pity == 12)
    }

    @Test func anArchiveThatWontOpenIsNotANewInstall() async throws {
        let services = try PublicFixture.services(for: .today, welcome: .inMemory())
        let file = services.storeFolder.appending(path: StationPublicStore.archiveFileName)

        try Data(#"{"schemaVersion":2}"#.utf8).write(to: file)
        let newer = await launch(services)
        #expect(newer.writeError == .newerSchema(found: 2, supported: 1))
        #expect(newer.welcomeState == .admitted)
        #expect(services.welcome.load() == nil)
        #expect(await launch(replacing(services, welcome: .inMemory(.welcome))).welcomeState == .welcome)

        try Data("not an archive".utf8).write(to: file)
        let damaged = await launch(services)
        #expect(damaged.quarantinedArchive != nil)
        #expect(damaged.welcomeState == .admitted)
        #expect(await launch(services).welcomeState == .admitted)
    }

    @Test func coldStartFixturesOpenPastTheWelcome() async throws {
        for scene in [PublicFixtureScene.todayColdStart, .accountColdStart, .agentsColdStart] {
            #expect(try await openScene(scene).welcomeState == .admitted)
        }
    }

    // MARK: Signing in

    @Test func hoYoLABAdmitsOnceItsSessionIsSavedAndBeforeItsReads() async throws {
        let base = try PublicFixture.services(for: .accountSignIn, welcome: .inMemory())
        let fixture = PublicFixture.accountRouter(PublicFixtureScene.accountSignIn.setup)
        let onlyRoles = PublicFixtureProtocol.session { request in
            request.url?.host() == "api-account-os.hoyolab.com" ? fixture(request) : .hold
        }
        // Left open, as above: signing in starts reads this test can't await.
        let storage = ScriptedVault()
        let services = replacing(base, vault: PublicKeychainVault(storage: storage), session: onlyRoles)
        let station = PublicStation(services: services)
        await station.openArchiveIfNeeded()

        storage.refuses.withLock { $0 = true }
        signIn(to: station)
        try await until { station.signIn == .failed(.keychain) }
        #expect(station.welcomeState == .welcome)
        #expect(services.welcome.load() == nil)

        storage.refuses.withLock { $0 = false }
        signIn(to: station)
        try await until { station.signIn == .signedIn(fixtureRole) }
        #expect(station.welcomeState == .admitted)
        #expect(station.inputs.today == nil)

        let relaunched = PublicStation(services: services)
        await relaunched.openArchiveIfNeeded()
        #expect(relaunched.welcomeState == .admitted)
        #expect(relaunched.inputs.account == .hoyolab(fixtureRole, fixtureAccount))
    }

    @Test func aUIDAdmitsWhenItsProxyIsAddedNotWhenItIsFound() async throws {
        let services = try PublicFixture.services(for: .accountUID, welcome: .inMemory())
        let station = await launch(services)
        await station.lookUpUID(try #require(PublicUIDLookup.uid(from: "1300002186")))
        guard case .found = station.uidLookup else {
            Issue.record("expected a showcase, got \(station.uidLookup)")
            return
        }
        #expect(station.welcomeState == .welcome)

        await station.addLookedUpProxy()
        #expect(station.welcomeState == .admitted)
        #expect(await launch(services).welcomeState == .admitted)
    }

    @Test func aRestoredBackupAdmits() async throws {
        let file = try await openScene(.account).backupFile()
        let services = try PublicFixture.services(for: .accountColdStart, welcome: .inMemory())
        let station = await launch(services)
        station.backupImport = .confirm(try PublicBackupCodec.decode(file.data), fileName: file.fileName)
        #expect(station.welcomeState == .welcome)

        await station.importBackup(.replace)
        #expect(station.welcomeState == .admitted)
        #expect(station.inputs.uid == fixtureRole.uid)
    }

    @Test func continuingAsAGuestDropsTheSignInLeftOpen() async throws {
        let station = await launch(try PublicFixture.services(for: .accountSignIn, welcome: .inMemory()))
        let attempt = station.openSignIn()
        station.advanceSignIn(.pageLoaded(attempt))

        station.continueAsGuest()
        station.signInCookies(session, attempt: attempt)
        station.advanceSignIn(.rolesRead(attempt, [fixtureRole]))

        #expect(station.signIn == .idle)
        #expect(station.inputs.archive.profiles.all.isEmpty)
        #expect(station.welcomeState == .admitted)
    }

    // MARK: Signing out

    @Test func signingOutTheLastAccountShowsTheWelcomeAcrossLaunchesAndKeepsItsProxies() async throws {
        let services = try PublicFixture.services(for: .account, welcome: .inMemory())
        let station = await launch(services)
        let pulls = station.inputs.archive.pulls
        let attempt = station.openSignIn()
        station.advanceSignIn(.pageLoaded(attempt))

        #expect(await station.signOut())
        #expect(station.welcomeState == .welcome)
        station.signInCookies(session, attempt: attempt)
        #expect(station.signIn == .idle)

        let relaunched = await launch(services)
        #expect(relaunched.welcomeState == .welcome)
        #expect(relaunched.inputs.account == .uidOnly(fixtureRole))
        #expect(relaunched.inputs.archive.profiles.all.count == 2)

        relaunched.continueAsGuest()
        #expect(relaunched.inputs.archive.pulls == pulls)
        #expect(relaunched.inputs.account == .uidOnly(fixtureRole))
        #expect(await launch(services).welcomeState == .admitted)
    }

    @Test func onlyTheLastLinkedAccountEndsTheStayWhicheverProxyIsSelected() async throws {
        let services = try PublicFixture.services(for: .accountMulti, welcome: .inMemory())
        let station = await launch(services)
        let first = PublicFixture.jar.accountID
        let second = PublicFixture.AccountSetup.secondJar.accountID
        let showcase = PublicFixture.AccountSetup.multiShowcaseRole
        await station.selectProfile(showcase.uid)

        #expect(await station.signOut(first))
        #expect(station.welcomeState == .admitted)
        #expect(await station.signOut(first))
        #expect(station.welcomeState == .admitted)
        #expect(await launch(services).welcomeState == .admitted)

        #expect(await station.signOut(second))
        #expect(station.welcomeState == .welcome)
        #expect(station.inputs.account == .uidOnly(showcase))
        #expect(await launch(services).welcomeState == .welcome)
    }

    @Test func aStaleProfileSelectionCannotBypassTheWelcome() async throws {
        let services = try PublicFixture.services(for: .account, welcome: .inMemory())
        let station = await launch(services)
        #expect(await station.signOut())

        await station.selectProfile(fixtureRole.uid)
        #expect(station.welcomeState == .welcome)
        #expect(await launch(services).welcomeState == .welcome)
    }

    @Test func aSignOutTheKeychainRefusesChangesNothing() async throws {
        let storage = ScriptedVault()
        let services = try linkedServices(storage)
        let station = await launch(services)
        storage.refuses.withLock { $0 = true }

        #expect(await !station.signOut())
        #expect(station.accountChangeError == .keychain(.keychain(status: -1)))
        #expect(station.welcomeState == .admitted)
        #expect(station.inputs.account == .hoyolab(fixtureRole, fixtureAccount))
        #expect(services.welcome.load() == .admitted)
    }

    /// The decision as it stood while the Keychain dropped the session is what a launch finds if the app died there.
    @Test func aSignOutCutShortFollowsWhatReachedTheArchive() async throws {
        let storage = ScriptedVault()
        let services = try linkedServices(storage)
        let station = await launch(services)
        let found = Mutex<PublicWelcomeDecision?>(nil)
        storage.onRemove.withLock { $0 = { found.withLock { $0 = services.welcome.load() } } }
        #expect(await station.signOut())
        let decision = found.withLock { $0 }

        #expect(await launch(replacing(services, welcome: .inMemory(decision))).welcomeState == .welcome)
        let stillLinked = try PublicFixture.services(for: .account, welcome: .inMemory(decision))
        #expect(await launch(stillLinked).welcomeState == .admitted)
    }

    // MARK: The saved decision

    @Test func theDecisionSurvivesInItsDefaultsSuite() throws {
        let suite = "RiduStation.WelcomeLifecycleTests.\(UUID())"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let store = PublicWelcomeStore.defaults { UserDefaults(suiteName: suite) ?? .standard }
        #expect(store.load() == nil)

        for decision in [PublicWelcomeDecision.welcome, .admitted] {
            store.save(decision)
            #expect(PublicWelcomeStore.defaults { UserDefaults(suiteName: suite) ?? .standard }.load() == decision)
        }
    }

    // MARK: Support

    private func launch(_ services: PublicServices) async -> PublicStation {
        let station = PublicStation(services: services)
        await station.start()
        return station
    }

    private func signIn(to station: PublicStation) {
        let attempt = station.openSignIn()
        station.advanceSignIn(.pageLoaded(attempt))
        station.signInCookies(session, attempt: attempt)
    }

    private func linkedServices(_ storage: ScriptedVault) throws -> PublicServices {
        let vault = PublicKeychainVault(storage: storage)
        try vault.save(PublicFixture.jar)
        return replacing(try PublicFixture.services(for: .account, welcome: .inMemory()), vault: vault)
    }

    private func replacing(_ base: PublicServices, vault: PublicKeychainVault? = nil, session: URLSession? = nil,
                           welcome: PublicWelcomeStore? = nil) -> PublicServices {
        PublicServices(storeFolder: base.storeFolder, vault: vault ?? base.vault, session: session ?? base.session,
                       now: base.now, eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI,
                       catalogURL: base.catalogURL, fallbackRegion: base.fallbackRegion, loadGate: base.loadGate,
                       saveGate: base.saveGate, remoteArt: false, notifier: base.notifier, loadNotify: base.loadNotify,
                       saveNotify: base.saveNotify, webPages: base.webPages, cloudKit: .noEntitlement,
                       welcome: welcome ?? base.welcome, buildRequestPause: .zero)
    }

    private func until(_ predicate: () -> Bool) async throws {
        for _ in 0..<400 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(predicate())
    }
}

/// A vault that refuses changes on request and reports each removal before making it.
nonisolated private final class ScriptedVault: SecretStorage {
    let refuses = Mutex(false)
    let onRemove = Mutex<@Sendable () -> Void>({})
    private let storage = MemorySecretStorage()

    private func allowChange() throws(HoYoLABVaultError) {
        if refuses.withLock({ $0 }) { throw .keychain(status: -1) }
    }

    func read(account: String) throws(HoYoLABVaultError) -> Data? { try storage.read(account: account) }

    func write(_ secret: Data, account: String) throws(HoYoLABVaultError) {
        try allowChange()
        try storage.write(secret, account: account)
    }

    func remove(account: String) throws(HoYoLABVaultError) {
        let report = onRemove.withLock { $0 }
        report()
        try allowChange()
        try storage.remove(account: account)
    }

    func accounts() throws(HoYoLABVaultError) -> [String] { try storage.accounts() }
}
