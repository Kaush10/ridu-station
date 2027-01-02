import Foundation
import StationCore
import Synchronization
import Testing
@testable import StationPublicUI

struct StationReliabilityTests {
    @Test func aColdBackgroundRefreshPublishesCheckInToTheWidget() async throws {
        let scene = PublicFixtureScene.account
        let services = try PublicFixture.services(for: scene)
        let station = PublicStation(services: services)

        await station.backgroundRefresh()

        let snapshot = try #require(PublicWidgetSnapshot.read(from: services.storeFolder))
        let profile = try #require(snapshot.selected)
        #expect(snapshot.readStatus(of: profile) == .live(readAt: services.now()))
        #expect(profile.battery?.current == 182)
        #expect(snapshot.checkIn?.uid == fixtureRole.uid)
        #expect(await station.nextBackgroundRefresh == station.now().addingTimeInterval(30 * 60))
    }

    @Test func backgroundRefreshHonorsAPersistedPauseAndRetryDate() async throws {
        let base = try PublicFixture.services(for: .account)
        let expectedRetry = base.now().addingTimeInterval(3_600)
        let gate = Mutex(HoYoLABReadGate.paused(.sessionExpired(retcode: -100), since: base.now()))
        let requested = Mutex(false)
        let session = PublicFixtureProtocol.session { _ in
            requested.withLock { $0 = true }
            return .failure(.notConnectedToInternet)
        }
        defer { session.invalidateAndCancel() }
        let services = replacingSession(in: base, with: session, loadGate: { _ in gate.withLock { $0 } })
        let paused = PublicStation(services: services)
        await paused.backgroundRefresh()
        #expect(paused.inputs.uid == fixtureRole.uid)
        #expect(await paused.nextBackgroundRefresh == nil)

        gate.withLock { $0 = .retryLater(.rateLimited, at: expectedRetry) }
        let delayed = PublicStation(services: services)
        await delayed.backgroundRefresh()
        #expect(await delayed.nextBackgroundRefresh == expectedRetry)
        #expect(!requested.withLock { $0 })
    }

    @Test func signOutClearsPendingAlertsAndPublishesAnEstimate() async throws {
        let station = try await openScene(.account)
        let notifier = try #require(station.services.notifier as? FixtureNotifier)
        try await until { notifier.scheduled.count == 2 }
        #expect(notifier.scheduled.map(\.title) == ["Battery 220/240", "Shiyu Defense closes in 24 h"])

        await station.signOut()
        await station.publishWidgetFacts()

        let snapshot = try #require(PublicWidgetSnapshot.read(from: station.services.storeFolder))
        let proxy = try #require(snapshot.selected)
        #expect(snapshot.readStatus(of: proxy) == .estimate(lastRead: america(12, 4, 9, 41)))
        #expect(proxy.battery?.current == 182)
        #expect(snapshot.checkIn == nil)
        try await until { notifier.scheduled.isEmpty }
        #expect(notifier.scheduled.isEmpty)
    }

