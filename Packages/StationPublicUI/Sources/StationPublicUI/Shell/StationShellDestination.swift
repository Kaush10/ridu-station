import SwiftUI

/// A top-level sidebar destination opened as a root. The host owns the chrome and navigation; the destination owns
/// what it shows and what its row says.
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

public struct StationShellActions {
    public let isOpen: Bool
    public let isPresentingSidebar: Bool
    private let openAction: (Bool) -> Void
    private let closeAction: (Bool) -> Void
    private let selectAction: (Bool, @escaping () -> Void) -> Void
    private let closeAndPerformAction: (@escaping () -> Void) -> Void
    private let prepareTapAction: () -> Void
    private let prepareSelectionAction: () -> Void

    public init(
        isOpen: Bool = false,
        isPresentingSidebar: Bool = false,
        open: @escaping (Bool) -> Void = { _ in },
        close: @escaping (Bool) -> Void = { _ in },
        select: @escaping (Bool, @escaping () -> Void) -> Void = { _, action in action() },
        closeAndPerform: @escaping (@escaping () -> Void) -> Void = { action in action() },
        prepareTap: @escaping () -> Void = {},
        prepareSelection: @escaping () -> Void = {}
    ) {
        self.isOpen = isOpen
        self.isPresentingSidebar = isPresentingSidebar
        self.openAction = open
        self.closeAction = close
        self.selectAction = select
        self.closeAndPerformAction = closeAndPerform
        self.prepareTapAction = prepareTap
        self.prepareSelectionAction = prepareSelection
    }

    public func open(withHaptic tap: Bool = true) { openAction(tap) }
    public func close(withHaptic tap: Bool = true) { closeAction(tap) }
    public func select(changed: Bool = true, _ action: @escaping () -> Void) { selectAction(changed, action) }
    public func closeAndPerform(_ action: @escaping () -> Void) { closeAndPerformAction(action) }
    public func prepareTap() { prepareTapAction() }
    public func prepareSelection() { prepareSelectionAction() }
}

public extension EnvironmentValues {
    @Entry var stationShell = StationShellActions()
}

extension PublicRoot: @MainActor StationShellDestination {
    public var rootView: PublicRootView { PublicRootView(root: self) }
}
