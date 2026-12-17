import Foundation

enum HoYoLABEndpoint {
    static let checkInActID = "e202406031448091"
    static let gameBiz = "nap_global"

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
            case .read(let endpoint): endpoint.url.host()?.lowercased()
            case .action(let endpoint): endpoint.url.host()?.lowercased()
            }
        }
    }

    enum Read: String, Sendable {
        case gameRoles, note, index, agents, bangboos, agentDetail, shiyu, assault

        var url: URL {
            switch self {
            case .gameRoles:
                URL(string: "https://api-account-os.hoyolab.com/binding/api/getUserGameRolesByCookie?game_biz=nap_global")!
            case .note: Self.record.appending(path: "note")
            case .index: Self.record.appending(path: "index")
            case .agents: Self.record.appending(path: "avatar/basic")
            case .bangboos: Self.record.appending(path: "buddy/info")
            case .agentDetail: Self.record.appending(path: "avatar/info")
            case .shiyu: Self.record.appending(path: "hadal_info_v2")
            case .assault: Self.record.appending(path: "hadal_mem_detail_v2")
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

        private static let record = URL(string: "https://sg-act-public-api.hoyolab.com/event/game_record_zzz/api/zzz")!
    }

    enum Action: String, Sendable {
        case checkInStatus, checkInRewards, checkInHistory, checkInSign, redeemCode, ledgerMonth, ledgerDetail

        var url: URL {
            switch self {
            case .checkInStatus: Self.checkIn.appending(path: "info")
            case .checkInRewards: Self.checkIn.appending(path: "home")
            case .checkInHistory: Self.checkIn.appending(path: "award")
            case .checkInSign: Self.checkIn.appending(path: "sign")
            case .redeemCode:
                URL(string: "https://public-operation-nap.hoyoverse.com/common/apicdkey/api/webExchangeCdkeyHyl")!
            case .ledgerMonth: Self.ledger.appending(path: "month_info")
            case .ledgerDetail: Self.ledger.appending(path: "month_detail")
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

        private static let checkIn = URL(string: "https://sg-public-api.hoyolab.com/event/luna/zzz/os")!
        private static let ledger = URL(string: "https://sg-public-api.hoyolab.com/event/nap_ledger")!
    }
}
