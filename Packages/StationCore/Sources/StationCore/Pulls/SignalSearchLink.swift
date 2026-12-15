import Foundation

struct SignalSearchLink: Hashable, Sendable {
    static let endpoint = URL(string: "https://public-operation-nap-sg.hoyoverse.com/common/gacha_record/api/getGachaLog")!
    static let gameBiz = "nap_global"

    let authkey: String
    let authkeyVersion: String
    let signType: String
    let authAppID: String
    let lang: String
    let region: ServerRegion

    init?(pasted text: String) {
        guard let components = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme == "https",
              let host = components.host, host == "hoyoverse.com" || host.hasSuffix(".hoyoverse.com"),
              let items = components.percentEncodedQueryItems
        else { return nil }
        var query: [String: String] = [:]
        for item in items where query[item.name] == nil {
            query[item.name] = item.value?.removingPercentEncoding
        }
        guard let authkey = query["authkey"], Data(base64Encoded: authkey)?.isEmpty == false,
              let authkeyVersion = query["authkey_ver"], !authkeyVersion.isEmpty,
              let signType = query["sign_type"], !signType.isEmpty,
              let region = query["region"].flatMap(ServerRegion.init(rawValue:)),
              query["game_biz"] == Self.gameBiz
        else { return nil }
        self.authkey = authkey
        self.authkeyVersion = authkeyVersion
        self.signType = signType
        authAppID = query["auth_appid"].flatMap { $0.isEmpty ? nil : $0 } ?? "webview_gacha"
        lang = query["lang"].flatMap { $0.isEmpty ? nil : $0 } ?? "en"
        self.region = region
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
