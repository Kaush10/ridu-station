import Foundation
import Synchronization

/// What the app's root shows: nothing yet, the welcome, or the station.
nonisolated public enum PublicWelcomeState: Hashable, Sendable {
    /// The archive on this phone is still opening. `PublicStation.start()` opens it, so run that in every state.
    case loading
    case welcome
    case admitted
}

/// The answer this install keeps between launches. It says nothing about who signed in; nil means never asked.
nonisolated public enum PublicWelcomeDecision: String, Hashable, Sendable {
    /// The last HoYoLAB account signed out.
    case welcome
    /// You came in: as a guest, by UID, or with HoYoLAB.
    case admitted
}

/// Where the decision is kept. Only `PublicStation` reads and writes it.
nonisolated public struct PublicWelcomeStore: Sendable {
    static let key = "StationPublic.welcome"

    let load: @Sendable () -> PublicWelcomeDecision?
    let save: @Sendable (PublicWelcomeDecision) -> Void

    public static func defaults(_ defaults: @escaping @Sendable () -> UserDefaults) -> PublicWelcomeStore {
        PublicWelcomeStore(load: { defaults().string(forKey: key).flatMap(PublicWelcomeDecision.init(rawValue:)) },
                           save: { defaults().set($0.rawValue, forKey: key) })
    }

    /// Stations made from the same services share it, so a second one stands for the next launch.
    public static func inMemory(_ decision: PublicWelcomeDecision? = nil) -> PublicWelcomeStore {
        let saved = Mutex(decision)
        return PublicWelcomeStore(load: { saved.withLock { $0 } }, save: { next in saved.withLock { $0 = next } })
    }
}
