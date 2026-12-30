import Foundation
import StationCore
import Synchronization
import Testing
@testable import StationPublicUI

struct AccountStationTests {
    let asiaUID = GameUID(rawValue: "1300002186")!
    let session = "ltoken_v2=fixture-ltoken; ltuid_v2=200000042; cookie_token_v2=fixture-cookie-token; account_mid_v2=fixture-mid"

    private func settle(_ station: PublicStation, until done: () -> Bool) async throws {
        for _ in 0..<400 where !done() {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(done())
    }

    @Test func signingInSavesTheSessionLinksTheProxyAndReads() async throws {
        let station = try await openScene(.accountSignIn)
        #expect(station.inputs.account == .none)

        let attempt = station.openSignIn()
        station.advanceSignIn(.pageLoaded(attempt))
        station.signInCookies("ltoken_v2=fixture-ltoken", attempt: attempt)
        #expect(station.signIn == .waiting(attempt))

        station.signInCookies(session, attempt: attempt)
        try await settle(station) { station.signIn == .signedIn(fixtureRole) && station.inputs.today != nil }

        #expect(station.inputs.account == .hoyolab(fixtureRole, fixtureAccount))
        #expect(try station.services.vault.load(fixtureAccount) != nil)
        #expect(station.inputs.archive.profiles.all.map(\.linkedAccount) == [fixtureAccount])
        #expect(station.inputs.today?.battery.max == 240)
    }

    @Test func imSignedInReadsTheSessionTheWatcherMissed() async throws {
        let station = try await openScene(.accountSignIn)
        let attempt = station.openSignIn()
        station.advanceSignIn(.pageLoaded(attempt))

        #expect(!station.checkSignIn("_HYVUUID=fixture; mi18nLang=en-us", attempt: attempt))
        #expect(station.signIn == .notSignedIn(attempt))

        #expect(station.checkSignIn(session, attempt: attempt))
        try await settle(station) { station.signIn == .signedIn(fixtureRole) }
        #expect(try station.services.vault.load(fixtureAccount) != nil)
    }

    @Test func aHoYoLABLoginAcrossItsHostsMakesOneJar() throws {
        let login = [("ltoken_v2", "v2-ltoken", ".hoyolab.com"), ("ltuid_v2", "200000042", ".hoyolab.com"),
                     ("ltmid_v2", "v2-mid", ".hoyolab.com"), ("cookie_token_v2", "v2-cookie", ".hoyolab.com"),
                     ("account_id_v2", "200000042", "account.hoyolab.com"), ("account_mid_v2", "v2-mid", "act.hoyolab.com"),
                     ("DEVICEFP", "fp", ".hoyoverse.com")]
            .compactMap { HTTPCookie(properties: [.name: $0.0, .value: $0.1, .domain: $0.2, .path: "/"]) }
        let page = PublicWebPages.hoyolab.signIn

        let jar = try #require(HoYoLABCookieJar(cookieHeader: page.cookieHeader(from: login)))
        #expect(jar.accountID.rawValue == "200000042")
        #expect(jar.canRedeemCodes)
        #expect(jar.headerValue == "ltoken_v2=v2-ltoken; ltuid_v2=200000042; ltmid_v2=v2-mid; cookie_token_v2=v2-cookie; "
            + "account_id_v2=200000042; account_mid_v2=v2-mid")

        let accountCenter = login.filter { !$0.name.hasPrefix("lt") }
        #expect(HoYoLABCookieJar(cookieHeader: page.cookieHeader(from: accountCenter)) == nil)
    }

    @Test func anAccountCenterSessionSaysSoInsteadOfWaiting() async throws {
        let station = try await openScene(.accountSignIn)
        let attempt = station.openSignIn()
        station.advanceSignIn(.pageLoaded(attempt))

        #expect(!station.checkSignIn("cookie_token_v2=fixture-cookie-token; account_id_v2=200000042", attempt: attempt))
        #expect(station.signIn == .failed(.accountOnly))
        #expect(try station.services.vault.accounts().isEmpty)
    }

