import Foundation

struct SignalSearchLink: Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    static let endpoint = URL(string: "https://public-operation-nap-sg.hoyoverse.com/common/gacha_record/api/getGachaLog")!
    static let gameBiz = "nap_global"
    static let maximumPastedBytes = 16_384
    static let maximumAuthkeyBytes = 4096

    let authkey: String
    let authkeyVersion: String
    let signType: String
    let authAppID: String
    let lang: String
    let region: ServerRegion

    var description: String {
        "SignalSearchLink(region: \(region.rawValue), lang: \(lang), authAppID: \(authAppID), authkey: <redacted>)"
    }

    var debugDescription: String { description }

    init?(pasted text: String) {
        guard text.utf8.count <= Self.maximumPastedBytes else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              components.user == nil, components.password == nil,
              components.port == nil || components.port == 443,
              let host = components.host?.lowercased(), Self.isAllowedHost(host),
              let items = components.percentEncodedQueryItems
        else { return nil }
        var query: [String: String] = [:]
        for item in items where query[item.name] == nil {
            query[item.name] = item.value?.removingPercentEncoding
        }
        guard let authkey = query["authkey"], Self.isValidAuthkey(authkey),
              let authkeyVersion = query["authkey_ver"], Self.isValidToken(authkeyVersion),
              let signType = query["sign_type"], Self.isValidToken(signType),
              let region = query["region"].flatMap(ServerRegion.init(rawValue:)),
              query["game_biz"] == Self.gameBiz
        else { return nil }
        let authAppID = query["auth_appid"].flatMap { $0.isEmpty ? nil : $0 } ?? "webview_gacha"
        let lang = query["lang"].flatMap { $0.isEmpty ? nil : $0 } ?? "en"
        guard Self.isValidToken(authAppID), Self.isValidToken(lang) else { return nil }
        self.authkey = authkey
        self.authkeyVersion = authkeyVersion
        self.signType = signType
        self.authAppID = authAppID
        self.lang = lang
        self.region = region
    }

    static func redactAuthkey(in text: String) -> String {
        text.replacingOccurrences(
            of: #"(?i)(authkey=)[^&#\s]+"#,
            with: "$1<redacted>",
            options: .regularExpression
        )
    }

    private static func isAllowedHost(_ host: String) -> Bool {
        if host == "hoyoverse.com" { return true }
        guard host.hasSuffix(".hoyoverse.com") else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 3 else { return false }
        return labels.allSatisfy { label in
            !label.isEmpty && !label.hasPrefix("-") && !label.hasSuffix("-") && label.utf8.allSatisfy { byte in
                (byte >= 0x61 && byte <= 0x7A) || (byte >= 0x30 && byte <= 0x39) || byte == 0x2D
            }
        }
    }

    private static func isValidAuthkey(_ value: String) -> Bool {
        let count = value.utf8.count
        guard count > 0, count <= maximumAuthkeyBytes else { return false }
        guard value.utf8.allSatisfy({ $0 > 0x20 && $0 < 0x7F }) else { return false }
        guard let decoded = Data(base64Encoded: value), !decoded.isEmpty else { return false }
        return true
    }

    private static func isValidToken(_ value: String) -> Bool {
        let count = value.utf8.count
        guard count > 0, count <= 64 else { return false }
        return value.utf8.allSatisfy { byte in
            byte > 0x20 && byte < 0x7F && byte != 0x26 && byte != 0x23 && byte != 0x3F && byte != 0x3D
        }
    }

    func request(channel: SignalChannel, page: Int, size: Int, endID: PullID?) -> URLRequest {
        let gachaType = String(channel.baseGachaType)
        let pairs = [
            ("authkey_ver", authkeyVersion), ("sign_type", signType), ("auth_appid", authAppID), ("authkey", authkey),
            ("lang", lang), ("region", region.serverID), ("game_biz", Self.gameBiz), ("gacha_type", gachaType),
            ("real_gacha_type", gachaType), ("page", String(page)), ("size", String(size)),
            ("end_id", endID?.description ?? "0"),
        ]
        var components = URLComponents(url: Self.endpoint, resolvingAgainstBaseURL: false)!
        components.percentEncodedQuery = pairs.map { "\($0)=\(Self.encode($1))" }.joined(separator: "&")
        var request = URLRequest(url: components.url!, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        return request
    }

    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
    }
}
