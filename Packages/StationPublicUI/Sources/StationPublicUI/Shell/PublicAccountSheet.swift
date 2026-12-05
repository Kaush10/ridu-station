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

/// Paper `1BCV-1`, `1INB-1`, `1KCK-1`.
struct PublicAccountSheet: View {
    var page: PublicAccountPage? = nil
    @Environment(PublicStation.self) private var station
    @State private var open: PublicAccountPage?

    var body: some View {
        let board = AccountBoard(station.inputs)
        Group {
            if board.coldStart {
                AccountColdStart(board: board, open: $open)
            } else {
                PublicSheet("Account", size: .full) {
                    AccountContent(board: board, open: $open)
                }
            }
        }
        .task {
            open = page
            await station.loadAccount()
        }
        .sheet(item: $open) { page in
            switch page {
            case .backup: AccountBackupSheet()
            case .signIn: AccountSignInSheet()
            case .uid: AccountUIDSheet()
            case .verify: AccountVerifySheet()
            }
        }
        .accessibilityIdentifier("public.account")
    }
}
