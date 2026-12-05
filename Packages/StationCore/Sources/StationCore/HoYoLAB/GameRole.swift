import Foundation

public struct GameRole: Hashable, Codable, Sendable {
    public let uid: GameUID
    public let region: ServerRegion
    public let nickname: String
    public let level: Int

    public init(uid: GameUID, region: ServerRegion, nickname: String, level: Int) {
        self.uid = uid
        self.region = region
        self.nickname = nickname
        self.level = level
    }
}
