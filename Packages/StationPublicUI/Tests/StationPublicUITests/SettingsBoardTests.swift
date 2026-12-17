import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct SettingsBoardTests {
    @Test func changingPreferencesDoesNotChangeAccountAndSwitchingProxiesKeepsAppSettings() async throws {
        let station = try await openScene(.account)
        await station.loadSettings()
        let account = AccountBoard(station.inputs)
        let contents = station.inputs.archive
        let initial = station.settingsBoard
        #expect(initial.guestRegion == nil)
        #expect(initial.lastBackup.hasPrefix("iCloud Drive › Ridu Station · "))
        #expect(initial.cloudKitStatus == nil)
        #expect(initial.counts.cycles == 28)
        #expect(initial.counts.snapshots == 23)
        #expect(initial.counts.pulls == 63)

        let preferences = PublicNotifySettings(doubleDrops: true)
        await station.setNotify(preferences)
        #expect(station.settingsBoard.notify == preferences)
        #expect(AccountBoard(station.inputs) == account)
        #expect(station.inputs.archive == contents)

        let expected = station.settingsBoard
        let showcase = try #require(account.proxies?.options.last?.uid)
        await station.selectProfile(showcase)
        #expect(station.inputs.uid == showcase)
        #expect(station.inputs.account.isLinked == false)
        #expect(station.settingsBoard == expected)
        let relaunched = PublicStation(services: station.services)
        #expect(relaunched.settingsBoard.notify == preferences)
    }

    @Test func osPermissionsIndependentlyDisableTheirControls() {
        let board = SettingsBoard(notify: .init(batteryBeforeCap: true, liveActivity: true), notifyPermission: .denied,
                                  liveActivitiesAllowed: true, backup: .init(cloudKit: .unavailable(.notBuilt)),
                                  counts: .init(PublicArchive()), guestRegion: .america)
        #expect(SettingsBoard.Notification.allCases.map(board.canChange) == [false, false, false, true])
        #expect(!board.isEnabled(.batteryBeforeCap))
        #expect(board.isEnabled(.liveActivity))
        #expect(board.cloudKitStatus == nil)
        #expect(board.lastBackup == "Never exported")

        let liveOff = SettingsBoard(notify: .init(liveActivity: true), notifyPermission: .allowed, liveActivitiesAllowed: false,
                                    backup: .init(), counts: .init(PublicArchive()), guestRegion: .america)
        #expect(SettingsBoard.Notification.allCases.map(liveOff.canChange) == [true, true, true, false])
        #expect(!liveOff.isEnabled(.liveActivity))
        #expect(liveOff.notify.liveActivity)

        let notRequested = SettingsBoard(notify: .init(), notifyPermission: .unknown, liveActivitiesAllowed: true,
                                         backup: .init(), counts: .init(PublicArchive()), guestRegion: nil)
        #expect(notRequested.canChange(.batteryBeforeCap))
        #expect(!notRequested.needsSystemSettings)
    }

    @Test func liveActivitySwitchPersistsWithoutChangingAlertChoices() async throws {
        let station = try await openScene(.settings)
        await station.loadSettings()
        let original = station.inputs.notify
        #expect(original.liveActivity)
        await station.setNotification(.liveActivity, enabled: false)
        var expected = original
        expected.liveActivity = false
        #expect(station.inputs.notify == expected)
        let relaunched = PublicStation(services: station.services)
        #expect(relaunched.inputs.notify == expected)
        await relaunched.setNotification(.liveActivity, enabled: true)
        #expect(relaunched.inputs.notify == original)
    }

    @Test func settingsAndAccountDrawersAreMutuallyExclusiveInNavigation() {
        let navigation = PublicNavigation()
        navigation.open(PublicLink(root: .today, sheet: .account))
        #expect(navigation.sheet(of: .today) == .account)
        #expect(!navigation.isShowingSettings(of: .today))

        navigation.presentSettings(on: .today)
        #expect(navigation.isShowingSettings(of: .today))
        #expect(navigation.sheet(of: .today) == nil)

        navigation.open(PublicLink(root: .today, showsSettings: true))
        #expect(navigation.isShowingSettings(of: .today))
        navigation.dismissShellDrawer(on: .today)
        #expect(!navigation.isShowingSettings(of: .today))
    }

    #if DEBUG || TESTFLIGHT
    @Test func todayReplaysStayCoveredUntilCeremonyLabCloses() {
        let navigation = PublicNavigation()
        navigation.presentSettings(on: .today)
        #expect(navigation.hasSheet(on: .today))

        navigation.presentCeremonyLab(on: .today)
        #expect(navigation.isShowingCeremonyLab(of: .today))
        #expect(navigation.hasSheet(on: .today))

        navigation.dismissShellDrawer(on: .today)
        #expect(!navigation.hasSheet(on: .today))
    }
    #endif

    @Test func guestRegionAndDeviceStorageAreAvailableWithoutAnAccount() async throws {
        let station = try PublicStation(services: PublicFixture.services(for: .accountColdStart))
        let cache = station.services.companionCacheDirectory
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try Data(repeating: 65, count: 238).write(to: cache.appending(path: "fixture.json"))
        await station.loadSettings()

        #expect(station.settingsBoard.guestRegion == .america)
        #expect(SettingsBoard.bytes(station.settingsBoard.backup.companionCacheBytes) == "238 bytes")
        await station.setFallbackRegion(.asia)
        #expect(station.settingsBoard.guestRegion == .asia)
        #expect(station.inputs.region == .asia)
        #expect(AccountBoard(station.inputs).coldStart)
        #expect(SettingsBoard.privacyURL.lastPathComponent == "PRIVACY.md")
        #expect(SettingsBoard.noticesURL.lastPathComponent == "THIRD_PARTY_NOTICES.md")
        #expect(SettingsBoard.supportURL.lastPathComponent == "issues")
    }
}
