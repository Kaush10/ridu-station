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
