import SwiftUI

/// A place a host lists in its sidebar or drawer and opens as a root: the ZZZ app's Public track now, a standalone
/// Public app later. The host owns the chrome and the navigation; the destination owns what it shows and what its row
/// says.
public protocol StationShellDestination: Hashable, Identifiable where ID == String {
    associatedtype Root: View
    var title: String { get }
    /// An SF Symbol.
    var symbol: String { get }
    /// Drawn inside the host's navigation stack, with a `PublicStation` and a `PublicNavigation` in the environment.
    var rootView: Root { get }
    /// The one live value at the end of its sidebar row; nil when nothing true can be said.
    func sidebarFact(_ inputs: PublicInputs) -> StationShellFact?
}

public struct StationShellFact: Hashable, Sendable {
    public enum Tone: Hashable, Sendable {
        case quiet
        /// Something closes within a day.
        case urgent
    }

    public let value: String
    public let tone: Tone

    public init(value: String, tone: Tone) {
        self.value = value
        self.tone = tone
    }
}

extension PublicRoot: @MainActor StationShellDestination {
    public var rootView: PublicRootView { PublicRootView(root: self) }
}
