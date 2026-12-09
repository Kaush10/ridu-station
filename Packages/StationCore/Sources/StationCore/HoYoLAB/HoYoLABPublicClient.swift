import Foundation

public struct HoYoLABPublicClient: Sendable {
    let transport: HoYoLABTransport
    let now: @Sendable () -> Date
    let buildRequestPause: Duration

    public init(session: URLSession, jar: HoYoLABCookieJar, now: @escaping @Sendable () -> Date = { Date() },
                dynamicSecret: HoYoLABDynamicSecret? = nil,
                buildRequestPause: Duration = .milliseconds(200)) {
        transport = HoYoLABTransport(session: session, jar: jar,
                                     dynamicSecret: dynamicSecret ?? HoYoLABDynamicSecret(now: now))
        self.now = now
        self.buildRequestPause = buildRequestPause
    }

    public func gameRoles() async throws(HoYoLABError) -> [GameRole] {
        try await transport.readRoles().payload(WireRoles.self).list.compactMap { wire in
            guard wire.gameBiz == HoYoLABEndpoint.gameBiz,
                  let uid = GameUID(rawValue: wire.gameUid),
                  let region = uid.region, region.serverID == wire.region
            else { return nil }
            return GameRole(uid: uid, region: region, nickname: wire.nickname, level: wire.level)
        }
    }
}

private struct WireRoles: Decodable {
    struct Role: Decodable {
        let gameBiz: String
        let region: String
        let gameUid: String
        let nickname: String
        let level: Int
    }

    let list: [Role]
}
