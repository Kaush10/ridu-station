import Foundation

public struct PublicProfile: Hashable, Codable, Sendable {
    public let role: GameRole
    public let linkedAccount: HoYoLABAccountID?

    public init(role: GameRole, linkedAccount: HoYoLABAccountID?) {
        self.role = role
        self.linkedAccount = linkedAccount
    }

    public var uid: GameUID { role.uid }
    public var clock: GameClock { role.region.clock }
}

public struct PublicProfiles: Hashable, Sendable {
    private var byUID: [GameUID: PublicProfile]
    public private(set) var selectedUID: GameUID?

    public init() {
        byUID = [:]
        selectedUID = nil
    }

    public var all: [PublicProfile] { byUID.values.sorted { $0.uid.rawValue < $1.uid.rawValue } }

    public var selected: PublicProfile? { selectedUID.flatMap { byUID[$0] } }

    public subscript(uid: GameUID) -> PublicProfile? { byUID[uid] }

    public mutating func upsert(_ role: GameRole, linkedAccount: HoYoLABAccountID?) {
        byUID[role.uid] = PublicProfile(role: role, linkedAccount: linkedAccount)
        if selectedUID == nil { selectedUID = role.uid }
    }

    public mutating func select(_ uid: GameUID) throws(PublicArchiveError) {
        guard byUID[uid] != nil else { throw .unknownProfile(uid) }
        selectedUID = uid
    }

    mutating func link(_ roles: [GameRole], to account: HoYoLABAccountID, selecting uid: GameUID)
        throws(PublicArchiveError) {
        guard roles.contains(where: { $0.uid == uid }) else { throw .unknownProfile(uid) }
        for role in roles {
            if let linked = self[role.uid]?.linkedAccount, linked != account {
                throw .profileLinkedToAnotherAccount(role.uid)
            }
        }
        for role in roles { upsert(role, linkedAccount: account) }
        try select(uid)
    }

    mutating func unlink(_ account: HoYoLABAccountID) {
        for profile in byUID.values where profile.linkedAccount == account {
            upsert(profile.role, linkedAccount: nil)
        }
    }

    func merging(_ other: PublicProfiles) -> PublicProfiles {
        var merged = self
        merged.byUID.merge(other.byUID) { local, _ in local }
        merged.selectedUID = selectedUID ?? other.selectedUID
        return merged
    }
}

extension PublicProfiles: Codable {
    private enum CodingKeys: String, CodingKey { case byUID, selectedUID }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        byUID = try c.decode([GameUID: PublicProfile].self, forKey: .byUID)
        selectedUID = try c.decodeIfPresent(GameUID.self, forKey: .selectedUID)
            ?? byUID.keys.min { $0.rawValue < $1.rawValue }
        guard byUID.allSatisfy({ $0.key == $0.value.uid }), selectedUID.map({ byUID[$0] != nil }) ?? true else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "Profiles disagree with their keys"))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(byUID, forKey: .byUID)
        try c.encodeIfPresent(selectedUID, forKey: .selectedUID)
    }
}
