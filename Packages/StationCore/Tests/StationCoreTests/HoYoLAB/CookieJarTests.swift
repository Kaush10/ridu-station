import Foundation
import Testing
@testable import StationCore

struct CookieJarTests {
    static let pasted = """
    Cookie: _HYVE=fixture-tracker; ltoken_v2=fixture-ltoken; ltuid_v2=200000042; ltmid_v2=fixture-mid; \
    cookie_token_v2=fixture-cookie-token; account_mid_v2=fixture-mid; mi18nLang=en-us; e_nap_token=fixture-nap
    """

    @Test func keepsOnlyAllowlistedCookiesInAStableOrder() throws {
        let jar = try #require(HoYoLABCookieJar(cookieHeader: Self.pasted))
        #expect(jar.headerValue == "ltoken_v2=fixture-ltoken; ltuid_v2=200000042; ltmid_v2=fixture-mid; "
            + "cookie_token_v2=fixture-cookie-token; account_mid_v2=fixture-mid; e_nap_token=fixture-nap")
        #expect(jar.accountID.rawValue == "200000042")
    }

    @Test func acceptsTheV1PairAndRejectsJarsWithoutALoginPair() throws {
        let v1 = try #require(HoYoLABCookieJar(cookieHeader: "ltoken=fixture-v1; ltuid=300000042; cookie_token=fixture-ct"))
        #expect(v1.headerValue == "ltoken=fixture-v1; ltuid=300000042; cookie_token=fixture-ct")
        #expect(v1.accountID.rawValue == "300000042")
        #expect(HoYoLABCookieJar(cookieHeader: "ltoken_v2=fixture-ltoken; ltmid_v2=fixture-mid") == nil)
        #expect(HoYoLABCookieJar(cookieHeader: "cookie_token_v2=fixture; account_id_v2=200000042") == nil)
        #expect(HoYoLABCookieJar(cookieHeader: "ltoken_v2=fixture-ltoken; ltuid_v2=not-a-number") == nil)
    }

    @Test func anAccountCenterSessionIsAccountOnly() {
        #expect(HoYoLABCookieJar.isAccountOnly(cookieHeader: "cookie_token_v2=fixture-ct; account_id_v2=200000042"))
        #expect(HoYoLABCookieJar.isAccountOnly(cookieHeader: "cookie_token=fixture-ct; account_id=300000042"))
        #expect(!HoYoLABCookieJar.isAccountOnly(cookieHeader: Self.pasted))
        #expect(!HoYoLABCookieJar.isAccountOnly(cookieHeader: "_HYVUUID=fixture; mi18nLang=en-us"))
        #expect(!HoYoLABCookieJar.isAccountOnly(cookieHeader: ""))
    }

    @Test func knowsWhetherItCanRedeemCodes() throws {
        #expect(try #require(HoYoLABCookieJar(cookieHeader: Self.pasted)).canRedeemCodes)
        let readOnly = try #require(HoYoLABCookieJar(cookieHeader: "ltoken_v2=fixture-ltoken; ltuid_v2=200000042"))
        #expect(!readOnly.canRedeemCodes)
    }

    @Test func mergingRefreshedCookiesUpdatesTokensWithoutCrossAccountLeak() throws {
        let base = try #require(HoYoLABCookieJar(cookieHeader: "ltoken_v2=old-ltoken; ltuid_v2=200000042; ltmid_v2=mid"))
        #expect(!base.canRedeemCodes)

        let refreshed = base.merging(cookieHeader: "cookie_token_v2=fresh-ct; account_mid_v2=mid; e_nap_token=fresh-nap; tracker=drop")
        #expect(refreshed.canRedeemCodes)
        #expect(refreshed.headerValue == "ltoken_v2=old-ltoken; ltuid_v2=200000042; ltmid_v2=mid; cookie_token_v2=fresh-ct; account_mid_v2=mid; e_nap_token=fresh-nap")

        let rotated = refreshed.merging(cookieHeader: "ltoken_v2=new-ltoken; ltuid_v2=200000042")
        #expect(rotated.headerValue.contains("ltoken_v2=new-ltoken"))
        #expect(rotated.canRedeemCodes)

        let otherAccount = refreshed.merging(cookieHeader: "ltoken_v2=other-ltoken; ltuid_v2=999999999; cookie_token_v2=other-ct")
        #expect(otherAccount == refreshed)
    }

    @Test func redemptionCookiesForAnotherAccountCannotChangeTheSession() throws {
        let session = try #require(HoYoLABCookieJar(cookieHeader: "ltoken_v2=tok; ltuid_v2=200000042"))
        let refresh = "cookie_token_v2=other; account_id_v2=999999999; account_mid_v2=other-mid"
        #expect(session.merging(cookieHeader: refresh) == session)
        let mixed = try #require(HoYoLABCookieJar(cookieHeader: session.headerValue + "; " + refresh))
        #expect(!mixed.canRedeemCodes)
    }

    @Test func neverPrintsCookieValues() throws {
        let jar = try #require(HoYoLABCookieJar(cookieHeader: Self.pasted))
        let printed = [String(describing: jar), String(reflecting: jar), "\(jar)", dumped(jar)]
        for text in printed {
            #expect(!text.contains("fixture-"))
            #expect(!text.contains(jar.accountID.rawValue))
        }
        #expect(String(describing: jar) == "HoYoLABCookieJar(6 cookies, redacted)")
    }

    @Test func cannotBeEncodedIntoABackup() throws {
        let jar = try #require(HoYoLABCookieJar(cookieHeader: Self.pasted))
        #expect((jar as Any) as? any Encodable == nil)
        #expect((HoYoLABAccountID(rawValue: "200000042") as Any) as? any Encodable != nil)
    }

    private func dumped(_ value: some Any) -> String {
        var text = ""
        dump(value, to: &text)
        return text
    }
}
