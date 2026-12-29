import CryptoKit
import Foundation

public struct HoYoLABAccountID: RawRepresentable, Hashable, Codable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init?(rawValue: String) {
        guard !rawValue.isEmpty, rawValue.count <= 20, rawValue.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return nil
        }
        self.rawValue = rawValue
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let id = HoYoLABAccountID(rawValue: raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not an account id"))
        }
        self = id
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public var description: String { rawValue }
}

public struct HoYoLABCookieJar: Equatable, Sendable {
    static let allowlist = [
        "ltoken_v2", "ltuid_v2", "ltmid_v2", "cookie_token_v2", "account_id_v2", "account_mid_v2", "e_nap_token",
        "ltoken", "ltuid", "cookie_token", "account_id",
    ]

    public let accountID: HoYoLABAccountID
    private let cookies: [String: String]
    public let headerValue: String
    /// One-way digest of the session cookie values used to scope auth cooldowns without exposing raw tokens.
    let sessionFingerprint: String

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.accountID == rhs.accountID && lhs.cookies == rhs.cookies
    }

    public init?(cookieHeader: String) {
        var kept = Self.allowlisted(cookieHeader)
        let loginUID: String? = if kept["ltoken_v2"] != nil, let uid = kept["ltuid_v2"] {
            uid
        } else if kept["ltoken"] != nil, let uid = kept["ltuid"] {
            uid
        } else {
            nil
        }
        guard let loginUID, let accountID = HoYoLABAccountID(rawValue: loginUID) else { return nil }
        for suffix in ["_v2", ""] {
            if let uid = kept["ltuid\(suffix)"], uid != loginUID {
                kept["ltuid\(suffix)"] = nil
                kept["ltmid\(suffix)"] = nil
                kept["ltoken\(suffix)"] = nil
            }
            if let redeemUID = kept["account_id\(suffix)"], redeemUID != loginUID {
                kept["account_id\(suffix)"] = nil
                kept["account_mid\(suffix)"] = nil
                kept["cookie_token\(suffix)"] = nil
            }
        }
        self.init(accountID: accountID, cookies: kept)
    }

    /// The Account Center's session: a cookie_token without the ltoken pair the game record APIs read.
    public static func isAccountOnly(cookieHeader: String) -> Bool {
        let kept = allowlisted(cookieHeader)
        return HoYoLABCookieJar(cookieHeader: cookieHeader) == nil
            && (kept["cookie_token_v2"] != nil || kept["cookie_token"] != nil)
    }

    private static func allowlisted(_ cookieHeader: String) -> [String: String] {
        var text = cookieHeader.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("cookie:") { text.removeFirst("cookie:".count) }
        var kept: [String: String] = [:]
        for pair in text.split(separator: ";") {
            let parts = pair.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[1].isEmpty, allowlist.contains(parts[0]), kept[parts[0]] == nil,
                  parts[1].utf8.allSatisfy({ $0 >= 0x20 && $0 != 0x7F }) else {
                continue
            }
            kept[parts[0]] = parts[1]
        }
        return kept
    }

    public var canRedeemCodes: Bool {
        let v2 = cookies["cookie_token_v2"] != nil && (cookies["account_mid_v2"] != nil || cookies["account_id_v2"] != nil)
        let v1 = cookies["cookie_token"] != nil && cookies["account_id"] != nil
        return v2 || v1
    }

    public func merging(cookieHeader: String) -> HoYoLABCookieJar {
        let incoming = Self.allowlisted(cookieHeader)
        guard !incoming.isEmpty else { return self }
        let identifiers = ["ltuid_v2", "ltuid", "account_id_v2", "account_id"]
        guard identifiers.compactMap({ incoming[$0] }).allSatisfy({ $0 == accountID.rawValue }) else { return self }
        var merged = cookies
        for (name, value) in incoming {
            merged[name] = value
        }
        return HoYoLABCookieJar(accountID: accountID, cookies: merged)
    }

    private init(accountID: HoYoLABAccountID, cookies: [String: String]) {
        self.accountID = accountID
        self.cookies = cookies
        let header = Self.allowlist.compactMap { name in cookies[name].map { "\(name)=\($0)" } }.joined(separator: "; ")
        self.headerValue = header
        self.sessionFingerprint = Self.hexDigest(SHA256.hash(data: Data(header.utf8)))
    }

    init?(storedForm: Data) {
        self.init(cookieHeader: String(decoding: storedForm, as: UTF8.self))
    }

    var storedForm: Data { Data(headerValue.utf8) }

    static func hexDigest(_ digest: SHA256.Digest) -> String {
        String(unsafeUninitializedCapacity: 64) { buffer in
            let digits: StaticString = "0123456789abcdef"
            let table = digits.utf8Start
            var i = 0
            for byte in digest {
                buffer[i] = table[Int(byte >> 4)]
                buffer[i &+ 1] = table[Int(byte & 0x0F)]
                i &+= 2
            }
            return 64
        }
    }
}

extension HoYoLABCookieJar: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "HoYoLABCookieJar(\(cookies.count) cookies, redacted)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror {
        Mirror(self, children: ["cookieCount": cookies.count], displayStyle: .struct)
    }
}