    @Test func aCancelledReadFromTheSignedOutAccountCannotPauseTheSelectedProxy() async throws {
        let base = try PublicFixture.services(for: .account)
        let started = Mutex(false)
        let session = PublicFixtureProtocol.session { request in
            guard request.url?.path().hasSuffix("/note") == true else { return .failure(.notConnectedToInternet) }
            started.withLock { $0 = true }
            return .hold
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        let opening = Task { await station.start() }
        defer { opening.cancel() }
        try await until { started.withLock { $0 } }

        await station.signOut()
        let asia = try #require(GameUID(rawValue: "1300002186"))
        await station.selectProfile(asia)
        opening.cancel()
        await opening.value

        #expect(station.inputs.uid == asia)
        #expect(station.inputs.gate == .open)
        #expect(station.inputs.checkIn == nil)
        #expect(!station.inputs.isReading)
    }

    @Test func offlineRetainsTheCookieAndExpiredRetcodeOffersSignIn() async throws {
        let scene = PublicFixtureScene.accountExpired
        let base = try PublicFixture.services(for: scene)
        let response = Mutex(FixtureReply.failure(.notConnectedToInternet))
        let fixture = PublicFixture.accountRouter(scene.setup)
        let session = PublicFixtureProtocol.session { request in
            guard request.url?.path().hasSuffix("/note") == true else { return fixture(request) }
            return response.withLock { $0 }
        }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        await station.start()

        #expect(station.inputs.gate == .retryLater(.offline, at: america(12, 4, 9, 46)))
        #expect(try base.vault.accounts() == [fixtureAccount])
        #expect(station.inputs.today?.readAt == america(12, 4, 6, 29))

        response.withLock { $0 = .data(Data(#"{"retcode":-100}"#.utf8)) }
        await station.retryReads()

        #expect(station.inputs.gate == .paused(.sessionExpired(retcode: -100), since: america(12, 4, 9, 41)))
        #expect(AccountBoard(station.inputs).hoyolab?.action == .signIn)
        #expect(station.inputs.today?.readAt == america(12, 4, 6, 29))

        response.withLock { $0 = .file("note.json") }
        let attempt = station.openSignIn()
        station.advanceSignIn(.pageLoaded(attempt))
        #expect(station.checkSignIn("ltoken_v2=fixture-relinked; ltuid_v2=200000042", attempt: attempt))
        try await until { station.inputs.today?.readAt == america(12, 4, 9, 41) && !station.inputs.isReading }
        #expect(station.signIn == .signedIn(fixtureRole))
        #expect(station.inputs.gate == .open)
        #expect(try base.vault.accounts() == [fixtureAccount])
    }

    @Test func selectingAnotherLinkedProxyReadsItWhileTheOldReadIsInFlight() async throws {
        let base = try PublicFixture.services(for: .account)
        let asia = try #require(GameUID(rawValue: "1300002186"))
        let account = fixtureAccount
        let store = try StationPublicStore(folder: base.storeFolder)
        try await store.update { archive in
            archive.profiles.upsert(GameRole(uid: asia, region: .asia, nickname: "Asia Proxy", level: 52),
                                    linkedAccount: account)
        }
        let started = Mutex(false)
        let session = PublicFixtureProtocol.session { request in
            guard let url = request.url, url.path().hasSuffix("/note") else {
                return .failure(.notConnectedToInternet)
            }
            if url.query()?.contains("role_id=" + asia.rawValue) == true {
                return .data(Data(#"{"retcode":10102}"#.utf8))
            }
            started.withLock { $0 = true }
            return .hold
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        let opening = Task { await station.start() }
        defer { opening.cancel() }
        try await until { started.withLock { $0 } }

        await station.selectProfile(asia)
        let asiaGate = HoYoLABReadGate.paused(.chroniclePrivate(retcode: 10102), since: america(12, 4, 9, 41))
        #expect(station.inputs.gate == asiaGate)
        #expect(!station.inputs.isReading)

        opening.cancel()
        await opening.value
        #expect(station.inputs.gate == asiaGate)
    }

    @Test func coldStartCancelsAlertsLeftByThePreviousLaunch() async throws {
        let base = try PublicFixture.services(for: .account)
        let notifier = try #require(base.notifier as? FixtureNotifier)
        let station = PublicStation(services: base)
        await station.start()
        try await until { notifier.scheduled.count == 2 }

        base.saveNotify(PublicNotifySettings())
        let relaunched = PublicStation(services: base)
        await relaunched.start()

        try await until { notifier.scheduled.isEmpty }
    }

    /// iOS answers after the archive opens. If the app dies in between, the alerts iOS already holds must still fire.
    @Test func aLaunchLeavesPendingAlertsAloneUntilIOSSaysWhetherTheyAreAllowed() async throws {
        let base = try PublicFixture.services(for: .account)
        let notifier = SlowNotifier()
        let services = replacingSession(in: base, with: base.session, notifier: notifier)
        await PublicStation(services: services).start()
        try await until { notifier.pending.count == 2 }

        notifier.setAnswering(false)
        let relaunched = PublicStation(services: services)
        let launch = Task { await relaunched.start() }
        try await until { relaunched.launchProgress.done == relaunched.launchProgress.steps }
        try await Task.sleep(for: .milliseconds(50))
        #expect(relaunched.notifyPermission == .unknown)
        #expect(notifier.pending.map(\.title) == ["Battery 220/240", "Shiyu Defense closes in 24 h"])

        notifier.setAnswering(true)
        await launch.value
        #expect(relaunched.notifyPermission == .allowed)
        #expect(notifier.pending.map(\.title) == ["Battery 220/240", "Shiyu Defense closes in 24 h"])
    }

    /// After a restart, a running Live Activity makes iOS start the app before the phone is first unlocked, when it can
    /// read nothing saved. The process then waits for the player to open the app.
    @Test func openingTheAppAfterItStartedOnALockedPhoneFindsTheAccountAndItsAlerts() async throws {
        let base = try PublicFixture.services(for: .account)
        let notifier = try #require(base.notifier as? FixtureNotifier)
        let archive = base.storeFolder.appending(path: StationPublicStore.archiveFileName).path()
        let locked = Mutex(false)
        let services = replacingSession(in: base, with: base.session, loadNotify: {
            locked.withLock { $0 } ? PublicNotifySettings() : base.loadNotify()
        })
        await PublicStation(services: services).start()
        try await until { notifier.scheduled.count == 2 }

        locked.withLock { $0 = true }
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: archive)
        let station = PublicStation(services: services)
        // Long enough for the station's first try at the archive to fail.
        try await Task.sleep(for: .milliseconds(200))
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: archive)
        locked.withLock { $0 = false }
        await station.start()

        #expect(station.inputs.account == .hoyolab(fixtureRole, fixtureAccount))
        #expect(station.writeError == nil)
        #expect(station.inputs.notify == PublicNotifySettings(batteryBeforeCap: true, endgameClosing: true,
                                                              liveActivity: true))
        try await Task.sleep(for: .milliseconds(50))
        #expect(notifier.scheduled.map(\.title) == ["Battery 220/240", "Shiyu Defense closes in 24 h"])
    }

    @Test func aNewBatteryForecastReplacesThePendingAlert() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let note = Mutex("note.json")
        let session = PublicFixtureProtocol.session { request in
            if request.url?.path().hasSuffix("/note") == true {
                return .file(note.withLock { $0 })
            }
            return fixture(request)
        }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        let notifier = try #require(base.notifier as? FixtureNotifier)
        let id = PublicNotification.prefix + "battery"
        await station.start()
        try await until { notifier.scheduled.first(where: { $0.id == id })?.fireAt == america(12, 4, 13, 29) }

        note.withLock { $0 = "note-near-cap.json" }
        await station.refresh()
        try await until { notifier.scheduled.first(where: { $0.id == id })?.fireAt == america(12, 4, 10, 29) }
        await station.refresh()

        let pending = notifier.scheduled.filter { $0.id == id }
        #expect(pending.map(\.title) == ["Battery 240/240"])
        #expect(pending.map(\.fireAt) == [america(12, 4, 10, 29)])
    }

    @Test func cancelledFeedCannotOverwriteTheFeedForTheSelectedRegion() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let firstBannerRequest = Mutex(false)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let session = PublicFixtureProtocol.session { request in
            if request.url?.query()?.contains("gcmtitle=") == true {
                let first = firstBannerRequest.withLock {
                    let first = !$0
                    $0 = true
                    return first
                }
                if first { return .hold }
            }
            return fixture(request)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        let opening = Task { await station.start() }
        defer { opening.cancel() }
        try await until { firstBannerRequest.withLock { $0 } }

        await station.selectProfile(try #require(GameUID(rawValue: "1300002186")))
        let expected = CatalogOrigin.live(fetchedAt: america(12, 4, 9, 41))
        #expect(station.inputs.banners?.origin == expected)

        opening.cancel()
        await opening.value
        #expect(station.inputs.banners?.origin == expected)
    }

    @Test func theNewRegionLoadsItsAssaultBriefsWhileTheOldRequestIsPending() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let requested = Mutex(false)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let session = PublicFixtureProtocol.session { request in
            if request.url?.query()?.contains("Category:Deadly") == true {
                let first = requested.withLock {
                    let first = !$0
                    $0 = true
                    return first
                }
                if first { return .hold }
            }
            return fixture(request)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        let opening = Task { await station.start() }
        defer { opening.cancel() }
        try await until { requested.withLock { $0 } }

        await station.selectProfile(try #require(GameUID(rawValue: "1300002186")))
        #expect(station.inputs.companion.recentAssaultBriefs.map(\.cycleId) == ["2026-12-07", "2026-11-21", "2026-11-07"])
        #expect(!station.inputs.companion.isLoadingCycle)

        opening.cancel()
        session.invalidateAndCancel()
        await opening.value
        let current = try #require(station.inputs.companion.currentAssaultBrief)
        #expect(current.cycleId == "2026-11-21")
        let asiaStart = try #require(EventTime.WallClock(year: 2026, month: 11, day: 21, hour: 4, minute: 0, second: 0))
            .instant(atUTCOffset: ServerRegion.asia.utcOffsetSeconds)
        #expect(current.startsAt == asiaStart)
    }

    @Test func concurrentRefreshesCoalesceInFlightAccountAndAssaultReads() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let counts = Mutex((note: 0, cycle: 0, banner: 0))
        let fixture = PublicFixture.accountRouter(scene.setup)
        let session = PublicFixtureProtocol.session { request in
            if request.url?.path().hasSuffix("/note") == true {
                counts.withLock { $0.note += 1 }
                return .hold
            }
            if request.url?.query()?.contains("Category:Deadly") == true {
                counts.withLock { $0.cycle += 1 }
                return .hold
            }
            if request.url?.query()?.contains("gcmtitle=") == true {
                counts.withLock { $0.banner += 1 }
            }
            return fixture(request)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        let opening = Task { await station.start() }
        defer { opening.cancel() }
        try await until {
            let c = counts.withLock { $0 }
            return c.note == 1 && c.cycle == 1 && c.banner == 1
        }

        let duplicate = Task { await station.refresh() }
        defer { duplicate.cancel() }
        try await until { counts.withLock { $0.banner } == 2 }

        let final = counts.withLock { $0 }
        #expect(final.note == 1)
        #expect(final.cycle == 1)

        await station.signOut()
        opening.cancel()
        duplicate.cancel()
        session.invalidateAndCancel()
        await opening.value
        await duplicate.value
    }

    @Test func cancelledShowcaseDoesNotBecomeTheNextTabsError() async throws {
        let base = try PublicFixture.services(for: .account)
        let requested = Mutex(false)
        let session = PublicFixtureProtocol.session { request in
            if request.url?.host() == "enka.network" {
                requested.withLock { $0 = true }
                return .hold
            }
            return .failure(.notConnectedToInternet)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        await station.start()
        await station.selectProfile(try #require(GameUID(rawValue: "1300002186")))

        let opening = Task { await station.readAgents() }
        defer { opening.cancel() }
        try await until { requested.withLock { $0 } }
        #expect(station.inputs.agentReads.isReading)

        opening.cancel()
        await opening.value
        #expect(station.inputs.agentReads.showcaseError == nil)
        #expect(!station.inputs.agentReads.isReading)
    }

    @Test func anOldCheckInCannotPublishAnErrorAfterSwitchingProxies() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let requested = Mutex(false)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let session = PublicFixtureProtocol.session { request in
            if request.url?.path().hasSuffix("/zzz/os/sign") == true {
                requested.withLock { $0 = true }
                return .hold
            }
            return fixture(request)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        await station.start()
        let signing = Task { await station.signCheckIn() }
        defer { signing.cancel() }
        try await until { requested.withLock { $0 } }
        #expect(station.checkInAction == .signing)

        await station.selectProfile(try #require(GameUID(rawValue: "1300002186")))
        #expect(station.checkInAction == .idle)
        signing.cancel()
        await signing.value

        #expect(station.checkInAction == .idle)
        #expect(station.widgetFacts.checkIn == nil)
    }

    @Test(arguments: [1034, 10035, -100])
    func checkInPausesForAccountRecovery(retcode: Int) async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let session = PublicFixtureProtocol.session { request in
            if request.url?.path().hasSuffix("/zzz/os/sign") == true {
                return .data(Data("{\"retcode\":\(retcode)}".utf8))
            }
            return fixture(request)
        }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        await station.start()

        await station.signCheckIn()

        let expired = retcode == -100
        let failure: HoYoLABError = expired ? .sessionExpired(retcode: retcode) : .captchaRequired(retcode: retcode)
        #expect(station.checkInAction == .failed(failure))
        #expect(station.inputs.gate == .paused(failure, since: base.now()))
        #expect(AccountBoard(station.inputs).hoyolab?.action == (expired ? .signIn : .verify))
    }

    @Test func anInFlightRedemptionClearsWhenTheProxyChanges() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let started = Mutex(false)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let session = PublicFixtureProtocol.session { request in
            if request.url?.path().hasSuffix("/webExchangeCdkeyHyl") == true {
                started.withLock { $0 = true }
                return .hold
            }
            return fixture(request)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        await station.start()
        let code = try #require(CodeRedemption.Code(rawValue: "FINALITY34"))
        let sending = Task { await station.redeem(code) }
        defer { sending.cancel() }
        try await until { started.withLock { $0 } }
        #expect(station.inputs.redemption(of: code).phase == .redeeming)

        let nextUID = try #require(GameUID(rawValue: "1300002186"))
        await station.selectProfile(nextUID)
        sending.cancel()
        await sending.value

        #expect(station.inputs.uid == nextUID)
        #expect(station.inputs.redemption(of: code).phase == .unlinkedCopyOnly)
    }

    @Test func aCancelledBuildReadCannotChangeTheNextProxysReadGate() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let requested = Mutex(false)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let session = PublicFixtureProtocol.session { request in
            if request.url?.path().hasSuffix("/avatar/info") == true {
                requested.withLock { $0 = true }
                return .hold
            }
            return fixture(request)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        await station.start()
        let reading = Task { await station.readAgents(force: true) }
        defer { reading.cancel() }
        try await until { requested.withLock { $0 } }
        await station.selectProfile(try #require(GameUID(rawValue: "1300002186")))
        reading.cancel()
        await reading.value

        #expect(station.inputs.gate == .open)
        #expect(station.inputs.agentReads.buildsError == nil)
    }

    @Test func checkInDecodeErrorAfterTodaySucceedsDoesNotLockOutGate() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let session = PublicFixtureProtocol.session { request in
            if request.url?.path().contains("/event/luna/") == true {
                return .data(Data(#"{"retcode":-1}"#.utf8))
            }
            return fixture(request)
        }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        await station.start()

        #expect(station.inputs.today?.readAt == america(12, 4, 9, 41))
        #expect(station.inputs.gate == .open)
        #expect(station.inputs.checkIn == nil)
    }

    @Test func firstSignInPopulatesHistoricalDaysInToday() async throws {
        let scene = PublicFixtureScene.accountSignIn
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let attempts = Mutex(0)
        let session = PublicFixtureProtocol.session { request in
            switch request.url?.lastPathComponent {
            case "month_info":
                attempts.withLock { $0 += 1 }
                return .data(Data(#"{"retcode":0,"data":{"optional_month":["202612"]}}"#.utf8))
            case "month_detail":
                return .data(Data(#"{"retcode":0,"data":{"data_month":"202612","total":1,"list":[{"time":"2026-12-03T16:00:00Z","num":60,"action":"daily_activity_rewards"}]}}"#.utf8))
            case "award":
                return .data(Data(#"{"retcode":0,"data":{"list":[]}}"#.utf8))
            default:
                return fixture(request)
            }
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        await station.start()

        let attempt = station.openSignIn()
        station.advanceSignIn(.pageLoaded(attempt))
        station.signInCookies("ltoken_v2=fixture-ltoken; ltuid_v2=200000042; cookie_token_v2=fixture-cookie-token; account_mid_v2=fixture-mid",
                              attempt: attempt)
        try await until { station.inputs.today != nil && !station.inputs.isReading }

        let yesterday = try #require(GameDay("2026-12-03"))
        for _ in 0..<100 where TodayBoard.day(yesterday, in: station.inputs)?.state != .full {
            try await Task.sleep(for: .milliseconds(5))
        }
        let historical = TodayBoard.day(yesterday, in: station.inputs)
        #expect(historical?.state == .full)
        #expect(historical?.engagement == nil)
        #expect(station.inputs.gate == .open)

        let relaunched = PublicStation(services: replacingSession(in: base, with: session))
        await relaunched.start()
        await relaunched.refresh()
        #expect(TodayBoard.day(yesterday, in: relaunched.inputs)?.state == .full)
        #expect(!relaunched.inputs.archive.activity.needsBackfill(for: fixtureRole.uid))
        #expect(attempts.withLock { $0 } == 1)
    }

    @Test(arguments: [FixtureReply.status(500), .data(Data("not JSON".utf8))])
    func ledgerFailureLeavesTodayUsableAndRetriesOnRefresh(_ failure: FixtureReply) async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let attempts = Mutex(0)
        let session = PublicFixtureProtocol.session { request in
            switch request.url?.lastPathComponent {
            case "month_info":
                return .data(Data(#"{"retcode":0,"data":{"optional_month":["202611"]}}"#.utf8))
            case "month_detail":
                let attempt = attempts.withLock { count in
                    count += 1
                    return count
                }
                if attempt == 1 { return failure }
                return .data(Data(#"{"retcode":0,"data":{"data_month":"202611","list":[{"time":"2026-11-22T16:00:00Z","num":60,"action":"daily_activity_rewards"}]}}"#.utf8))
            case "award":
                return .data(Data(#"{"retcode":0,"data":{"list":[{"created_at":"2026-11-22T16:00:00Z"}]}}"#.utf8))
            default:
                return fixture(request)
            }
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        await station.start()
        let missingDay = try #require(GameDay("2026-11-22"))
        try await until { TodayBoard.day(missingDay, in: station.inputs)?.state == .partial }
        #expect(station.inputs.today?.readAt == america(12, 4, 9, 41))
        #expect(station.inputs.checkIn != nil)
        #expect(station.inputs.gate == .open)
        #expect(station.inputs.archive.activity.needsBackfill(for: fixtureRole.uid))

        await station.refresh()
        try await until { !station.inputs.archive.activity.needsBackfill(for: fixtureRole.uid) }
        #expect(TodayBoard.day(missingDay, in: station.inputs)?.state == .full)
        #expect(attempts.withLock { $0 } == 2)
    }

    @Test func activityBackfillFinishesAfterTheForegroundSessionIsInvalidated() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let checkInFinished = Mutex(false)
        let session = PublicFixtureProtocol.session { request in
            switch request.url?.lastPathComponent {
            case "home":
                checkInFinished.withLock { $0 = true }
                return fixture(request)
            case "month_info":
                return .data(Data(#"{"retcode":0,"data":{"optional_month":["202611"]}}"#.utf8))
            case "month_detail":
                return .data(Data(#"{"retcode":0,"data":{"data_month":"202611","list":[{"time":"2026-11-22T16:00:00Z","num":60,"action":"daily_activity_rewards"}]}}"#.utf8))
            case "award":
                return .data(Data(#"{"retcode":0,"data":{"list":[]}}"#.utf8))
            default:
                return fixture(request)
            }
        }
        let services = replacingSession(in: base, with: session, now: {
            let shouldInvalidate = checkInFinished.withLock { finished in
                defer { finished = false }
                return finished
            }
            if shouldInvalidate { session.invalidateAndCancel() }
            return base.now()
        })
        let station = PublicStation(services: services)
        await station.retryReads()

        #expect(!station.inputs.isReading)
        #expect(station.inputs.today?.uid == fixtureRole.uid)

        let missingDay = try #require(GameDay("2026-11-22"))
        try await until { !station.inputs.archive.activity.needsBackfill(for: fixtureRole.uid) }
        let reopened = try StationPublicStore(folder: base.storeFolder)
        let archived = await reopened.archive
        #expect(archived.activity.state(of: fixtureRole.uid, on: missingDay) == .dailiesComplete)
    }

    @Test func switchingRolesCancelsPendingBackfillWithoutHoldingToday() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let asia = try #require(GameUID(rawValue: "1300002186"))
        let store = try StationPublicStore(folder: base.storeFolder)
        let account = fixtureAccount
        try await store.update {
            $0.profiles.upsert(GameRole(uid: asia, region: .asia, nickname: "Asia Proxy", level: 52), linkedAccount: account)
        }
        let fixture = PublicFixture.accountRouter(scene.setup)
        let reads = Mutex((america: 0, asia: 0, awards: 0))
        let session = PublicFixtureProtocol.session { request in
            switch request.url?.lastPathComponent {
            case "month_info":
                return .data(Data(#"{"retcode":0,"data":{"optional_month":["202612"]}}"#.utf8))
            case "month_detail" where request.url?.query()?.contains("region=prod_gf_us") == true:
                reads.withLock { $0.america += 1 }
                return .hold
            case "month_detail":
                reads.withLock { $0.asia += 1 }
                return .data(Data(#"{"retcode":0,"data":{"data_month":"202612","list":[{"time":"2026-12-02T20:00:00Z","num":10}]}}"#.utf8))
            case "award":
                reads.withLock { $0.awards += 1 }
                return .status(429)
            default:
                return fixture(request)
            }
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        var finished = false
        let opening = Task {
            await station.start()
            finished = true
        }
        defer { opening.cancel() }
        try await until { finished && reads.withLock { $0.america == 1 } }
        #expect(!station.inputs.isReading)
        #expect(station.inputs.today?.uid == fixtureRole.uid)
        #expect(station.inputs.gate == .open)

        await station.refresh()
        await station.selectProfile(asia)
        try await until { !station.inputs.archive.activity.needsBackfill(for: asia) }
        #expect(station.inputs.today?.uid == asia)
        #expect(station.inputs.gate == .open)
        #expect(station.inputs.archive.activity.needsBackfill(for: fixtureRole.uid))
        let historical = try #require(GameDay("2026-12-03"))
        #expect(TodayBoard.day(historical, in: station.inputs)?.state == .partial)
        #expect(reads.withLock { $0.america == 1 && $0.asia == 1 && $0.awards == 0 })
    }

    @Test func awardRateLimitKeepsLedgerDaysAndSetsTheRetryDeadline() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let session = PublicFixtureProtocol.session { request in
            switch request.url?.lastPathComponent {
            case "month_info":
                .data(Data(#"{"retcode":0,"data":{"optional_month":["202611"]}}"#.utf8))
            case "month_detail":
                .data(Data(#"{"retcode":0,"data":{"data_month":"202611","list":[{"time":"2026-11-22T16:00:00Z","num":60,"action":"daily_activity_rewards"}]}}"#.utf8))
            case "award":
                .status(429)
            default:
                fixture(request)
            }
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        await station.start()
        let missingDay = try #require(GameDay("2026-11-22"))
        try await until { TodayBoard.day(missingDay, in: station.inputs)?.state == .full }
        #expect(station.inputs.today?.readAt == america(12, 4, 9, 41))
        #expect(station.inputs.gate == .retryLater(.rateLimited, at: base.now().addingTimeInterval(900)))
        #expect(station.inputs.archive.activity.needsBackfill(for: fixtureRole.uid))
    }

    @Test(arguments: [false, true])
    func guestAndOfflineSessionsSkipHistory(linked: Bool) async throws {
        let scene: PublicFixtureScene = linked ? .account : .accountSignIn
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let requests = Mutex(0)
        let session = PublicFixtureProtocol.session { request in
            switch request.url?.lastPathComponent {
            case "month_info", "month_detail", "award":
                requests.withLock { $0 += 1 }
                return .status(500)
            case "note":
                return .failure(.notConnectedToInternet)
            default:
                return fixture(request)
            }
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        await station.start()
        await station.refresh()

        #expect(station.inputs.account.isLinked == linked)
        #expect(requests.withLock { $0 } == 0)
        #expect(station.inputs.archive.activity.needsBackfill(for: fixtureRole.uid))
    }

    @Test func buildDecodeErrorKeepsGateOpenWhileGlobalErrorUpdatesGate() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let buildReply = Mutex(FixtureReply.data(Data(#"{"retcode":-1}"#.utf8)))
        let session = PublicFixtureProtocol.session { request in
            if request.url?.path().hasSuffix("/avatar/info") == true {
                return buildReply.withLock { $0 }
            }
            return fixture(request)
        }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        await station.start()

        await station.readAgents(force: true)
        #expect(station.inputs.agentReads.buildsError == .decodeError)
        #expect(station.inputs.gate == .open)

        buildReply.withLock { $0 = .status(429) }
        await station.readAgents(force: true)
        #expect(station.inputs.agentReads.buildsError == .rateLimited)
        #expect(station.inputs.gate == .retryLater(.rateLimited, at: america(12, 4, 9, 56)))
    }

    @Test func tappingAnAgentWithoutACachedBuildReadsItOnDemandAndUpdatesArchive() async throws {
        let scene = PublicFixtureScene.agents
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let allowSingleReads = Mutex(false)
        let detailRequests = Mutex([[String]]())
        let session = PublicFixtureProtocol.session { request in
            if request.url?.path().hasSuffix("/avatar/info") == true {
                let ids = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems }?
                    .filter { $0.name == "id_list[]" }.compactMap(\.value) ?? []
                detailRequests.withLock { $0.append(ids) }
                guard allowSingleReads.withLock({ $0 }), ids.count == 1 else {
                    return .data(Data(#"{"retcode":-1}"#.utf8))
                }
            }
            return fixture(request)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        await station.start()
        await station.readAgents(force: true)

        // Non-Enka HoYoLAB agent (Yuzuha, 1411) has no build yet because batch reads failed.
        let yuzuha = AgentID(1411)
        #expect(station.inputs.agentReads.buildsError == .decodeError)
        #expect(station.inputs.roster?.build(of: yuzuha) == nil)
        #expect(BuildBoard(station.inputs, agent: yuzuha)?.build == nil)

        allowSingleReads.withLock { $0 = true }
        detailRequests.withLock { $0.removeAll() }

        await station.readBuild(of: yuzuha)

        #expect(detailRequests.withLock { $0 } == [["1411"]])
        let stored = try #require(station.inputs.roster?.build(of: yuzuha))
        #expect(stored.value.source == .hoyolab)
        #expect(stored.value.discs.count == 6)
        let board = try #require(BuildBoard(station.inputs, agent: yuzuha))
        #expect(board.build != nil)
        #expect(board.report != nil)
        #expect(station.inputs.agentReads.agentBuildErrors[yuzuha] == nil)

        // Fresh build does not trigger a redundant request on re-open.
        await station.readBuild(of: yuzuha)
        #expect(detailRequests.withLock { $0 }.count == 1)
    }

    @Test func partialBatchFailureSavesSuccessfulBuildsAndSurfacesBuildsError() async throws {
        let scene = PublicFixtureScene.agents
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let batchCalls = Mutex(0)
        let session = PublicFixtureProtocol.session { request in
            if request.url?.path().hasSuffix("/avatar/info") == true {
                let call = batchCalls.withLock { count -> Int in
                    count += 1
                    return count
                }
                if call > 1 { return .status(429) }
            }
            return fixture(request)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        await station.start()

        await station.readAgents(force: true)

        let roster = try #require(station.inputs.roster)
        let hoyolabBuilt = roster.builtAgents.compactMap { roster.build(of: $0)?.value }.filter { $0.source == .hoyolab }
        #expect(!hoyolabBuilt.isEmpty)
        #expect(roster.buildsReadAt == nil)
        #expect(station.inputs.agentReads.buildsError == .rateLimited)
        #expect(station.inputs.gate == .retryLater(.rateLimited, at: america(12, 4, 9, 56)))
        #expect(AgentsFormat.buildsError(.sessionExpired(retcode: -100)).action == .signIn)
        #expect(AgentsFormat.buildsError(.captchaRequired(retcode: 1034)).action == .verify)
        #expect(AgentsFormat.buildsError(.chroniclePrivate(retcode: 10102)).action == .openHoYoLAB)
        #expect(AgentsFormat.buildsError(.decodeError).action == .retry)
    }

    /// M12: a Build read asks for failure feedback once, on its second failure in a row. Each agent counts alone.
    @Test func aBuildReadAsksForFailureFeedbackOnlyOnItsSecondFailureInARow() async throws {
        let (station, build, session) = try await agentsWithScriptedBuilds()
        defer { session.invalidateAndCancel() }
        let yixuan = AgentID(1371), yuzuha = AgentID(1411)
        func feedback(_ agent: AgentID) -> Int { station.inputs.agentReads.buildFailures[agent]?.feedback ?? 0 }

        build.withLock { $0 = Self.failedRead }
        await station.retryBuilds(of: yixuan)
        #expect(station.inputs.agentReads.agentBuildErrors[yixuan] == .decodeError)
        #expect(feedback(yixuan) == 0)
        await station.retryBuilds(of: yuzuha)
        #expect(feedback(yuzuha) == 0)
        await station.retryBuilds(of: yixuan)
        #expect(feedback(yixuan) == 1)
        await station.retryBuilds(of: yixuan)
        #expect(feedback(yixuan) == 1)
        #expect(feedback(yuzuha) == 0)

        build.withLock { $0 = .hold }
        let held = Task { await station.retryBuilds(of: yuzuha) }
        try await until { station.inputs.agentReads.readingAgents.contains(yuzuha) }
        held.cancel()
        await held.value
        build.withLock { $0 = Self.failedRead }
        await station.retryBuilds(of: yuzuha)
        #expect(feedback(yuzuha) == 1)

        build.withLock { $0 = nil }
        await station.retryBuilds(of: yixuan)
        #expect(station.inputs.agentReads.agentBuildErrors[yixuan] == nil)
        build.withLock { $0 = Self.failedRead }
        await station.retryBuilds(of: yixuan)
        #expect(feedback(yixuan) == 1)
        await station.retryBuilds(of: yixuan)
        #expect(feedback(yixuan) == 2)
    }

    /// M12: the roster read follows the same rule, and a cancelled read neither counts nor starts the count again.
    @Test func theRosterReadAsksForFailureFeedbackOnlyOnItsSecondFailureInARow() async throws {
        let (station, build, session) = try await agentsWithScriptedBuilds()
        defer { session.invalidateAndCancel() }
        func feedback() -> Int { station.inputs.agentReads.rosterFailures.feedback }

        build.withLock { $0 = Self.failedRead }
        await station.retryBuilds()
        #expect(station.inputs.agentReads.buildsError == .decodeError)
        #expect(feedback() == 0)

        build.withLock { $0 = .hold }
        let held = Task { await station.retryBuilds() }
        try await until { station.inputs.agentReads.isReading }
        held.cancel()
        await held.value
        #expect(feedback() == 0)

        build.withLock { $0 = Self.failedRead }
        await station.retryBuilds()
        #expect(feedback() == 1)
        await station.retryBuilds()
        #expect(feedback() == 1)

        build.withLock { $0 = nil }
        await station.retryBuilds()
        #expect(station.inputs.agentReads.buildsError == nil)
        build.withLock { $0 = Self.failedRead }
        await station.retryBuilds()
        #expect(feedback() == 1)
        await station.retryBuilds()
        #expect(feedback() == 2)
    }

    private static let failedRead = FixtureReply.data(Data(#"{"retcode":-1}"#.utf8))

    nonisolated private final class ScriptedReply: Sendable {
        private let reply = Mutex<FixtureReply?>(nil)
        func withLock<T>(_ body: (inout FixtureReply?) -> T) -> T { reply.withLock { body(&$0) } }
    }

    /// The agents scene, read once, with HoYoLAB build replies the test sets. Nil answers from the fixture.
    private func agentsWithScriptedBuilds() async throws -> (PublicStation, ScriptedReply, URLSession) {
        let scene = PublicFixtureScene.agents
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let build = ScriptedReply()
        let session = PublicFixtureProtocol.session { request in
            if request.url?.path().hasSuffix("/avatar/info") == true, let reply = build.withLock({ $0 }) { return reply }
            return fixture(request)
        }
        let station = PublicStation(services: replacingSession(in: base, with: session))
        await station.start()
        await station.readAgents(force: true)
        return (station, build, session)
    }

    /// iOS's pending alerts. While it isn't answering, a question about permission waits.
    nonisolated private final class SlowNotifier: PublicNotifier {
        private let state = Mutex((isAnswering: true, pending: [PublicNotification]()))

        var pending: [PublicNotification] { state.withLock { $0.pending } }

        func setAnswering(_ isAnswering: Bool) { state.withLock { $0.isAnswering = isAnswering } }

        func permission() async -> PublicNotifyPermission {
            while !state.withLock({ $0.isAnswering }) {
                do { try await Task.sleep(for: .milliseconds(5)) } catch { return .unknown }
            }
            return .allowed
        }

        func requestPermission() async -> PublicNotifyPermission { await permission() }

        func replace(with requests: [PublicNotification]) async { state.withLock { $0.pending = requests } }
    }

    private func replacingSession(in base: PublicServices, with session: URLSession,
                                  loadGate: (@Sendable (HoYoLABAccountID) -> HoYoLABReadGate)? = nil,
                                  now: (@Sendable () -> Date)? = nil, notifier: (any PublicNotifier)? = nil,
                                  loadNotify: (@Sendable () -> PublicNotifySettings)? = nil) -> PublicServices {
        PublicServices(storeFolder: base.storeFolder, vault: base.vault, session: session, now: now ?? base.now,
                       eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI, catalogURL: nil,
                       fallbackRegion: base.fallbackRegion, loadGate: loadGate ?? base.loadGate, saveGate: base.saveGate,
                       remoteArt: false, notifier: notifier ?? base.notifier, loadNotify: loadNotify ?? base.loadNotify,
                       saveNotify: base.saveNotify, webPages: base.webPages, cloudKit: .noEntitlement,
                       buildRequestPause: .zero)
    }

    private func until(_ predicate: () -> Bool) async throws {
        for _ in 0..<400 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(predicate())
    }
}
