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
        case archive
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
        case youCancelChoosing
        case saved(UUID)
        case saveFailed(UUID, Failure)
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
        case (.choosing(let id, _, _), .youCancelChoosing):
            return .waiting(id)
        case (.saving(let id, _, _, let chosen), .saved(let page)) where id == page:
            return .signedIn(chosen)
        case (.saving(let id, _, _, _), .saveFailed(let page, let failure)) where id == page:
            return .failed(failure)
        case (.saving, .youClose), (.idle, .youClose):
            return self
        case (_, .youClose):
            return .idle
        default:
            return self
        }
    }
}

/// Defers committing a sign-in jar until `cookie_token_v2` arrives, navigation reaches `act.hoyolab.com` + debounce,
/// or the player taps "I'm signed in".
nonisolated public struct PublicSignInCookieGate: Equatable, Sendable {
    public enum Decision: Equatable, Sendable {
        case wait
        case scheduleDebounce(UUID)
        case commit(UUID, HoYoLABCookieJar)
    }

    public private(set) var attempt: UUID?
    public private(set) var pending: HoYoLABCookieJar?
    public private(set) var reachedChronicle = false
    private var debounceScheduled = false

    public init() {}

    public static func isChronicleHost(_ url: URL?) -> Bool {
        guard let host = url?.host()?.lowercased() else { return false }
        return host == "act.hoyolab.com" || host.hasSuffix(".act.hoyolab.com")
    }

    public mutating func reset(attempt: UUID?) {
        self.attempt = attempt
        pending = nil
        reachedChronicle = false
        debounceScheduled = false
    }

    public mutating func receive(_ jar: HoYoLABCookieJar, attempt: UUID, pageURL: URL?) -> Decision {
        guard self.attempt == attempt else { return .wait }
        let combined = merge(jar)
        if combined.canRedeemCodes {
            clearPending()
            return .commit(attempt, combined)
        }
        pending = combined
        if Self.isChronicleHost(pageURL) {
            reachedChronicle = true
        }
        if (reachedChronicle || pageURL == nil) && !debounceScheduled {
            debounceScheduled = true
            return .scheduleDebounce(attempt)
        }
        return .wait
    }

    public mutating func navigated(to url: URL?, attempt: UUID) -> Decision {
        guard self.attempt == attempt else { return .wait }
        if Self.isChronicleHost(url) {
            reachedChronicle = true
            if pending != nil && !debounceScheduled {
                debounceScheduled = true
                return .scheduleDebounce(attempt)
            }
        }
        return .wait
    }

    public mutating func debounceFired(attempt: UUID) -> Decision {
        guard self.attempt == attempt, let jar = pending else { return .wait }
        clearPending()
        return .commit(attempt, jar)
    }

    public mutating func manualCheck(_ jar: HoYoLABCookieJar, attempt: UUID) -> Decision {
        guard self.attempt == attempt else { return .wait }
        let combined = merge(jar)
        clearPending()
        return .commit(attempt, combined)
    }

    private func merge(_ incoming: HoYoLABCookieJar) -> HoYoLABCookieJar {
        guard let existing = pending, existing.accountID == incoming.accountID else { return incoming }
        return existing.merging(cookieHeader: incoming.headerValue)
    }

    private mutating func clearPending() {
        pending = nil
        debounceScheduled = false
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

    /// A global ZZZ UID: 10 digits whose prefix names America, Asia, Europe, or TW/HK/MO.
    public static func uid(from text: String) -> GameUID? {
        try? GameUID.validateGlobal(text).get()
    }

    /// Explains why a UID is unsupported when the player entered a CN 8-digit UID or non-global prefix.
    public static func errorMessage(for text: String) -> String? {
        let digits = text.filter { !$0.isWhitespace }
        guard !digits.isEmpty else { return nil }
        if case .failure(.unsupportedServer) = GameUID.validateGlobal(digits) {
            return GameUID.globalServerErrorMessage
        }
        return nil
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
