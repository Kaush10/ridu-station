import Foundation
import StationCore
import Testing

/// The Public vault against the real Keychain: only an app-hosted run has the entitlement, so it lives here.
struct PublicKeychainTests {
    @Test func aJarRoundTripsThroughTheKeychain() throws {
        let uid = "29\(Int.random(in: 1_000_000...9_999_999))"
        let account = try #require(HoYoLABAccountID(rawValue: uid))
        let jar = try #require(HoYoLABCookieJar(cookieHeader: "ltoken_v2=fixture-ltoken; ltuid_v2=\(uid); _ga=tracker"))
        let vault = PublicKeychainVault(storage: KeychainSecretStorage())
        defer { try? vault.remove(account) }

        try vault.save(jar)
        let loaded = try #require(try vault.load(account))
        #expect(loaded == jar)
        #expect(loaded.headerValue == "ltoken_v2=fixture-ltoken; ltuid_v2=\(uid)")
        #expect(try vault.accounts().contains(account))

        try vault.remove(account)
        #expect(try vault.load(account) == nil)
        #expect(try !vault.accounts().contains(account))
    }
}

struct PublicAppGroupTests {
    @Test func theAppAndEmbeddedWidgetUseTheSameGroupStore() async throws {
        let plugins = try #require(Bundle.main.builtInPlugInsURL)
        let widget = try #require(Bundle(url: plugins.appending(path: "RiduStationWidgets.appex")))
        let group = "group.com.kaush.ridustation"
        #expect(StationPublicStore.appGroupIdentifier(in: .main) == group)
        #expect(StationPublicStore.appGroupIdentifier(in: widget) == group)
        let location = StationPublicStore.location(in: .main)
        #expect(location.widgetsCanRead)
        #expect(StationPublicStore.location(in: widget) == location)

        let folder = location.folder.appending(path: "Test-\(UUID())", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try StationPublicStore(folder: folder)
        let uid = try #require(GameUID(rawValue: "1300002186"))
        try await store.update { archive in
            archive.profiles.upsert(.init(uid: uid, region: .asia, nickname: "Fixture", level: 1), linkedAccount: nil)
        }
        let widgetFolder = StationPublicStore.location(in: widget).folder.appending(path: folder.lastPathComponent)
        let snapshot = try #require(PublicWidgetSnapshot.read(from: widgetFolder))
        #expect(snapshot.selected?.id == uid)
        let reopened = try StationPublicStore(folder: folder)
        #expect(await reopened.archive.profiles.selectedUID == uid)
    }
}
