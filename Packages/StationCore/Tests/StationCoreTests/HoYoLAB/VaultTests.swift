import Foundation
import Testing
@testable import StationCore

struct VaultTests {
    let storage = MemorySecretStorage()
    var vault: PublicKeychainVault { PublicKeychainVault(storage: storage) }

    func jar(_ uid: String, token: String = "fixture-ltoken") throws -> HoYoLABCookieJar {
        try #require(HoYoLABCookieJar(cookieHeader: "ltoken_v2=\(token); ltuid_v2=\(uid); _ga=tracker"))
    }

    func account(_ uid: String) throws -> HoYoLABAccountID {
        try #require(HoYoLABAccountID(rawValue: uid))
    }

    @Test func savesLoadsListsAndRemovesJarsPerAccount() throws {
        try vault.save(try jar("200000042"))
        try vault.save(try jar("200000007"))
        try vault.save(try jar("200000042", token: "fixture-ltoken-rotated"))

        #expect(try vault.accounts().map(\.rawValue) == ["200000007", "200000042"])
        let loaded = try #require(try vault.load(try account("200000042")))
        #expect(loaded.headerValue == "ltoken_v2=fixture-ltoken-rotated; ltuid_v2=200000042")

        try vault.remove(try account("200000042"))
        #expect(try vault.accounts().map(\.rawValue) == ["200000007"])
        #expect(try vault.load(try account("200000042")) == nil)
    }

    @Test func storesOnlyAllowlistedCookies() throws {
        try vault.save(try jar("200000042"))
        #expect(String(decoding: storage.everything, as: UTF8.self) == "ltoken_v2=fixture-ltoken; ltuid_v2=200000042")
    }

    @Test func refusesAStoredSecretThatIsNoLongerAUsableJar() throws {
        storage.plant("cookie_token_v2=fixture", account: "200000042")
        let planted = try account("200000042")
        #expect(throws: HoYoLABVaultError.unreadable(planted)) { try vault.load(planted) }
    }
}
