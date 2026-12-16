import StationDesignKit
import SwiftUI

/// The Account sheet's own sheets, reachable by link (`sheet=account&page=…`).
public enum PublicAccountPage: String, CaseIterable, Hashable, Identifiable, Sendable {
    case signIn, uid, verify

    public var id: String { rawValue }
}

struct PublicAccountPageView: View {
    let page: PublicAccountPage

    var body: some View {
        switch page {
        case .signIn: AccountSignInSheet()
        case .uid: AccountUIDSheet()
        case .verify: AccountVerifySheet()
        }
    }
}

extension PublicSheetRoute {
    var isAccount: Bool { self == .account || accountPage != nil }

    var accountPage: PublicAccountPage? {
        if case .accountPage(let page) = self { page } else { nil }
    }
}

struct PublicAccountSheet: View {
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
                    AccountContent(liveBoard: board, open: $open)
                }
            }
        }
        .task { await station.openArchiveIfNeeded() }
        .sheet(item: $open) { page in
            PublicAccountPageView(page: page)
        }
        .accessibilityIdentifier("public.account")
    }
}
