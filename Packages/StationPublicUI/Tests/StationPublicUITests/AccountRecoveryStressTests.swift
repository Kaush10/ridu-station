import Foundation
import StationCore
import Synchronization
import Testing
@testable import StationPublicUI

/// Answers that arrive out of order, and failures that clear up before the next launch.
struct AccountRecoveryStressTests {
    // MARK: Retry

    @Test func aRetryReadsAgainWhenAReadIsAlreadyInFlight() async throws {
        let scene = PublicFixtureScene.accountExpired
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let notes = Mutex(0)
        let session = PublicFixtureProtocol.session { request in
            guard request.url?.lastPathComponent == "note" else { return fixture(request) }
            let count = notes.withLock { $0 += 1; return $0 }
            return count == 1 ? .late(0.3, .file("note.json")) : .file("note.json")
        }
        defer { session.invalidateAndCancel() }
        let elapsed = HoYoLABReadGate.retryLater(.offline, at: base.now().addingTimeInterval(-1))
        let station = PublicStation(services: replacing(base, session: session, loadGate: { _ in elapsed }))
        let opening = Task { await station.start() }
        defer { opening.cancel() }
        try await until { notes.withLock { $0 } == 1 }

        await station.retryReads()
        #expect(station.inputs.gate == .open)
        #expect(station.inputs.today?.readAt == america(12, 4, 9, 41))
        #expect(!station.inputs.isReading)

        await opening.value
        #expect(notes.withLock { $0 } == 2)
        #expect(station.inputs.gate == .open)
        #expect(!station.inputs.isReading)
    }

    @Test func anAcceptedCheckInKeepsItsReceiptWhenAReadFailsMeanwhile() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let signing = Mutex(false)
        let session = PublicFixtureProtocol.session { request in
            guard request.url?.lastPathComponent == "sign", let reply = fixture(request) else { return fixture(request) }
            signing.withLock { $0 = true }
            return .late(0.3, reply)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacing(base, session: session))
        await station.start()
        #expect(station.inputs.checkIn?.signedToday == false)

        let claim = Task { await station.performCheckIn() }
        try await until { signing.withLock { $0 } }
        let offline = HoYoLABReadGate.open.on(.readFailed(.offline, at: station.now()))
        station.setGate(offline)