    @Test func signingOutKeepsTheProxiesAndTheArchive() async throws {
        let station = try await openScene(.account)
        let archived = station.inputs.archive.today

        await station.signOut()

        #expect(station.inputs.account == .uidOnly(fixtureRole))
        #expect(try station.services.vault.load(fixtureAccount) == nil)
        #expect(station.inputs.archive.profiles.all.count == 2)
        #expect(station.inputs.archive.today == archived)
        let board = AccountBoard(station.inputs)
        #expect(board.hoyolab?.status == .init(lamp: .off, detail: "Signed out · read 9:41 AM"))
        #expect(board.connections.isEmpty)
        #expect(board.wells.map(\.value) == ["345", "36", "14", "355"])
    }

    @Test func switchingBackOfflineRestoresOnlyTheMatchingCheckIn() async throws {
        let services = try PublicFixture.services(for: .accountMulti, offline: true, warmCache: true)
        let station = PublicStation(services: services)
        await station.start()
        let original = try #require(station.inputs.uid)
        let checkIn = try #require(station.inputs.checkIn)

        let other = PublicFixture.AccountSetup.multiSecondRole.uid
        await station.selectProfile(other)
        #expect(station.inputs.uid == other)
        #expect(station.inputs.checkIn == nil)

        await station.selectProfile(original)
        #expect(station.inputs.uid == original)
        #expect(station.inputs.checkIn == checkIn)
    }

    @Test func switchingProxiesMovesTheWholeStation() async throws {
        let station = try await openScene(.account)

        await station.selectProfile(asiaUID)
        #expect(station.inputs.uid == asiaUID)
        #expect(station.inputs.region == .asia)
        #expect(station.inputs.account.isLinked == false)
        #expect(AccountBoard(station.inputs).header?.uidLine == "UID 1300····86 · Asia")

        await station.selectProfile(fixtureRole.uid)
        #expect(station.inputs.account == .hoyolab(fixtureRole, fixtureAccount))
        #expect(station.inputs.archive.profiles.selectedUID == fixtureRole.uid)
    }

    @Test func aShowcaseUIDBecomesAProxyWithoutHoYoLAB() async throws {
        let station = try await openScene(.accountUID)
        let uid = try #require(PublicUIDLookup.uid(from: "1300 0021 86"))

        await station.lookUpUID(uid)
        guard case .found(let showcase) = station.uidLookup else {
            Issue.record("expected a showcase, got \(station.uidLookup)")
            return
        }
        #expect(showcase.builds.count == 6)

        await station.addLookedUpProxy()
        #expect(station.uidLookup == .added(GameRole(uid: uid, region: .asia, nickname: "Proxy", level: 60)))
        #expect(station.inputs.account == .uidOnly(GameRole(uid: uid, region: .asia, nickname: "Proxy", level: 60)))
        #expect(station.inputs.roster?.showcase?.agents.count == 6)
    }

    @Test func aBackupRoundTripsAndMergingItTwiceChangesNothing() async throws {
        let station = try await openScene(.account)
        let file = try await station.backupFile()
        #expect(file.fileName == "StationPublic-2026-12-04.stationpublic.json")
        let text = try #require(String(data: file.data, encoding: .utf8))
        #expect(!text.contains("fixture-ltoken") && !text.contains("cookie_token"))

        let url = station.services.storeFolder.appending(path: "Exports").appending(path: file.fileName)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try file.data.write(to: url)
        await station.recordExport(file, to: url)
        #expect(station.backupFacts.lastExport?.place == .files(folder: "Exports"))
        #expect(station.settingsBoard.lastBackup.hasPrefix("Files · "))
        let kept = LocalFolderBackupAdapter(storeFolder: station.services.storeFolder, keep: 7)
        #expect(try kept?.backups().count == 1)

        let before = station.inputs.archive
        await station.readBackup(at: url)
        guard case .confirm(let backup, let name) = station.backupImport else {
            Issue.record("expected a backup to confirm, got \(station.backupImport)")
            return
        }
        #expect(name == file.fileName)
        #expect(SettingsBoard.BackupCounts(backup.archive) == SettingsBoard.BackupCounts(before))
        await station.importBackup(.merge)
        #expect(station.backupImport == .imported(.merge))
        #expect(station.inputs.archive == before)

        await station.readBackup(at: url)
        await station.importBackup(.merge)
        #expect(station.inputs.archive == before)
    }

