import Foundation
import Observation
import StationDesignKit

/// Which face the Today deck shows. A tap or tug on the deck's tab is the proxy's choice, kept across tab visits and
/// launches. A link can show a face for one visit without changing that choice.
///
/// This never looks at the pass: without one the deck and the head show battery whatever is chosen here, and the
/// choice is still there when the pass comes back.
@MainActor @Observable final class TodayDeckChoice {
    typealias Mode = PublicHeadTodayStatus.Mode

    static let key = "today.deck"

    /// Today is rebuilt on every visit, so the choice lives outside it.
    convenience init() {
        self.init(defaults: Self.savesChoice(arguments: ProcessInfo.processInfo.arguments) ? .standard : nil)
    }

    private(set) var chosen: Mode
    /// The face a link asked for, until the proxy picks one or leaves Today.
    private(set) var visiting: Mode?
    @ObservationIgnored private let defaults: UserDefaults?

    /// Without `defaults` the choice lasts as long as this object.
    init(defaults: UserDefaults?) {
        self.defaults = defaults
        chosen = defaults?.string(forKey: Self.key) == "pass" ? .pass : .battery
    }

    var mode: Mode { visiting ?? chosen }

    /// The proxy switched the deck.
    func choose(_ mode: Mode) {
        visiting = nil
        chosen = mode
        defaults?.set(mode == .pass ? "pass" : "battery", forKey: Self.key)
    }

    /// Shows `mode` for this visit to Today, or the next one if Today isn't open. Nothing is saved.
    func show(_ mode: Mode) { visiting = mode }

    func endVisit() { visiting = nil }

    /// Fixture and lab launches share the app's defaults, so they neither read nor write the proxy's choice.
    static func savesChoice(arguments: [String]) -> Bool {
        #if DEBUG
        VisorColdLaunch.bypassArguments.isDisjoint(with: arguments)
        #else
        true
        #endif
    }
}
