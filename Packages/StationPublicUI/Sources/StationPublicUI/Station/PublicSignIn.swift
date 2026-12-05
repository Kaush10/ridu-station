import Foundation
import StationCore

/// Every answer carries the attempt it belongs to, so an answer for a page you reloaded or closed never lands.
nonisolated public enum PublicSignIn: Equatable, Sendable {
    public enum Failure: Hashable, Sendable {
        case offline
        /// The page failed for another reason than the network.
        case page
        case noZZZRole
        /// HoYoLAB signed the account in without the ltoken the Battle Chronicle reads.
        case accountOnly
        case roles(HoYoLABError)
        case keychain
    }

    public enum Event: Equatable, Sendable {
        /// You tap Sign in, or reload the page.
        case youOpen(UUID)
        case pageLoaded(UUID)
        case pageFailed(UUID, offline: Bool)
        case cookies(UUID, HoYoLABCookieJar)
        case noSession(UUID)
        case accountOnly(UUID)
        case rolesRead(UUID, [GameRole])
        case rolesFailed(UUID, HoYoLABError)
        case youChoose(GameRole)
        case saved(UUID)
        case saveFailed(UUID)
        case youClose
    }

    case idle
    case loading(UUID)
    case waiting(UUID)
    case notSignedIn(UUID)
    case reading(UUID, HoYoLABCookieJar)
    case choosing(UUID, HoYoLABCookieJar, roles: [GameRole])
    case saving(UUID, HoYoLABCookieJar, roles: [GameRole], chosen: GameRole)
    case signedIn(GameRole)
    case failed(Failure)

    public var attempt: UUID? {
        switch self {
        case .idle, .signedIn, .failed: nil
        case .loading(let id), .waiting(let id), .notSignedIn(let id), .reading(let id, _), .choosing(let id, _, _),
             .saving(let id, _, _, _): id
        }
    }

    /// The sheet holds while a save lands: no close, no reload.
    public var isSaving: Bool {
        if case .saving = self { true } else { false }
    }

    public var canReload: Bool {
        switch self {
        case .idle, .loading, .waiting, .notSignedIn, .failed: true
        case .reading, .choosing, .saving, .signedIn: false
        }
    }

    public var canCheck: Bool {
        switch self {
        case .waiting, .notSignedIn: true
        case .idle, .loading, .reading, .choosing, .saving, .signedIn, .failed: false
        }
    }

    public func on(_ event: Event) -> PublicSignIn {
        switch (self, event) {
        case (.idle, .youOpen(let id)), (.loading, .youOpen(let id)), (.waiting, .youOpen(let id)),
             (.notSignedIn, .youOpen(let id)), (.failed, .youOpen(let id)):
            return .loading(id)
        case (.loading(let id), .pageLoaded(let page)) where id == page:
            return .waiting(id)
        case (.loading(let id), .pageFailed(let page, let offline)) where id == page,
             (.waiting(let id), .pageFailed(let page, let offline)) where id == page,
             (.notSignedIn(let id), .pageFailed(let page, let offline)) where id == page:
            return .failed(offline ? .offline : .page)
        case (.loading(let id), .cookies(let page, let jar)) where id == page,
             (.waiting(let id), .cookies(let page, let jar)) where id == page,
             (.notSignedIn(let id), .cookies(let page, let jar)) where id == page:
            return .reading(id, jar)
        case (.waiting(let id), .noSession(let page)) where id == page:
            return .notSignedIn(id)
        case (.waiting(let id), .accountOnly(let page)) where id == page,
             (.notSignedIn(let id), .accountOnly(let page)) where id == page:
            return .failed(.accountOnly)
        case (.reading(let id, let jar), .rolesRead(let page, let roles)) where id == page:
            switch roles.count {
            case 0: return .failed(.noZZZRole)
            case 1: return .saving(id, jar, roles: roles, chosen: roles[0])
            default: return .choosing(id, jar, roles: roles)
            }
        case (.reading(let id, _), .rolesFailed(let page, let error)) where id == page:
            return .failed(.roles(error))
        case (.choosing(let id, let jar, let roles), .youChoose(let role)) where roles.contains(role):
            return .saving(id, jar, roles: roles, chosen: role)
        case (.saving(let id, _, _, let chosen), .saved(let page)) where id == page:
            return .signedIn(chosen)
        case (.saving(let id, _, _, _), .saveFailed(let page)) where id == page:
            return .failed(.keychain)
        case (.saving, .youClose), (.idle, .youClose):
            return self
        case (_, .youClose):
            return .idle
        default:
            return self
        }
    }
}

/// An answer for a UID you have since edited away never lands.
nonisolated public enum PublicUIDLookup: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case youEdit
        case youLookUp(GameUID)
        case answered(GameUID, Result<EnkaShowcase, EnkaError>)
        case added(GameRole)
    }

    case editing
    case looking(GameUID)
    case found(EnkaShowcase)
    case failed(GameUID, EnkaError)
    case added(GameRole)

    /// A UID the game could have issued: 8 to 11 digits whose prefix names a server.
    public static func uid(from text: String) -> GameUID? {
        let digits = text.filter { !$0.isWhitespace }
        guard let uid = GameUID(rawValue: digits), uid.region != nil else { return nil }
        return uid
    }

    public func on(_ event: Event) -> PublicUIDLookup {
        switch (self, event) {
        case (.added, _):
            return self
        case (_, .youEdit):
            return .editing
        case (.editing, .youLookUp(let uid)):
            return .looking(uid)
        case (.looking(let asked), .answered(let uid, let result)) where asked == uid:
            switch result {
            case .success(let showcase): return .found(showcase)
            case .failure(let error): return .failed(uid, error)
            }
        case (.found(let showcase), .added(let role)) where showcase.player.uid == role.uid:
            return .added(role)
        default:
            return self
        }
    }
}

extension EnkaShowcase {
    var role: GameRole? {
        player.uid.region.map { GameRole(uid: player.uid, region: $0, nickname: player.nickname, level: player.interKnotLevel) }
    }
}