    /// Files keeps "On My iPhone" in a folder named File Provider Storage; the sheet uses Files' name.
    @Test func aBackupSavedOnThePhoneSaysOnMyIPhone() async throws {
        let station = try await openScene(.account)
        let file = try await station.backupFile()
        let url = station.services.storeFolder.appending(path: "File Provider Storage").appending(path: file.fileName)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try file.data.write(to: url)

        await station.recordExport(file, to: url)

        #expect(station.settingsBoard.lastBackup.hasPrefix("On My iPhone · "))
    }

    @Test func reportsAPhoneCopyFailureAfterTheFilesExportSucceeds() async throws {
        let station = try await openScene(.account)
        let blocked = station.services.storeFolder.appending(path: LocalFolderBackupAdapter.folderName)
        try Data().write(to: blocked)
        let file = try await station.backupFile()
        let exported = station.services.storeFolder.appending(path: file.fileName)
        try file.data.write(to: exported)

        await station.recordExport(file, to: exported)

        #expect(station.backupExportIssue == .phoneCopy)
        #expect(station.backupFacts.lastExport?.fileName == file.fileName)
        #expect(try Data(contentsOf: exported) == file.data)
    }

    @Test func aFileThatIsNotABackupChangesNothing() async throws {
        let station = try await openScene(.account)
        let url = station.services.storeFolder.appending(path: "notes.json")
        try Data(#"{"hello":"world"}"#.utf8).write(to: url)
        let before = station.inputs.archive

        await station.readBackup(at: url)
        guard case .failed(_, let name) = station.backupImport else {
            Issue.record("expected a failure, got \(station.backupImport)")
            return
        }
        #expect(name == "notes.json")
        await station.importBackup(.replace)
        #expect(station.inputs.archive == before)
    }

    @Test func anArchiveWriteFailureDoesNotReportABackupImported() async throws {
        let station = try await openScene(.account)
        let backup = try PublicBackupCodec.export(PublicArchive(), exportedAt: station.now(), timeZone: .gmt)
        let url = station.services.storeFolder.appending(path: backup.fileName)
        try backup.data.write(to: url)
        let archive = station.services.storeFolder.appending(path: StationPublicStore.archiveFileName)
        try FileManager.default.removeItem(at: archive)
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: false)

        await station.readBackup(at: url)
        await station.importBackup(.replace)

        #expect(station.backupImport == .saveFailed)
        #expect(station.inputs.archive.profiles.selected?.role == fixtureRole)
        #expect(station.writeError != nil)
    }

    @Test func aQuarantinedArchiveCanBeRestoredFromABackup() async throws {
        let services = try PublicFixture.services(for: .account)
        let archive = services.storeFolder.appending(path: StationPublicStore.archiveFileName)
        let source = PublicStation(services: services)
        let backup = try await source.backupFile()
        let url = services.storeFolder.appending(path: backup.fileName)
        try backup.data.write(to: url)
        let corrupt = Data("corrupt archive".utf8)
        try corrupt.write(to: archive, options: .atomic)

        let station = PublicStation(services: services)
        await station.loadSettings()
        let quarantined = try #require(station.quarantinedArchive)
        #expect(try Data(contentsOf: quarantined) == corrupt)
        #expect(station.inputs.account == .none)

        await station.readBackup(at: url)
        await station.importBackup(.replace)

        #expect(station.backupImport == .imported(.replace))
        #expect(station.inputs.archive.profiles.selected?.role == fixtureRole)
        #expect(station.quarantinedArchive == nil)
        #expect(try Data(contentsOf: quarantined) == corrupt)
        #expect(station.inputs.account == .hoyolab(fixtureRole, fixtureAccount))
    }

