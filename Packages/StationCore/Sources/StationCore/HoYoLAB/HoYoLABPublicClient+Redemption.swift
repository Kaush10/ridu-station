import Foundation

extension HoYoLABPublicClient {
    // Code redemption retcodes (genshin.py errors.py).
    static let redemptionAnswers: [Int: CodeRedemption.Answer] = [
        0: .redeemed,
        -2017: .alreadyRedeemed, -2018: .alreadyRedeemed,
        -2001: .expired,
        -2003: .invalid, -2004: .invalid, -2006: .invalid, -2014: .invalid, -1065: .invalid,
        -2011: .ineligible, -2021: .ineligible, -2008: .ineligible, -1073: .ineligible,
    ]
    // Redemption cooldown retcode; HoYoLAB asks for five seconds between codes.
    static let cooldownRetcode = -2016
    public static let redemptionCooldown: TimeInterval = 5
    static let rateLimitBackoff: TimeInterval = 60

    public func redeem(_ code: CodeRedemption.Code, for role: GameRole) async -> CodeRedemption.Answer {
        let sentAt = now()
        let query = [
            URLQueryItem(name: "cdkey", value: code.rawValue),
            URLQueryItem(name: "game_biz", value: HoYoLABEndpoint.gameBiz),
            URLQueryItem(name: "lang", value: "en"),
            URLQueryItem(name: "region", value: role.region.serverID),
            URLQueryItem(name: "t", value: String(Self.clampedEpochMilliseconds(for: sentAt))),
            URLQueryItem(name: "uid", value: role.uid.rawValue),
        ]
        let retcode: Int
        do {
            retcode = try await transport.perform(.redeemCode, query: query).retcode
        } catch {
            return answer(for: error, at: sentAt)
        }
        if let answer = Self.redemptionAnswers[retcode] { return answer }
        if retcode == Self.cooldownRetcode { return .rateLimited(until: sentAt.addingTimeInterval(Self.redemptionCooldown)) }
        return answer(for: HoYoLABError(retcode: retcode), at: sentAt)
    }

    private func answer(for error: HoYoLABError, at sentAt: Date) -> CodeRedemption.Answer {
        switch error {
        case .sessionExpired: .sessionExpired
        case .captchaRequired: .captchaRequired
        case .rateLimited: .rateLimited(until: sentAt.addingTimeInterval(Self.rateLimitBackoff))
        case .chroniclePrivate, .maintenance, .offline, .httpError, .decodeError, .cancelled: .failed(error)
        }
    }

    private static func clampedEpochMilliseconds(for date: Date) -> Int64 {
        let milliseconds = date.timeIntervalSince1970 * 1_000
        guard !milliseconds.isNaN else { return 0 }
        let truncated = milliseconds.rounded(.towardZero)
        if truncated <= Double(Int64.min) { return Int64.min }
        if truncated >= Double(Int64.max) { return Int64.max }
        return Int64(truncated)
    }
}
