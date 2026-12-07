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
    @Environment(\.scenePhase) private var scenePhase
    @State private var open: PublicAccountPage?
    @State private var showsCeremonyLab = false

    var body: some View {
        let board = AccountBoard(station.inputs, liveActivitySystemAllowed: station.liveActivitySystemAllowed)
        Group {
            if board.coldStart {
                StationDrawer(.workspace) {
                    AccountColdStart(board: board, open: $open)
                    ceremonyLabEntry
                }
            } else {
                StationDrawer(.heroPeek) {
                    AccountContent(board: board, open: $open)
                    ceremonyLabEntry
                }
            }
        }
        .task(id: page) {
            open = page
            await station.loadAccount()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await station.refreshSystemPermissions() }
            }
        }
        .sheet(item: $open) { page in
            switch page {
            case .backup: AccountBackupSheet()
            case .signIn: AccountSignInSheet()
            case .uid: AccountUIDSheet()
            case .verify: AccountVerifySheet()
            }
        }
        .sheet(isPresented: $showsCeremonyLab) {
            if CeremonyLabAccess.isAvailable {
                CeremonyLab()
            }
        }
        .accessibilityIdentifier("public.account")
    }

    @ViewBuilder private var ceremonyLabEntry: some View {
        if CeremonyLabAccess.isAvailable {
            AccountSection(title: "Dev")
            AccountList {
                Button {
                    showsCeremonyLab = true
                } label: {
                    AccountRow(title: "Ceremony Lab", detail: "Replay ceremonies offline") {
                        AccountChevron()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