    /// iOS deletes the archive with the app and keeps its Keychain items.
    @Test func aReinstalledAppForgetsTheOldSession() async throws {
        let services = try PublicFixture.services(for: .account)
        #expect(try services.vault.accounts() == [fixtureAccount])
        try FileManager.default.removeItem(at: services.storeFolder.appending(path: StationPublicStore.archiveFileName))

        let station = PublicStation(services: services)
        await station.loadSettings()

        #expect(station.inputs.account == .none)
        #expect(try services.vault.accounts().isEmpty)
    }

    @Test func anArchiveWriteFailureDoesNotReportSignInSaved() async throws {
        let station = try await openScene(.accountSignIn)
        let archive = station.services.storeFolder.appending(path: StationPublicStore.archiveFileName)
        if FileManager.default.fileExists(atPath: archive.path()) {
            try FileManager.default.removeItem(at: archive)
        }
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: false)

        let attempt = station.openSignIn()
        station.advanceSignIn(.pageLoaded(attempt))
        station.signInCookies(session, attempt: attempt)
        try await settle(station) { station.writeError != nil && !station.signIn.isSaving }

        #expect(station.signIn == .failed(.archive))
        #expect(station.inputs.account == .none)
        #expect(try station.services.vault.accounts().isEmpty)
    }

    @Test func notificationsFollowTheToggles() async throws {
        let station = try await openScene(.account)
        let notifier = try #require(station.services.notifier as? FixtureNotifier)
        try await settle(station) { notifier.scheduled.count == 2 }
        #expect(notifier.scheduled.map(\.title) == ["Battery 220/240", "Shiyu Defense closes in 24 h"])
        #expect(notifier.scheduled.map(\.fireAt) == [america(12, 4, 13, 29), america(12, 10, 3, 59, 59)])

        var settings = station.inputs.notify
        settings.batteryBeforeCap = false
        settings.doubleDrops = true
        await station.setNotify(settings)
        try await settle(station) { notifier.scheduled.first?.title != "Battery 220/240" }
        #expect(notifier.scheduled.map(\.fireAt) == [america(12, 10, 3, 59, 59), america(12, 14, 4, 0)])
        #expect(station.services.loadNotify() == settings)
    }

    @Test func guestNotificationsScheduleEndgameClosingAndDoubleDropsWithoutAnAccount() async throws {
        var inputs = try await openScene(.todayColdStart).inputs
        inputs.catalog = try PublicCatalog(generatedAt: inputs.catalog.generatedAt, agents: inputs.catalog.agents,
                                           wEngines: inputs.catalog.wEngines, bangboos: inputs.catalog.bangboos,
                                           discSets: inputs.catalog.discSets, coming: inputs.catalog.coming,
                                           codes: inputs.catalog.codes, endgame: .none)
        inputs.notify = PublicNotifySettings(batteryBeforeCap: true, endgameClosing: true, doubleDrops: true)

        let requests = PublicNotifyPlan.requests(inputs)
        #expect(requests.map(\.title) == ["Shiyu Defense closes in 24 h", "2× Combat Simulation"])
        #expect(requests.map(\.fireAt) == [america(12, 10, 3, 59, 59), america(12, 14, 4, 0)])
        #expect(requests[0].body == "Resets Fri 4:00 AM.")

        inputs.now = america(12, 3, 9, 41)
        let withAssault = PublicNotifyPlan.requests(inputs)
        #expect(withAssault.map(\.title) == [
            "Deadly Assault closes in 24 h", "Shiyu Defense closes in 24 h", "2× Combat Simulation",
        ])
        #expect(withAssault[0].fireAt == america(12, 4, 4, 0))
        #expect(withAssault[0].body == "Closes Sat 4:00 AM.")
    }

    @Test func aRefusedPermissionTurnsTheAlertsBackOff() async throws {
        let base = try PublicFixture.services(for: .accountColdStart)
        let notifier = FixtureNotifier(answer: .denied)
        let stored = FixtureNotifySettings(PublicNotifySettings())
        let services = PublicServices(storeFolder: base.storeFolder, vault: base.vault, session: base.session,
                                      now: base.now, eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI,
                                      catalogURL: base.catalogURL, fallbackRegion: base.fallbackRegion,
                                      loadGate: base.loadGate, saveGate: base.saveGate, remoteArt: false,
                                      notifier: notifier, loadNotify: stored.load, saveNotify: stored.save,
                                      webPages: base.webPages, cloudKit: .noEntitlement)
        let station = PublicStation(services: services)
        await station.start()

        await station.setNotify(PublicNotifySettings(endgameClosing: true, liveActivity: true))

        #expect(notifier.timesAsked == 1)
        #expect(station.notifyPermission == .denied)
        #expect(station.inputs.notify == PublicNotifySettings(liveActivity: true))
        #expect(stored.load() == PublicNotifySettings(liveActivity: true))
    }

    @Test func theQuickCheckOpensWithTheSessionAndRetriesTheRead() async throws {
        let station = try await openScene(.accountVerify)
        let page = try #require(station.verifyPage())
        #expect(page.host == "account.stationpublic.invalid")

        station.mergeVerifyCookies("cookie_token_v2=refreshed-ct; account_mid_v2=fixture-mid; e_nap_token=verify-nap")
        let updated = try #require(try station.services.vault.load(fixtureAccount))
        #expect(updated.headerValue.contains("cookie_token_v2=refreshed-ct"))
        #expect(updated.headerValue.contains("e_nap_token=verify-nap"))

        await station.retryReads()
        #expect(station.inputs.gate == .open)
        #expect(AccountBoard(station.inputs).hoyolab?.status.detail == "Signed in · read 9:41 AM")
    }

    @Test func aReadOnlySessionCanReadButCopiesCodesUntilVerificationAddsTheRedeemToken() async throws {
        let station = try await openScene(.accountSignIn)
        let attempt = station.openSignIn()
        station.advanceSignIn(.pageLoaded(attempt))
        #expect(station.checkSignIn("ltoken_v2=fixture-ltoken; ltuid_v2=200000042", attempt: attempt))
        try await settle(station) { station.signIn == .signedIn(fixtureRole) && station.inputs.today != nil }
        let code = try #require(CodeRedemption.Code(rawValue: "FINALITY34"))

        #expect(!EventsBoard(station.inputs).codes.canRedeem)
        #expect(station.inputs.redemption(of: code).phase == .unlinkedCopyOnly)
        await station.redeem(code)
        #expect(station.inputs.archive.claims.redemptions(of: fixtureRole.uid).isEmpty)

        station.mergeVerifyCookies("cookie_token_v2=refreshed-ct; account_mid_v2=fixture-mid")
        #expect(EventsBoard(station.inputs).codes.canRedeem)
        #expect(station.inputs.redemption(of: code).phase == .ready)
        #expect(try station.services.vault.load(fixtureAccount)?.canRedeemCodes == true)
    }

    @Test func signInHoldsPartialCookiesUntilRedeemTokenArrivesOnLoginHost() async throws {
        let station = try await openScene(.accountSignIn)
        let attempt = station.openSignIn()
        station.advanceSignIn(.pageLoaded(attempt))

        station.signInCookies("ltoken_v2=fixture-ltoken; ltuid_v2=200000042", attempt: attempt)
        #expect(station.signIn == .waiting(attempt))

        station.signInCookies(
            "ltoken_v2=fixture-ltoken; ltuid_v2=200000042; cookie_token_v2=fixture-ct; account_mid_v2=fixture-mid",
            attempt: attempt
        )
        try await settle(station) { station.signIn == .signedIn(fixtureRole) }
        let saved = try #require(try station.services.vault.load(fixtureAccount))
        #expect(saved.canRedeemCodes)
    }

    @Test func signInCommitsPartialJarAfterNavigatingToChronicleAndDebounce() async throws {
        let base = try PublicFixture.services(for: .accountSignIn)
        let services = PublicServices(storeFolder: base.storeFolder, vault: base.vault, session: base.session,
                                      now: base.now, eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI,
                                      catalogURL: base.catalogURL, fallbackRegion: base.fallbackRegion,
                                      loadGate: base.loadGate, saveGate: base.saveGate, remoteArt: false,
                                      notifier: base.notifier, loadNotify: base.loadNotify, saveNotify: base.saveNotify,
                                      webPages: base.webPages, cloudKit: .noEntitlement,
                                      signInCookieDebounce: .milliseconds(40))
        let station = PublicStation(services: services)
        await station.start()

        let attempt = station.openSignIn()
        station.advanceSignIn(.pageLoaded(attempt))
        let chronicleURL = URL(string: "https://act.hoyolab.com/app/zzz-game-record/m.html")!

        station.signInCookies("ltoken_v2=fixture-ltoken; ltuid_v2=200000042", attempt: attempt)
        #expect(station.signIn == .waiting(attempt))

        station.signInNavigated(to: chronicleURL, attempt: attempt)
        #expect(station.signIn == .waiting(attempt))

        try await settle(station) { station.signIn == .signedIn(fixtureRole) }
        #expect(try station.services.vault.load(fixtureAccount) != nil)
    }

    @Test(arguments: [1034, 10035])
    func signInRoleCaptchaRecoversViaVerifyPageAndMergedCookies(retcode: Int) async throws {
        let base = try PublicFixture.services(for: .accountSignIn)
        let fixture = PublicFixture.accountRouter(PublicFixtureScene.accountSignIn.setup)
        let captcha = Mutex(true)
        let session = PublicFixtureProtocol.session { request in
            if request.url?.host() == "api-account-os.hoyolab.com" {
                if captcha.withLock({ $0 }) {
                    return .data(Data(#"{"retcode":\#(retcode),"message":"captcha"}"#.utf8))
                }
                return .data(Data("""
                {"retcode":0,"data":{"list":[
                    {"game_biz":"nap_global","region":"prod_gf_us","game_uid":"1000000042","nickname":"Proxy","level":60},
                    {"game_biz":"nap_global","region":"prod_gf_jp","game_uid":"1300002186","nickname":"Asia","level":38}
                ]}}
                """.utf8))
            }
            return fixture(request)
        }
        let services = PublicServices(storeFolder: base.storeFolder, vault: base.vault, session: session,
                                      now: base.now, eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI,
                                      catalogURL: base.catalogURL, fallbackRegion: base.fallbackRegion,
                                      loadGate: base.loadGate, saveGate: base.saveGate, remoteArt: false,
                                      notifier: base.notifier, loadNotify: base.loadNotify, saveNotify: base.saveNotify,
                                      webPages: base.webPages, cloudKit: .noEntitlement)
        let station = PublicStation(services: services)
        await station.start()

        let attempt = station.openSignIn()
        station.advanceSignIn(.pageLoaded(attempt))
        station.signInCookies(
            "ltoken_v2=fixture-ltoken; ltuid_v2=200000042; cookie_token_v2=fixture-ct; account_mid_v2=fixture-mid",
            attempt: attempt
        )
        try await settle(station) { station.signIn == .failed(.roles(.captchaRequired(retcode: retcode))) }
        #expect(station.signInVerifyPage() != nil)

        captcha.withLock { $0 = false }
        station.mergeSignInVerifyCookies("e_nap_token=post-captcha")
        let retry = try #require(station.retrySignInAfterVerify())
        try await settle(station) {
            if case .choosing(retry, _, _) = station.signIn { return true }
            return false
        }
        station.advanceSignIn(.youCancelChoosing)
        #expect(station.signIn == .waiting(retry))
        #expect(station.signIn.canReload && station.signIn.canCheck)
        #expect(!station.checkSignIn("", attempt: attempt))
        #expect(station.checkSignIn("", attempt: retry))
        try await settle(station) {
            if case .choosing(retry, _, _) = station.signIn { return true }
            return false
        }
        station.advanceSignIn(.youChoose(fixtureRole))
        try await settle(station) {
            station.signIn == .signedIn(fixtureRole)
                && station.inputs.today != nil
                && !station.inputs.isReading
                && station.inputs.banners != nil
                && !station.inputs.companion.isLoadingCycle
        }
        let saved = try #require(try station.services.vault.load(fixtureAccount))
        #expect(saved.headerValue.contains("e_nap_token=post-captcha"))
    }

    @Test func guestServerRegionPersistsAndUpdatesInputs() async throws {
        let base = try PublicFixture.services(for: .accountColdStart)
        let saved = FixtureRegionStore()
        let services = PublicServices(storeFolder: base.storeFolder, vault: base.vault, session: base.session,
                                      now: base.now, eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI,
                                      catalogURL: base.catalogURL, fallbackRegion: .america,
                                      loadGate: base.loadGate, saveGate: base.saveGate, remoteArt: false,
                                      notifier: base.notifier, loadNotify: base.loadNotify, saveNotify: base.saveNotify,
                                      webPages: base.webPages, cloudKit: .noEntitlement,
                                      saveFallbackRegion: saved.save)
        let station = PublicStation(services: services)
        await station.start()
        #expect(station.inputs.region == .america)

        await station.setFallbackRegion(.europe)
        #expect(station.inputs.region == .europe)
        #expect(saved.latest() == .europe)
    }

    @Test func foregroundSystemPermissionRefreshTracksLiveActivitiesAndNotifications() async throws {
        let base = try PublicFixture.services(for: .account)
        let allowed = FixtureBoolFlag(false)
        let notifier = FixtureMutableNotifier(permission: .denied)
        let services = PublicServices(storeFolder: base.storeFolder, vault: base.vault, session: base.session,
                                      now: base.now, eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI,
                                      catalogURL: base.catalogURL, fallbackRegion: base.fallbackRegion,
                                      loadGate: base.loadGate, saveGate: base.saveGate, remoteArt: false,
                                      notifier: notifier, loadNotify: base.loadNotify, saveNotify: base.saveNotify,
                                      webPages: base.webPages, cloudKit: .noEntitlement,
                                      liveActivitiesAllowed: allowed.get)
        let station = PublicStation(services: services)
        await station.start()
        await station.resumed()
        #expect(station.notifyPermission == .denied)
        #expect(!station.liveActivitySystemAllowed)
        #expect(station.settingsBoard.needsSystemSettings)
        #expect(!station.settingsBoard.canChange(.liveActivity))
        #expect(!station.settingsBoard.canChange(.doubleDrops))

        notifier.set(.allowed)
        allowed.set(true)
        await station.resumed()
        #expect(station.notifyPermission == .allowed)
        #expect(station.liveActivitySystemAllowed)
        #expect(!station.settingsBoard.needsSystemSettings)
        #expect(station.settingsBoard.canChange(.liveActivity))
        #expect(station.settingsBoard.canChange(.doubleDrops))
        try await settle(station) { notifier.scheduled.count == 2 }
        #expect(notifier.scheduled.map(\.title) == ["Battery 220/240", "Shiyu Defense closes in 24 h"])

        notifier.set(.denied)
        await station.resumed()
        try await settle(station) { notifier.scheduled.isEmpty }
        #expect(station.settingsBoard.notify.batteryBeforeCap)
    }

    @Test func embeddedSignInIdentifiesGoogleAccountsByHost() {
        #expect(PublicWebPage.isGoogleSignIn(URL(string: "https://accounts.google.com/o/oauth2/v2/auth")))
        #expect(PublicWebPage.isGoogleSignIn(URL(string: "https://ACCOUNTS.GOOGLE.COM./signin")))
        #expect(!PublicWebPage.isGoogleSignIn(PublicWebPages.signInURL))
        #expect(!PublicWebPage.isGoogleSignIn(PublicWebPages.battleChronicleURL))
        #expect(!PublicWebPage.isGoogleSignIn(URL(string: "https://account.hoyolab.com/?next=accounts.google.com")))
        #expect(!PublicWebPage.isGoogleSignIn(URL(string: "about:blank")))
    }

    @Test func theLiveSignInPageAsksHoYoLABForTheChronicleSession() throws {
        let page = PublicWebPages.hoyolab.signIn
        guard case .remote(let url) = page.source else { throw PublicSignInPageError.notRemote }
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })

        #expect(components.host == "account.hoyolab.com")
        #expect(components.path == "/login-platform/index.html")
        #expect(query["token_type"] == "6")
        #expect(query["game_biz"] == "nap_global")
        #expect(query["ux_mode"] == "redirect")
        #expect(query["redirect_url"] == "https://act.hoyolab.com/app/zzz-game-record/m.html")
        #expect(page.cookies.isEmpty)
    }

    @Test func verificationPrefersTheRefreshedCookieOverTheSeededCopy() async throws {
        let station = try await openScene(.accountVerify)
        let existing = try #require(try station.services.vault.load(fixtureAccount))
        let page = PublicWebPages.hoyolab.verify(existing)
        let cookieName = "ltoken_v2"
        let seed = try #require(page.cookies.first { $0.name == cookieName })
        let old = try #require(HTTPCookie(properties: [
            .name: cookieName, .value: seed.value, .domain: seed.domain, .path: "/",
        ]))
        let fresh = try #require(HTTPCookie(properties: [
            .name: cookieName, .value: "fixture-rotated", .domain: "act.hoyolab.com", .path: "/",
        ]))

        #expect(station.mergeVerifyCookies(page.cookieHeader(from: [old, fresh])))
        let saved = try #require(try station.services.vault.load(fixtureAccount))
        #expect(saved.headerValue.contains("ltoken_v2=fixture-rotated"))
        #expect(saved.canRedeemCodes)
    }

    @Test func theVerifyPageCarriesOnlyThisSession() {
        let jar = PublicFixture.jar
        let verify = PublicWebPages.hoyolab.verify(jar)
        #expect(verify.cookies.map(\.name) == ["ltoken_v2", "ltuid_v2", "cookie_token_v2", "account_mid_v2"])
        #expect(Set(verify.cookies.map(\.domain)) == [".hoyolab.com"])

        let cookies = [("ltoken_v2", ".hoyolab.com"), ("ltuid_v2", "account.hoyolab.com"), ("tracker", ".example.com")]
            .compactMap { HTTPCookie(properties: [.name: $0.0, .value: "v", .domain: $0.1, .path: "/"]) }
        #expect(verify.cookieHeader(from: cookies) == "ltoken_v2=v; ltuid_v2=v")
    }
}