        #expect(await claim.value == .signed)
        #expect(station.inputs.checkIn?.signedToday == true)
        #expect(station.inputs.checkIn?.totalDays == 4)
        #expect(station.checkInAction == .idle)
        #expect(station.inputs.gate == offline)
    }

    @Test func aLateAnswerToAnEarlierLookupOfTheSameUIDNeverLands() async throws {
        let scene = PublicFixtureScene.accountUID
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let lookups = Mutex(0)
        let session = PublicFixtureProtocol.session { request in
            guard request.url?.host() == "enka.network" else { return fixture(request) }
            let count = lookups.withLock { $0 += 1; return $0 }
            return count == 1 ? .late(0.3, .failure(.notConnectedToInternet)) : .late(0.9, .file("agents-enka.json"))
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacing(base, session: session))
        await station.start()
        let uid = try #require(PublicUIDLookup.uid(from: "1300002186"))

        let earlier = Task { await station.lookUpUID(uid) }
        try await until { lookups.withLock { $0 } == 1 }
        station.editUID()
        let current = Task { await station.lookUpUID(uid) }
        try await until { lookups.withLock { $0 } == 2 }

        await earlier.value
        #expect(station.uidLookup == .looking(uid))
        await current.value
        guard case .found(let showcase) = station.uidLookup else {
            Issue.record("expected a showcase, got \(station.uidLookup)")
            return
        }
        #expect(showcase.player.uid == uid)
    }

    // MARK: Finishing a HoYoLAB check

    /// The verify fixture with a `note` answer the test changes between retries.
    private func verifyStation(_ note: FixtureReply) async throws
        -> (station: PublicStation, answer: @Sendable (FixtureReply) -> Void, reads: @Sendable () -> Int) {
        let scene = PublicFixtureScene.accountVerify
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let state = NoteReplies(note)
        let session = PublicFixtureProtocol.session { request in
            request.url?.lastPathComponent == "note" ? state.next() : fixture(request)
        }
        let station = PublicStation(services: replacing(base, session: session))
        await station.start()
        try #require(station.inputs.gate == .paused(.captchaRequired(retcode: 1034), since: america(12, 4, 8, 53)))
        return (station, { state.set($0) }, { state.count })
    }

    private func retcode(_ code: Int) -> FixtureReply { .data(Data(#"{"retcode":\#(code)}"#.utf8)) }

    @Test(arguments: [
        (1034, AccountVerifyFailure.Action.verify, "HoYoLAB still needs its check. Complete it, then tap Done."),
        (10102, AccountVerifyFailure.Action.verify,
         "Battle Chronicle is still private. Turn on public game records, then tap Done."),
        (-100, AccountVerifyFailure.Action.signIn, "Your HoYoLAB session expired. Sign in again to resume."),
    ])
    func aRefusedCheckKeepsItsReasonUntilHoYoLABAnswers(code: Int, action: AccountVerifyFailure.Action,
                                                         reason: String) async throws {
        let (station, answer, reads) = try await verifyStation(retcode(code))
        let revision = station.accountRevision

        for count in 1...2 {
            let failure = await AccountVerifyFailure.retrying(station, revision: revision)
            #expect(failure == AccountVerifyFailure(reason: reason, action: action, code: code))
            #expect(reads() == count)
        }
        #expect(station.inputs.today?.readAt == america(12, 4, 8, 53))

        answer(.file("note.json"))
        #expect(await AccountVerifyFailure.retrying(station, revision: revision) == nil)
        #expect(station.inputs.gate == .open)
        #expect(station.inputs.today?.readAt == america(12, 4, 9, 41))
    }

    @Test func anOfflineCheckCanTryAgainWithoutAnotherPuzzle() async throws {
        let (station, answer, _) = try await verifyStation(.failure(.notConnectedToInternet))
        let revision = station.accountRevision

        #expect(await AccountVerifyFailure.retrying(station, revision: revision)
                == AccountVerifyFailure(reason: "Can't reach HoYoLAB. Check your connection and try again.", action: .retry))

        answer(.file("note.json"))
        #expect(await AccountVerifyFailure.retrying(station, revision: revision) == nil)
        #expect(station.inputs.today?.readAt == america(12, 4, 9, 41))
    }

    @Test func aBusyHoYoLABNamesTheWaitAndOffersNoRetry() async throws {
        let (station, answer, _) = try await verifyStation(retcode(-110))
        let revision = station.accountRevision
        #expect(await AccountVerifyFailure.retrying(station, revision: revision)
                == AccountVerifyFailure(reason: "HoYoLAB is busy. Try again after 9:56 AM.", action: nil))

        answer(.status(503))
        #expect(await AccountVerifyFailure.retrying(station, revision: revision)
                == AccountVerifyFailure(reason: "HoYoLAB is under maintenance. Back about 10:11 AM.", action: nil))
    }

    @Test func anOpenGateWithoutANewReadingIsNotASuccess() async throws {
        let (station, _, _) = try await verifyStation(.failure(.cancelled))

        let failure = await AccountVerifyFailure.retrying(station, revision: station.accountRevision)
        #expect(station.inputs.gate == .open)
        #expect(failure == AccountVerifyFailure(reason: "Couldn't refresh HoYoLAB. Try again.", action: .retry))
    }

    @Test func aProxySwitchDuringOrBeforeTheRetryNeverPassesForSuccess() async throws {
        let (station, _, reads) = try await verifyStation(.hold)
        let revision = station.accountRevision
        let asia = try #require(GameUID(rawValue: "1300002186"))

        let retry = Task { await AccountVerifyFailure.retrying(station, revision: revision) }
        defer { retry.cancel() }
        try await until { reads() == 1 }
        await station.selectProfile(asia)
        let changed = AccountVerifyFailure(reason: "This account changed before HoYoLAB answered.", action: nil)
        #expect(await retry.value == changed)
        #expect(station.inputs.uid == asia)
        #expect(station.inputs.gate == .open)

        #expect(await AccountVerifyFailure.retrying(station, revision: revision) == changed)
        #expect(reads() == 1)
    }

    // MARK: Coming back

    @Test func aSessionTheKeychainWithheldAtLaunchReturnsOnResume() async throws {
        let base = try PublicFixture.services(for: .account, welcome: .inMemory())
        let storage = WithholdingVault()
        let vault = PublicKeychainVault(storage: storage)
        try vault.save(PublicFixture.jar)
        storage.withholds.withLock { $0 = true }
        let station = PublicStation(services: replacing(base, vault: vault))
        await station.start()
        #expect(station.inputs.account == .uidOnly(fixtureRole))
        #expect(station.welcomeState == .admitted)

        await station.resumed()
        #expect(station.inputs.account == .uidOnly(fixtureRole))

        storage.withholds.withLock { $0 = false }
        await station.resumed()
        #expect(station.inputs.account == .hoyolab(fixtureRole, fixtureAccount))
        #expect(station.inputs.checkIn?.signedToday == false)
        #expect(!station.inputs.isReading)
    }

    @Test func reconnectingRefreshesFeedsAndOnlyReopensAnOfflineGate() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let offline = Mutex(true)
        let session = PublicFixtureProtocol.session { request in
            offline.withLock { $0 } ? .failure(.notConnectedToInternet) : fixture(request)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacing(base, session: session))
        await station.start()
        #expect(station.inputs.isOffline)
        #expect(AccountBoard(station.inputs).hoyolab?.action == .reconnect)

        offline.withLock { $0 = false }
        await station.retryConnection()
        #expect(!station.inputs.isOffline)
        #expect(station.inputs.gate == .open)
        #expect(AccountBoard(station.inputs).hoyolab?.action == .refreshHoYoLAB)

        let paused = HoYoLABReadGate.paused(.sessionExpired(retcode: -100), since: base.now())
        station.setGate(paused)
        await station.retryConnection()
        #expect(station.inputs.gate == paused)
    }

    @Test func aGuestWhoLaunchedOfflineGetsTheFeedsOnTheNextResume() async throws {
        let scene = PublicFixtureScene.todayColdStart
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let offline = Mutex(true)
        let session = PublicFixtureProtocol.session { request in
            offline.withLock { $0 } ? .failure(.notConnectedToInternet) : fixture(request)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacing(base, session: session))
        await station.start()
        #expect(station.inputs.isOffline)
        await station.stepPity(on: .exclusive, by: 12)

        offline.withLock { $0 = false }
        await station.resumed()
        #expect(!station.inputs.isOffline)
        #expect(station.inputs.uid == nil)
        #expect(await PullsBoard(station.inputs).dials[0].pity == 12)
    }

    // MARK: Signing in and out

    @Test func guestPlansSurviveAFailedSignInItsRetryAndTheSignOut() async throws {
        let scene = PublicFixtureScene.accountSignIn
        let base = try PublicFixture.services(for: scene, welcome: .inMemory(.admitted))
        let fixture = PublicFixture.accountRouter(scene.setup)
        let offline = Mutex(true)
        let session = PublicFixtureProtocol.session { request in
            if request.url?.lastPathComponent == "getUserGameRolesByCookie", offline.withLock({ $0 }) {
                return .failure(.notConnectedToInternet)
            }
            return fixture(request)
        }
        defer { session.invalidateAndCancel() }
        let services = replacing(base, session: session)
        let station = PublicStation(services: services)
        await station.start()
        await station.stepPity(on: .exclusive, by: 12)

        let attempt = begin(station)
        try await until { station.signIn == .failed(.roles(.offline)) }
        #expect(station.inputs.account == .none)
        #expect(try services.vault.accounts().isEmpty)
        #expect(await PullsBoard(station.inputs).dials[0].pity == 12)

        offline.withLock { $0 = false }
        try #require(station.retrySignInRoleRead(attempt: attempt) != nil)
        try await until { station.signIn == .signedIn(fixtureRole) && station.inputs.today != nil && !station.inputs.isReading }
        #expect(await PullsBoard(station.inputs).dials[0].pity == 12)

        #expect(await station.signOut())
        #expect(station.welcomeState == .welcome)
        let relaunched = PublicStation(services: services)
        await relaunched.start()
        relaunched.continueAsGuest()
        #expect(relaunched.inputs.account == .uidOnly(fixtureRole))
        #expect(await PullsBoard(relaunched.inputs).dials[0].pity == 12)
    }

    @Test func aSignInWhoseSheetClosedWhileSavingCanOpenAgain() async throws {
        let station = try await openScene(.accountSignIn)
        _ = begin(station)
        try await until { station.signIn == .signedIn(fixtureRole) && !station.inputs.isReading }

        #expect(station.signIn.canReload)
        let next = station.openSignIn()
        #expect(station.signIn == .loading(next))
        station.advanceSignIn(.pageLoaded(next))
        #expect(station.signIn == .waiting(next))
    }

    @Test func signingOutTwiceAtOnceDropsTheSignInStillReading() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene, welcome: .inMemory())
        let fixture = PublicFixture.accountRouter(scene.setup)
        let answered = Mutex(false)
        let session = PublicFixtureProtocol.session { request in
            guard request.url?.lastPathComponent == "getUserGameRolesByCookie" else { return fixture(request) }
            answered.withLock { $0 = true }
            return .late(0.3, .file("game-roles.json"))
        }
        defer { session.invalidateAndCancel() }
        let services = replacing(base, session: session)
        let station = PublicStation(services: services)
        await station.start()
        _ = begin(station)
        try await until { answered.withLock { $0 } }

        async let first = station.signOut()
        async let second = station.signOut()
        let results = await [first, second]
        #expect(results.filter { $0 }.count == 1)
        #expect(station.signIn == .idle)

        // Long enough for the held role answer to arrive.
        try await Task.sleep(for: .milliseconds(500))
        #expect(station.signIn == .idle)
        #expect(station.welcomeState == .welcome)
        #expect(station.inputs.account == .uidOnly(fixtureRole))
        #expect(try services.vault.accounts().isEmpty)
        #expect(!station.isChangingAccount)
    }

    // MARK: Support

    private func begin(_ station: PublicStation) -> UUID {
        let attempt = station.openSignIn()
        station.advanceSignIn(.pageLoaded(attempt))
        station.signInCookies(PublicFixture.jar.headerValue, attempt: attempt)
        return attempt
    }

    private func replacing(_ base: PublicServices, vault: PublicKeychainVault? = nil, session: URLSession? = nil,
                           loadGate: (@Sendable (HoYoLABAccountID) -> HoYoLABReadGate)? = nil) -> PublicServices {
        PublicServices(storeFolder: base.storeFolder, vault: vault ?? base.vault, session: session ?? base.session,
                       now: base.now, eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI, catalogURL: nil,
                       fallbackRegion: base.fallbackRegion, loadGate: loadGate ?? base.loadGate, saveGate: base.saveGate,
                       remoteArt: false, notifier: base.notifier, loadNotify: base.loadNotify,
                       saveNotify: base.saveNotify, webPages: base.webPages, cloudKit: .noEntitlement,
                       welcome: base.welcome, buildRequestPause: .zero)
    }

    private func until(_ predicate: () -> Bool) async throws {
        for _ in 0..<1_000 where !predicate() {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(predicate())
    }
}

nonisolated private final class NoteReplies: Sendable {
    private let state: Mutex<(reply: FixtureReply, count: Int)>

    init(_ reply: FixtureReply) { state = Mutex((reply: reply, count: 0)) }

    var count: Int { state.withLock { $0.count } }
    func set(_ reply: FixtureReply) { state.withLock { $0.reply = reply } }
    func next() -> FixtureReply { state.withLock { $0.count += 1; return $0.reply } }
}

/// A vault that keeps its secrets but refuses to read them on request, like a Keychain that isn't available yet.
nonisolated private final class WithholdingVault: SecretStorage {
    let withholds = Mutex(false)
    private let storage = MemorySecretStorage()

    func read(account: String) throws(HoYoLABVaultError) -> Data? {
        if withholds.withLock({ $0 }) { throw .keychain(status: -1) }
        return try storage.read(account: account)
    }

    func write(_ secret: Data, account: String) throws(HoYoLABVaultError) { try storage.write(secret, account: account) }
    func remove(account: String) throws(HoYoLABVaultError) { try storage.remove(account: account) }
    func accounts() throws(HoYoLABVaultError) -> [String] { try storage.accounts() }
}
