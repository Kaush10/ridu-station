import StationCore

nonisolated public enum PublicAccount: Hashable, Sendable {
    case none
    case uidOnly(GameRole)
    case hoyolab(GameRole, HoYoLABAccountID)

    public var role: GameRole? {
        switch self {
        case .none: nil
        case .uidOnly(let role), .hoyolab(let role, _): role
        }
    }

    public var isLinked: Bool { hoYoLABID != nil }

    var hoYoLABID: HoYoLABAccountID? {
        guard case .hoyolab(_, let id) = self else { return nil }
        return id
    }

    init(profile: PublicProfile?, hasCookies: Bool) {
        switch profile {
        case nil: self = .none
        case let profile? where hasCookies: self = profile.linkedAccount.map { .hoyolab(profile.role, $0) } ?? .uidOnly(profile.role)
        case let profile?: self = .uidOnly(profile.role)
        }
    }
}