private enum PublicSignInPageError: Error {
    case notRemote
}

nonisolated private final class FixtureRegionStore: Sendable {
    private let value = Mutex<ServerRegion?>(nil)
    func save(_ region: ServerRegion) { value.withLock { $0 = region } }
    func latest() -> ServerRegion? { value.withLock { $0 } }
}

nonisolated private final class FixtureBoolFlag: Sendable {
    private let value: Mutex<Bool>
    init(_ initial: Bool) { value = Mutex(initial) }
    func get() -> Bool { value.withLock { $0 } }
    func set(_ next: Bool) { value.withLock { $0 = next } }
}

nonisolated private final class FixtureMutableNotifier: PublicNotifier {
    private let value: Mutex<PublicNotifyPermission>
    private let requests = Mutex<[PublicNotification]>([])
    var scheduled: [PublicNotification] { requests.withLock { $0 } }
    init(permission: PublicNotifyPermission) { value = Mutex(permission) }
    func set(_ next: PublicNotifyPermission) { value.withLock { $0 = next } }
    func permission() async -> PublicNotifyPermission { value.withLock { $0 } }
    func requestPermission() async -> PublicNotifyPermission { value.withLock { $0 } }
    func replace(with requests: [PublicNotification]) async {
        self.requests.withLock { $0 = requests }
    }
}
