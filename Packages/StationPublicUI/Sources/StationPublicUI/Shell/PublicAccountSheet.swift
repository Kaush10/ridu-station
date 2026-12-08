import StationDesignKit
import SwiftUI

/// The Account sheet's own sheets, reachable by link (`sheet=account&page=…`).
public enum PublicAccountPage: String, CaseIterable, Hashable, Identifiable, Sendable {
    case backup, signIn, uid, verify

    public var id: String { rawValue }
}

extension PublicSheetRoute {
    var isAccount: Bool { self == .account || accountPage != nil }

    var accountPage: PublicAccountPage? {
        if case .accountPage(let page) = self { page } else { nil }
    }
}

struct PublicAccountSheet: View {
    var page: PublicAccountPage? = nil
    @Environment(PublicStation.self) private var station
    @State private var open: PublicAccountPage?

    var body: some View {
        let board = AccountBoard(station.inputs)
        Group {
            if board.coldStart {
                StationDrawer(.workspace) {
                    AccountColdStart(board: board, open: $open)
                }
            } else {
                StationDrawer(.heroPeek) {
                    AccountContent(board: board, open: $open)
                }
            }
        }
        .task(id: page) {
            open = page
            await station.openArchiveIfNeeded()
        }
        .sheet(item: $open) { page in
            switch page {
            case .backup: SidebarSettingsSheet(backupOnly: true)
            case .signIn: AccountSignInSheet()
            case .uid: AccountUIDSheet()
            case .verify: AccountVerifySheet()
            }
        }
        .accessibilityIdentifier("public.account")
    }
}
