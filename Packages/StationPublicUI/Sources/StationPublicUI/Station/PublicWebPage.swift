import Foundation
import StationCore

/// A page the sign-in sheet shows in a web view on a non-persistent data store: HoYoLAB's own login, or the battle
/// chronicle for a verification puzzle. Fixtures swap in inline pages, so no fixture ever loads HoYoLAB.
nonisolated public struct PublicWebPage: Hashable, Sendable {
    public enum Source: Hashable, Sendable {
        case remote(URL)
        case inline(html: String, baseURL: URL)
    }

    public struct Cookie: Hashable, Sendable {
        public let name: String
        public let value: String
        public let domain: String
    }

    public let source: Source
    /// Cookies are read only from these domains and their subdomains.
    public let cookieDomains: [String]
    /// Set in the data store before the page loads: the session, for a verification puzzle.
    public let cookies: [Cookie]

    public init(source: Source, cookieDomains: [String], cookies: [Cookie] = []) {
        self.source = source
        self.cookieDomains = cookieDomains
        self.cookies = cookies
    }

    public var host: String {
        switch source {
        case .remote(let url): url.host() ?? ""
        case .inline(_, let baseURL): baseURL.host() ?? ""
        }
    }

    static func isGoogleSignIn(_ url: URL?) -> Bool {
        url?.host()?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) == "accounts.google.com"
    }

    /// Verification merges into the jar that seeded the page. Omit unchanged seeds so they can't overwrite a refresh.
    public func cookieHeader(from webCookies: [HTTPCookie]) -> String {
        webCookies.filter { cookie in
            let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
            return cookieDomains.contains { domain == $0 || domain.hasSuffix("." + $0) }
                && !cookies.contains { $0.name == cookie.name && $0.value == cookie.value }
        }
        .map { "\($0.name)=\($0.value)" }
        .joined(separator: "; ")
    }
}

nonisolated public struct PublicWebPages: Sendable {
    public let signIn: PublicWebPage
    public let verify: @Sendable (HoYoLABCookieJar) -> PublicWebPage

    public init(signIn: PublicWebPage, verify: @escaping @Sendable (HoYoLABCookieJar) -> PublicWebPage) {
        self.signIn = signIn
        self.verify = verify
    }

    static let hoyolabDomains = ["hoyolab.com", "hoyoverse.com"]

    public static let battleChronicleURL = URL(string: "https://act.hoyolab.com/app/zzz-game-record/index.html")!

    /// HoYoLAB's login with the Battle Chronicle's token type 6, which issues `ltoken_v2` beside `cookie_token_v2`.
    /// The Account Center at `account.hoyolab.com/#/login` asks for type 4 and never issues an ltoken.
    static let signInURL = URL(string: "https://account.hoyolab.com/login-platform/index.html?token_type=6"
        + "&client_type=4&app_id=c9oqaq3s3gu8&game_biz=nap_global&lang=en-us&theme=dark-nap&ux_mode=redirect"
        + "&redirect_url=https%3A%2F%2Fact.hoyolab.com%2Fapp%2Fzzz-game-record%2Fm.html#/password-login")!

    public static let hoyolab = PublicWebPages(
        signIn: PublicWebPage(source: .remote(signInURL), cookieDomains: hoyolabDomains),
        verify: { jar in
            PublicWebPage(source: .remote(battleChronicleURL),
                          cookieDomains: hoyolabDomains, cookies: jar.cookies(domain: ".hoyolab.com"))
        })
}

extension HoYoLABCookieJar {
    nonisolated func cookies(domain: String) -> [PublicWebPage.Cookie] {
        headerValue.split(separator: ";").compactMap { pair in
            let parts = pair.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            return parts.count == 2 ? PublicWebPage.Cookie(name: parts[0], value: parts[1], domain: domain) : nil
        }
    }
}
