import Foundation

enum HoYoLABEndpoint {
    static let checkInActID = "e202406031448091"
    static let gameBiz = "nap_global"

    fileprivate static func httpsURL(host: String, path: String, queryItems: [URLQueryItem]? = nil) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        components.queryItems = queryItems
        guard let url = components.url else {
            preconditionFailure("Invalid static HoYoLAB endpoint URL: \(host)\(path)")
        }
        return url
    }

    enum Operation: Sendable {
        case read(Read)
        case action(Action)

        var label: String {
            switch self {
            case .read(let endpoint): endpoint.rawValue
            case .action(let endpoint): endpoint.rawValue
            }
        }

        var isIdempotentRead: Bool {
            switch self {
            case .read: true
            case .action(let endpoint): endpoint.isIdempotentRead
            }
        }

        var host: String? {
            switch self {
            case .read(let endpoint): endpoint.host
            case .action(let endpoint): endpoint.host
            }
        }
    }

    enum Read: String, Sendable {
        case gameRoles, note, index, agents, bangboos, agentDetail, shiyu, assault

        var url: URL {
            switch self {
            case .gameRoles: Self.gameRolesURL
            case .note: Self.noteURL
            case .index: Self.indexURL
            case .agents: Self.agentsURL
            case .bangboos: Self.bangboosURL
            case .agentDetail: Self.agentDetailURL
            case .shiyu: Self.shiyuURL
            case .assault: Self.assaultURL
            }
        }

        var host: String {
            switch self {
            case .gameRoles: "api-account-os.hoyolab.com"
            case .note, .index, .agents, .bangboos, .agentDetail, .shiyu, .assault: "sg-act-public-api.hoyolab.com"
            }
        }

        func url(for role: GameRole, extra: [URLQueryItem] = []) -> URL {
            if self == .gameRoles {
                return extra.isEmpty ? Self.gameRolesURL : Self.gameRolesURL.appending(queryItems: extra)
            }
            let uid = role.uid.rawValue
            let server = role.region.serverID
            if extra.isEmpty, Self.isSafeQueryToken(uid), Self.isSafeQueryToken(server) {
                let queryPrefix = self == .assault ? "?uid=" : "?role_id="
                let regionParam = self == .assault ? "&region=" : "&server="
                if let direct = URL(string: urlStringPrefix + queryPrefix + uid + regionParam + server) {
                    return direct
                }
            }
            return url.appending(queryItems: query(for: role) + extra)
        }

        func agentDetailURL(for role: GameRole, agents: [AgentID]) -> URL {
            let uid = role.uid.rawValue
            let server = role.region.serverID
            if Self.isSafeQueryToken(uid), Self.isSafeQueryToken(server) {
                var raw = Self.agentDetailPrefix + "?role_id=" + uid + "&server=" + server
                raw.reserveCapacity(raw.utf8.count + agents.count * 20)
                for id in agents {
                    raw.append("&id_list%5B%5D=")
                    raw.append(String(id.rawValue))
                }
                if let direct = URL(string: raw) { return direct }
            }
            let extra = agents.map { URLQueryItem(name: "id_list[]", value: String($0.rawValue)) }
            return Self.agentDetailURL.appending(queryItems: query(for: role) + extra)
        }

        private var urlStringPrefix: String {
            switch self {
            case .gameRoles: Self.gameRolesURL.absoluteString
            case .note: Self.notePrefix
            case .index: Self.indexPrefix
            case .agents: Self.agentsPrefix
            case .bangboos: Self.bangboosPrefix
            case .agentDetail: Self.agentDetailPrefix
            case .shiyu: Self.shiyuPrefix
            case .assault: Self.assaultPrefix
            }
        }

        @inline(__always)
        private static func isSafeQueryToken(_ text: String) -> Bool {
            !text.isEmpty && text.utf8.allSatisfy { b in
                (b >= 0x30 && b <= 0x39) || (b >= 0x61 && b <= 0x7A)
                    || (b >= 0x41 && b <= 0x5A) || b == 0x5F || b == 0x2D
            }
        }

        func query(for role: GameRole) -> [URLQueryItem] {
            switch self {
            case .gameRoles:
                []
            case .assault:
                [URLQueryItem(name: "uid", value: role.uid.rawValue), URLQueryItem(name: "region", value: role.region.serverID)]
            case .note, .index, .agents, .bangboos, .agentDetail, .shiyu:
                [URLQueryItem(name: "role_id", value: role.uid.rawValue),
                 URLQueryItem(name: "server", value: role.region.serverID)]
            }
        }

        private static let gameRolesURL = HoYoLABEndpoint.httpsURL(
            host: "api-account-os.hoyolab.com",
            path: "/binding/api/getUserGameRolesByCookie",
            queryItems: [URLQueryItem(name: "game_biz", value: HoYoLABEndpoint.gameBiz)]
        )
        private static let record = HoYoLABEndpoint.httpsURL(
            host: "sg-act-public-api.hoyolab.com",
            path: "/event/game_record_zzz/api/zzz"
        )
        private static let noteURL = record.appending(path: "note")
        private static let indexURL = record.appending(path: "index")
        private static let agentsURL = record.appending(path: "avatar/basic")
        private static let bangboosURL = record.appending(path: "buddy/info")
        private static let agentDetailURL = record.appending(path: "avatar/info")
        private static let shiyuURL = record.appending(path: "hadal_info_v2")
        private static let assaultURL = record.appending(path: "hadal_mem_detail_v2")
        private static let notePrefix = noteURL.absoluteString
        private static let indexPrefix = indexURL.absoluteString
        private static let agentsPrefix = agentsURL.absoluteString
        private static let bangboosPrefix = bangboosURL.absoluteString
        private static let agentDetailPrefix = agentDetailURL.absoluteString
        private static let shiyuPrefix = shiyuURL.absoluteString
        private static let assaultPrefix = assaultURL.absoluteString
    }

    enum Action: String, Sendable {
        case checkInStatus, checkInRewards, checkInHistory, checkInSign, redeemCode, ledgerMonth, ledgerDetail

        var url: URL {
            switch self {
            case .checkInStatus: Self.checkInStatusURL
            case .checkInRewards: Self.checkInRewardsURL
            case .checkInHistory: Self.checkInHistoryURL
            case .checkInSign: Self.checkInSignURL
            case .redeemCode: Self.redeemCodeURL
            case .ledgerMonth: Self.ledgerMonthURL
            case .ledgerDetail: Self.ledgerDetailURL
            }
        }

        var host: String {
            switch self {
            case .redeemCode: "public-operation-nap.hoyoverse.com"
            case .checkInStatus, .checkInRewards, .checkInHistory, .checkInSign, .ledgerMonth, .ledgerDetail:
                "sg-public-api.hoyolab.com"
            }
        }

        var headers: [String: String] {
            switch self {
            case .checkInStatus, .checkInRewards, .checkInHistory, .checkInSign: ["x-rpc-signgame": "zzz"]
            case .redeemCode, .ledgerMonth, .ledgerDetail: [:]
            }
        }

        var isIdempotentRead: Bool {
            switch self {
            case .checkInStatus, .checkInRewards, .checkInHistory, .ledgerMonth, .ledgerDetail: true
            case .checkInSign, .redeemCode: false
            }
        }

        private static let redeemCodeURL = HoYoLABEndpoint.httpsURL(
            host: "public-operation-nap.hoyoverse.com",
            path: "/common/apicdkey/api/webExchangeCdkeyHyl"
        )
        private static let checkIn = HoYoLABEndpoint.httpsURL(
            host: "sg-public-api.hoyolab.com",
            path: "/event/luna/zzz/os"
        )
        private static let ledger = HoYoLABEndpoint.httpsURL(
            host: "sg-public-api.hoyolab.com",
            path: "/event/nap_ledger"
        )
        private static let checkInStatusURL = checkIn.appending(path: "info")
        private static let checkInRewardsURL = checkIn.appending(path: "home")
        private static let checkInHistoryURL = checkIn.appending(path: "award")
        private static let checkInSignURL = checkIn.appending(path: "sign")
        private static let ledgerMonthURL = ledger.appending(path: "month_info")
        private static let ledgerDetailURL = ledger.appending(path: "month_detail")
    }
}
