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
    #if DEBUG
    @State private var showsCeremonyLab = false
    #endif

    var body: some View {
        let board = AccountBoard(station.inputs, liveActivitySystemAllowed: station.liveActivitySystemAllowed)
        Group {
            if board.coldStart {
                StationDrawer(.workspace) {
                    AccountColdStart(board: board, open: $open)
                    #if DEBUG
                    ceremonyLabEntry
                    #endif
                }
            } else {
                StationDrawer(.heroPeek) {
                    AccountContent(board: board, open: $open)
                    #if DEBUG
                    ceremonyLabEntry
                    #endif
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
        #if DEBUG
        .sheet(isPresented: $showsCeremonyLab) {
            CeremonyLab()
        }
        #endif
        .accessibilityIdentifier("public.account")
    }

    #if DEBUG
    @ViewBuilder private var ceremonyLabEntry: some View {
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
    #endif
}
