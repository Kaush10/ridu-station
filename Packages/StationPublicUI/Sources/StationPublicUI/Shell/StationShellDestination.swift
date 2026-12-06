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

@MainActor
public final class StationShellActions: Equatable {
    fileprivate nonisolated static let empty = StationShellActions()

    private let status: @MainActor () -> (isOpen: Bool, isPresentingSidebar: Bool)
    private let openAction: @MainActor (Bool) -> Void
    private let closeAction: @MainActor (Bool) -> Void
    private let selectAction: @MainActor (Bool, @escaping () -> Void) -> Void
    private let closeAndPerformAction: @MainActor (@escaping () -> Void) -> Void
    private let prepareTapAction: @MainActor () -> Void
    private let prepareSelectionAction: @MainActor () -> Void

    public var isOpen: Bool { status().isOpen }
    public var isPresentingSidebar: Bool { status().isPresentingSidebar }

    public nonisolated convenience init(
        isOpen: Bool = false,
        isPresentingSidebar: Bool = false,
        open: @escaping @MainActor (Bool) -> Void = { _ in },
        close: @escaping @MainActor (Bool) -> Void = { _ in },
        select: @escaping @MainActor (Bool, @escaping () -> Void) -> Void = { _, action in action() },
        closeAndPerform: @escaping @MainActor (@escaping () -> Void) -> Void = { action in action() },
        prepareTap: @escaping @MainActor () -> Void = {},
        prepareSelection: @escaping @MainActor () -> Void = {}
    ) {
        self.init(status: { (isOpen, isPresentingSidebar) }, open: open, close: close, select: select,
                  closeAndPerform: closeAndPerform, prepareTap: prepareTap, prepareSelection: prepareSelection)
    }

    nonisolated init(
        status: @escaping @MainActor () -> (isOpen: Bool, isPresentingSidebar: Bool),
        open: @escaping @MainActor (Bool) -> Void,
        close: @escaping @MainActor (Bool) -> Void,
        select: @escaping @MainActor (Bool, @escaping () -> Void) -> Void,
        closeAndPerform: @escaping @MainActor (@escaping () -> Void) -> Void,
        prepareTap: @escaping @MainActor () -> Void,
        prepareSelection: @escaping @MainActor () -> Void
    ) {
        self.status = status
        self.openAction = open
        self.closeAction = close
        self.selectAction = select
        self.closeAndPerformAction = closeAndPerform
        self.prepareTapAction = prepareTap
        self.prepareSelectionAction = prepareSelection
    }

    nonisolated public static func == (lhs: StationShellActions, rhs: StationShellActions) -> Bool {
        lhs === rhs
    }

    public func open(withHaptic tap: Bool = true) { openAction(tap) }
    public func close(withHaptic tap: Bool = true) { closeAction(tap) }
    public func select(changed: Bool = true, _ action: @escaping () -> Void) { selectAction(changed, action) }
    public func closeAndPerform(_ action: @escaping () -> Void) { closeAndPerformAction(action) }
    public func prepareTap() { prepareTapAction() }
    public func prepareSelection() { prepareSelectionAction() }
}

public extension EnvironmentValues {
    @Entry var stationShell = StationShellActions.empty
}

extension PublicRoot: @MainActor StationShellDestination {
    public var rootView: PublicRootView { PublicRootView(root: self) }
}
