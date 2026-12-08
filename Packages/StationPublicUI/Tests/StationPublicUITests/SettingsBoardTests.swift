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
        #expect(initial.cloudKitStatus == "Unavailable in this build")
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
        #expect(board.notificationStatus == "Off in iOS Settings")
        #expect(board.liveActivityStatus == "Allowed")
        #expect(board.cloudKitStatus == "Sync unavailable")
        #expect(board.lastBackup == "Never exported")

        let liveOff = SettingsBoard(notify: .init(), notifyPermission: .allowed, liveActivitiesAllowed: false,
                                    backup: .init(), counts: .init(PublicArchive()), guestRegion: .america)
        #expect(SettingsBoard.Notification.allCases.map(liveOff.canChange) == [true, true, true, false])
        #expect(liveOff.liveActivityStatus == "Off in iOS Settings")
    }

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
