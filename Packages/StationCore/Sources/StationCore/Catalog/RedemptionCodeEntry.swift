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
