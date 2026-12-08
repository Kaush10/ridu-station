import SwiftUI

public enum PublicRoot: String, CaseIterable, Identifiable, Hashable, Sendable {
    case today, events, endgame, agents, pulls, codex

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .today: "Today"
        case .events: "Events"
        case .endgame: "Endgame"
        case .agents: "Agents"
        case .pulls: "Pulls"
        case .codex: "Codex"
        }
    }

    public var symbol: String {
        switch self {
        case .today: "sun.max"
        case .events: "calendar"
        case .endgame: "shield"
        case .agents: "person.2"
        case .pulls: "sparkle"
        case .codex: "book.closed"
        }
    }
}

/// One Public root. Expects a `PublicStation` and a `PublicNavigation` in the environment.
public struct PublicRootView: View {
    let root: PublicRoot
    @Environment(PublicNavigation.self) private var navigation

    public init(root: PublicRoot) {
        self.root = root
    }

    public var body: some View {
        content
            .sheet(item: navigation.sheet(of: root, where: \.isAccount)) { route in
                if route.accountPage == .backup {
                    SidebarSettingsSheet(backupOnly: true)
                } else {
                    PublicAccountSheet(page: route.accountPage)
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch root {
        case .today: TodayScreen()
        case .events: EventsScreen()
        case .endgame: EndgameScreen()
        case .agents: AgentsScreen()
        case .pulls: PullsScreen()
        case .codex: CodexScreen()
        }
    }
}
