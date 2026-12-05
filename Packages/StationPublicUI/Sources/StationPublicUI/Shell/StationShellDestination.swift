import SwiftUI

/// A sidebar entry that provides its row content and root view.
public protocol StationShellDestination: Hashable, Identifiable where ID == String {
    associatedtype Root: View
    var title: String { get }
    /// An SF Symbol.
    var symbol: String { get }
    /// Drawn inside a navigation stack. Public roots require `PublicStation` and `PublicNavigation` in the environment.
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

public struct StationShellSection<Destination: StationShellDestination>: Identifiable, Hashable {
    public let id: String
    public let title: String?
    public let destinations: [Destination]

    public init(id: String? = nil, title: String? = nil, destinations: [Destination]) {
        self.id = id ?? title ?? destinations.map(\.id).joined(separator: ",")
        self.title = title
        self.destinations = destinations
    }
}

extension StationShellSection: Sendable where Destination: Sendable {}

extension PublicRoot: @MainActor StationShellDestination {
    public var rootView: PublicRootView { PublicRootView(root: self) }
}
