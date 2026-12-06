import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct AccountBoardTests {
    private func board(_ scene: PublicFixtureScene) async throws -> AccountBoard {
        let station = try await openScene(scene)
        await station.loadAccount()
        return AccountBoard(station.inputs)
    }

    @Test func aLinkedProxyReadsLikePaper() async throws {
        let board = try await board(.account)

        #expect(!board.coldStart)
        #expect(board.header == AccountBoard.Header(title: "Inter-Knot Lv 60", uidLine: "UID 1000····42 · America",
                                                    monogram: "P"))
        #expect(board.wells.map(\.value) == ["345", "36", "14", "355"])
        #expect(board.wells.map(\.label) == ["Days", "Agents", "Bangboos", "Awards"])
        #expect(board.hoyolab == AccountBoard.Source(title: "HoYoLAB",
                                                     status: .init(lamp: .green, detail: "Signed in · read 9:41 AM"),
                                                     action: .refreshHoYoLAB, isEnabled: true))
        #expect(board.enka?.status == .init(lamp: .green, detail: "6 showcase builds · read 2 h ago"))
        #expect(board.enka?.isEnabled == true)
        #expect(board.proxies?.detail == "2 UIDs on this phone")
        #expect(board.proxies?.options.map(\.detail) == ["UID 1000····42 · America", "UID 1300····86 · Asia"])
        #expect(board.proxies?.options.map(\.title) == ["1000····42 · America", "1300····86 · Asia"])
        #expect(board.archive.figures.map(\.value) == ["28", "23", "63"])
        #expect(board.archive.detail?.hasPrefix("since Jun 1 · ") == true)
        #expect(board.archive.note == "Pulls kept past HoYoLAB's six-month window.")
        #expect(board.backup == .init(lamp: .green, detail: "iCloud Drive · today 9:38 AM"))
        #expect(board.notify.map(\.detail) == [
            "At 220 · today 1:29 PM", "24 h before Shiyu or Deadly Assault ends",
            "When a 2× window opens · next Mon Dec 14", "Battery and endgame clocks on the Lock Screen",
        ])
        #expect(board.notify.map(\.isOn) == [true, true, false, true])
        #expect(board.canSignOut)
    }

    @Test func anExpiredSessionKeepsTheLastReads() async throws {
        let board = try await board(.accountExpired)

        #expect(board.hoyolab?.status == .init(lamp: .amber, detail: "Session expired · read 6:29 AM"))
        #expect(board.hoyolab?.action == .signIn)
        #expect(board.wells.map(\.value) == ["345", "36", "14", "355"])
        #expect(board.notify.first?.detail == "At 220 · today 10:17 AM")
    }

    @Test func aPausedReadAsksForTheCheck() async throws {
        let board = try await board(.accountVerify)

        #expect(board.hoyolab?.status == .init(lamp: .amber, detail: "Verify in HoYoLAB · read 8:53 AM"))
        #expect(board.hoyolab?.action == .verify)
        #expect(board.hoyolab?.action?.isLit == true)
    }

    @Test func noProxyIsTheLinkCardOrTheOfflineCard() async throws {
        let cold = try await board(.accountColdStart)
        #expect(cold.coldStart && !cold.isOffline)
        #expect(cold.header == nil && cold.hoyolab == nil && cold.proxies == nil)

        let offline = try await board(.accountOffline)
        #expect(offline.coldStart && offline.isOffline)
    }

    @Test func theBackupSheetSaysWhereAndWhat() async throws {
        let sheet = try await board(.accountBackup).backupSheet

        #expect(sheet.place == "iCloud Drive › Ridu Station")
        #expect(sheet.status == .init(lamp: .green, detail: "Today 9:38 AM · a copy stays on this phone"))
        #expect(sheet.cloudKit == nil)
        #expect(sheet.contents.map(\.label) == ["Endgame cycles", "Build snapshots", "Pulls"])
        #expect(sheet.file.hasPrefix("StationPublic-2026-12-04.stationpublic.json · "))
    }

    @Test func theBackupSheetShowsCloudKitOnlyWhenEntitled() {
        var inputs = PublicInputs(now: america(12, 4, 9, 41))
        inputs.backup.cloudKit = .unavailable(.entitlementMissing)
        #expect(AccountBoard(inputs).backupSheet.cloudKit == nil)

        inputs.backup.cloudKit = .available
        #expect(AccountBoard(inputs).backupSheet.cloudKit == "On")
    }

    @Test func theBackupListsThePullPlannerOnceItHoldsAWallet() async throws {
        let sheet = AccountBoard(try await openScene(.pulls).inputs).backupSheet

        #expect(sheet.contents.last == AccountBoard.Figure(value: "134 by Dec 31", label: "Pull Planner"))
    }

    @Test func offlineDisablesOnlyTheKeysThatNeedTheNetwork() {
        var inputs = PublicInputs(now: america(12, 4, 9, 41), account: .hoyolab(fixtureRole, fixtureAccount))
        inputs.gate = .retryLater(.offline, at: america(12, 4, 9, 46))
        inputs.archive.profiles.upsert(fixtureRole, linkedAccount: fixtureAccount)

        let board = AccountBoard(inputs)
        #expect(board.isOffline)
        #expect(board.hoyolab == AccountBoard.Source(title: "HoYoLAB", status: .init(lamp: .red, detail: "Offline"),
                                                     action: .refreshHoYoLAB, isEnabled: false))
        #expect(board.enka?.isEnabled == false)
        #expect(board.notify.map(\.isEnabled) == [true, true, true, true])
        #expect(board.canSignOut)
    }

    @Test func enkaProblemsReadPlainly() {
        var inputs = PublicInputs(now: america(12, 4, 9, 41), account: .uidOnly(fixtureRole))
        inputs.agentReads.showcaseTriedAt = america(12, 4, 9, 40)
        inputs.agentReads.showcaseError = .playerNotFound

        #expect(AccountBoard(inputs).enka?.status == .init(lamp: .amber, detail: "No showcase for this UID"))
        #expect(AccountBoard(inputs).hoyolab == AccountBoard.Source(title: "HoYoLAB", status: .init(lamp: .off,
                                                                    detail: "Not signed in"),
                                                                    action: .signIn, isEnabled: true))
        inputs.agentReads.showcaseError = .rateLimited
        #expect(AccountBoard(inputs).enka?.status.detail == "Enka is busy")
        inputs.agentReads.showcaseError = nil
        #expect(AccountBoard(inputs).enka?.status == .init(lamp: .off, detail: "Not read yet"))
    }

    @Test func deniedAlertsLockTheirTogglesButNotTheLiveActivity() {
        var inputs = PublicInputs(now: america(12, 4, 9, 41))
        inputs.notifyPermission = .denied

        let board = AccountBoard(inputs)
        #expect(board.notify.map(\.isEnabled) == [false, false, false, true])
        #expect(board.notifyNote == "Alerts are off for this app in iOS Settings.")
        #expect(board.showsOpenSettingsLink)
    }

    @Test func disallowedLiveActivitiesDisableOnlyTheLiveActivityToggle() {
        var inputs = PublicInputs(now: america(12, 4, 9, 41))
        inputs.notifyPermission = .allowed
        inputs.notify = PublicNotifySettings(batteryBeforeCap: true, liveActivity: true)

        let board = AccountBoard(inputs, liveActivitySystemAllowed: false)
        #expect(board.notify.map(\.isEnabled) == [true, true, true, false])
        #expect(!board.liveActivitySystemAllowed)
        #expect(board.notifyNote == "Live Activities are off for this app in iOS Settings.")
        #expect(board.showsOpenSettingsLink)

        inputs.notifyPermission = .denied
        let bothOff = AccountBoard(inputs, liveActivitySystemAllowed: false)
        #expect(bothOff.notify.map(\.isEnabled) == [false, false, false, false])
        #expect(bothOff.notifyNote == "Notifications and Live Activities are off for this app in iOS Settings.")
        #expect(bothOff.showsOpenSettingsLink)
    }

    @Test func coldStartExposesDisclaimerBackupRegionAndDoubleDrops() async throws {
        let board = try await board(.accountColdStart)
        #expect(board.coldStart)
        #expect(board.canChooseServerRegion)
        #expect(board.canImportBackup)
        #expect(board.doubleDropsNotify.kind == .doubleDrops)
        #expect(board.compliance.disclaimer.localizedCaseInsensitiveContains("unofficial"))
        #expect(board.compliance.disclaimer.contains("HoYoverse"))
        #expect(board.compliance.disclaimer.contains("COGNOSPHERE"))
        #expect(!board.compliance.disclaimer.contains("ZZZ Station"))
        #expect(board.compliance.licenseDetail.contains("Kaush10/ridu-station"))
        #expect(board.compliance.licenseTitle.contains("GPLv3"))
        #expect(board.compliance.sourceURL.absoluteString == "https://github.com/Kaush10/ridu-station")
        #expect(board.compliance.privacyDetail.localizedCaseInsensitiveContains("keychain"))
        #expect(board.compliance.privacyURL.lastPathComponent == "PRIVACY.md")
        #expect(board.compliance.noticesURL.lastPathComponent == "THIRD_PARTY_NOTICES.md")
    }

    @Test func chroniclePrivateExposesInstructionAndHoYoLABURL() {
        var inputs = PublicInputs(now: america(12, 4, 9, 41), account: .hoyolab(fixtureRole, fixtureAccount))
        inputs.gate = .paused(.chroniclePrivate(retcode: 10102), since: america(12, 4, 8, 53))
        let board = AccountBoard(inputs)
        #expect(board.isChroniclePrivate)
        #expect(board.hoyolab?.action == .retry)
        #expect(PublicWebPages.battleChronicleURL.absoluteString == "https://act.hoyolab.com/app/zzz-game-record/index.html")
    }

    @Test func anAccountPageOpensByLink() {
        #expect(PublicLink(path: "today?sheet=account&page=backup")?.sheet == .accountPage(.backup))
        #expect(PublicLink(path: "agents?sheet=account&page=signIn")?.sheet == .accountPage(.signIn))
        #expect(PublicLink(path: "today?sheet=account")?.sheet == .account)
        #expect(PublicLink(path: "today?sheet=account&page=nope") == nil)
        #expect(PublicLink(path: "today?sheet=account&page=uid")?.extras == [:])
        #expect(PublicSheetRoute.accountPage(.verify).isAccount)
        #expect(!PublicSheetRoute.codes.isAccount)
    }

    @Test func formatsBytesTheWayFilesDoes() {
        #expect(AccountFormat.bytes(238) == "238 bytes")
        #expect(AccountFormat.bytes(68_412) == "68 KB")
        #expect(AccountFormat.bytes(4_212_000) == "4.2 MB")
    }
}
