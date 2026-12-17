import SwiftUI

public enum PublicRoot: String, CaseIterable, Identifiable, Hashable, Sendable {
    case today, agents, codex, events, pulls, endgame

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
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    public init(root: PublicRoot) {
        self.root = root
    }

    public var body: some View {
        content
            // Set before the shell's drawers attach, so Ceremony Lab never inherits the live queue.
            .environment(station.redeemQueue)
            .sheet(item: shellDrawer) { drawer in
                switch drawer {
                case .account(let page?):
                    PublicAccountPageView(page: page)
                case .account(nil):
                    PublicAccountSheet()
                case .settings:
                    #if DEBUG || TESTFLIGHT
                    SidebarSettingsSheet(openCeremonyLab: { navigation.presentCeremonyLab(on: root) })
                    #else
                    SidebarSettingsSheet()
                    #endif
                #if DEBUG || TESTFLIGHT
                case .ceremonyLab:
                    CeremonyLab()
                #endif
                }
            }
    }

    private enum ShellDrawer: Hashable, Identifiable {
        case account(PublicAccountPage?)
        case settings
        #if DEBUG || TESTFLIGHT
        case ceremonyLab
        #endif

        var id: String {
            switch self {
            case .account(let page): "account:\(page?.rawValue ?? "")"
            case .settings: "settings"
            #if DEBUG || TESTFLIGHT
            case .ceremonyLab: "ceremonyLab"
            #endif
            }
        }
    }

    private var shellDrawer: Binding<ShellDrawer?> {
        Binding(
            get: {
                if navigation.isShowingSettings(of: root) {
                    return .settings
                }
                #if DEBUG || TESTFLIGHT
                if navigation.isShowingCeremonyLab(of: root) {
                    return .ceremonyLab
                }
                #endif
                if let route = navigation.sheet(of: root), route.isAccount {
                    return .account(route.accountPage)
                }
                return nil
            },
            set: { next in
                switch next {
                case .account(let page):
                    navigation.present(page.map(PublicSheetRoute.accountPage) ?? .account, on: root)
                case .settings:
                    navigation.presentSettings(on: root)
                #if DEBUG || TESTFLIGHT
                case .ceremonyLab:
                    navigation.presentCeremonyLab(on: root)
                #endif
                case nil:
                    navigation.dismissShellDrawer(on: root)
                }
            }
        )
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
