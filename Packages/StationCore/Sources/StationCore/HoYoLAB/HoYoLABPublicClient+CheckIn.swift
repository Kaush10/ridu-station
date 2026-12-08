import Foundation

extension HoYoLABPublicClient {
    // Daily check-in retcode for "already checked in today" (genshin.py AlreadyClaimed).
    static let alreadySignedRetcode = -5003

    static let checkInQuery = [
        URLQueryItem(name: "act_id", value: HoYoLABEndpoint.checkInActID),
        URLQueryItem(name: "lang", value: "en-us"),
    ]

    public func checkIn() async throws(HoYoLABError) -> CheckIn {
        let info = try await transport.perform(.checkInStatus, query: Self.checkInQuery).payload(WireCheckIn.self)
        guard info.totalSignDay >= 0 else { throw .decodeError }
        let rewards: [CheckIn.Reward]
        do throws(HoYoLABError) {
            let home = try await transport.perform(.checkInRewards, query: Self.checkInQuery).payload(WireCheckInHome.self)
            rewards = home.awards.map { CheckIn.Reward(name: $0.name, count: $0.cnt) }
        } catch {
            if error.isGlobalFailure || error == .cancelled { throw error }
            rewards = []
        }
        return CheckIn(signedToday: info.isSign, totalDays: info.totalSignDay, rewards: rewards)
    }

    public func signCheckIn() async throws(HoYoLABError) -> CheckIn.SignOutcome {
        let body = Data(#"{"act_id":"\#(HoYoLABEndpoint.checkInActID)"}"#.utf8)
        let envelope = try await transport.perform(.checkInSign, query: [URLQueryItem(name: "lang", value: "en-us")],
                                                   body: body)
        if envelope.retcode == Self.alreadySignedRetcode { return .alreadySigned }
        let sign = try envelope.payload(WireSign.self)
        if sign.riskCode != 0, sign.isRisk == true || !(sign.gt ?? "").isEmpty {
            throw .captchaRequired(retcode: sign.riskCode)
        }
        return .signed
    }
}

private struct WireCheckIn: Decodable {
    let totalSignDay: Int
    let isSign: Bool
}

private struct WireCheckInHome: Decodable {
    struct Award: Decodable {
        let name: String
        let cnt: Int
    }

    let awards: [Award]
}

private struct WireSign: Decodable {
    let riskCode: Int
    let gt: String?
    let isRisk: Bool?
}
