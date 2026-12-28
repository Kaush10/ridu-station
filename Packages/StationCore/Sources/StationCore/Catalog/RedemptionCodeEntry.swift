import Foundation

public struct RedemptionCodeEntry: Hashable, Codable, Sendable {
    public let code: String
    public let rewards: [String]
    public let firstSeen: Date
    public let expires: Date?
    public let regions: Set<ServerRegion>
    public let source: URL

    public func isRedeemable(on region: ServerRegion, at now: Date) -> Bool {
        regions.contains(region) && expires.map { now < $0 } ?? true
    }
}

extension RedemptionCodeEntry {
    private enum CodingKeys: String, CodingKey { case code, rewards, firstSeen, expires, regions, source }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let parsed = CodeRedemption.Code(rawValue: try c.decode(String.self, forKey: .code)) else {
            throw DecodingError.dataCorruptedError(forKey: .code, in: c, debugDescription: "Invalid redemption code")
        }
        code = parsed.rawValue
        rewards = try c.decodeIfPresent([String].self, forKey: .rewards) ?? []
        firstSeen = try c.decode(Date.self, forKey: .firstSeen)
        expires = try c.decodeIfPresent(Date.self, forKey: .expires)
        regions = Set(try c.decode([String].self, forKey: .regions).compactMap(ServerRegion.init(rawValue:)))
        source = try c.decode(URL.self, forKey: .source)
    }
}
