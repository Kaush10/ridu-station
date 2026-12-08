import StationCore
import StationDesignKit
import SwiftUI

struct AccountContent: View {
    let board: AccountBoard
    @Binding var open: PublicAccountPage?
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var disconnecting: AccountBoard.Connection?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                if let header = board.header { AccountHeader(header: header) }
                if !board.wells.isEmpty { AccountWells(wells: board.wells).padding(.top, 16) }
                sources
            }
            .stationHero()
            connections
        }
        .disabled(station.isChangingAccount)
        .animation(PublicMotion.unlessReduced(PublicMotion.reveal, reduceMotion), value: board)
        .confirmationDialog("Sign out of HoYoLAB?", isPresented: confirmsSignOut, titleVisibility: .visible,
                            presenting: disconnecting) { connection in
            Button("Sign out", role: .destructive) {
                Task { await station.signOut(connection.id) }
            }
        } message: { connection in
            Text("Sign out of \(connection.title) on this phone? Saved records for \(connection.detail) stay on this phone.")
        }
        .alert("Couldn't sign out", isPresented: signOutFailed) {
            Button("OK") { station.accountChangeError = nil }
        } message: {
            Text("Ridu Station couldn't disconnect this HoYoLAB account. Try again.")
        }
    }

    private var confirmsSignOut: Binding<Bool> {
        Binding(get: { disconnecting != nil }, set: { if !$0 { disconnecting = nil } })
    }

    private var signOutFailed: Binding<Bool> {
        Binding(get: { station.accountChangeError != nil }, set: { if !$0 { station.accountChangeError = nil } })
    }

    @ViewBuilder private var sources: some View {
        AccountSection(title: "Sources")
        AccountList {
            if let source = board.hoyolab { AccountSourceRow(source: source, open: $open) }
            if board.isChroniclePrivate { AccountChroniclePrivateHelp(open: $open) }
            if let source = board.enka { AccountSourceRow(source: source, open: $open) }
            if let proxies = board.proxies { AccountProxyRow(proxies: proxies, open: $open) }
        }
    }

    @ViewBuilder private var connections: some View {
        AccountSection(title: "HoYoLAB accounts")
        AccountList {
            ForEach(board.connections) { connection in
                AccountRow(title: connection.title, detail: connection.detail) {
                    Button("Sign out") { disconnecting = connection }
                        .buttonStyle(AccountKeyStyle(kind: .metal, label: PublicColor.destructive))
                        .accessibilityLabel("Sign out of \(connection.title)")
                }
            }
            Button("Add HoYoLAB account") { open = .signIn }
                .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(48)))
                .disabled(board.isOffline)
                .padding(.vertical, 12)
        }
    }
}

private struct AccountHeader: View {
    let header: AccountBoard.Header

    var body: some View {
        HStack(spacing: 14) {
            AccountAvatar(monogram: header.monogram)
            VStack(alignment: .leading, spacing: 2) {
                Text(header.title).publicText(PublicTextStyle(24, .semibold, tracking: -0.015))
                Text(header.uidLine).publicText(PublicTextStyle(13, tabular: true, color: PublicColor.detail))
            }
        }
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
    }
}

/// Figures in one row, or two to a row once the text is too large for four.
private struct AccountFigureRow<Content: View>: View {
    var alignment = VerticalAlignment.center
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.publicStacks {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8, alignment: .topLeading),
                                GridItem(.flexible(), alignment: .topLeading)], spacing: 8) { content }
        } else {
            HStack(alignment: alignment, spacing: 8) { content }
        }
    }
}

private struct AccountWells: View {
    let wells: [AccountBoard.Figure]

    var body: some View {
        AccountFigureRow {
            ForEach(wells, id: \.label) { well in
                VStack(alignment: .leading, spacing: 2) {
                    Text(well.value).publicText(PublicType.figureLarge).publicRoll(well.value)
                    Text(well.label).publicText(PublicType.muted).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .publicSurface(.drawerTile(radius: PublicRadius.instrument))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct AccountSourceRow: View {
    let source: AccountBoard.Source
    @Binding var open: PublicAccountPage?
    @Environment(PublicStation.self) private var station

    var body: some View {
        AccountRow(title: source.title, detail: source.status.detail, lamp: source.status.lamp) {
            if let action = source.action {
                Button(action.label) { run(action) }
                    .buttonStyle(AccountKeyStyle(kind: action.isLit ? .lit : .metal))
                    .disabled(!source.isEnabled)
            }
        }
    }

    private func run(_ action: AccountBoard.Action) {
        switch action {
        case .refreshHoYoLAB: Task { await station.refresh() }
        case .refreshShowcase: Task { await station.refreshShowcase() }
        case .retry: Task { await station.retryReads() }
        case .signIn: open = .signIn
        case .verify: open = .verify
        }
    }
}

private struct AccountProxyRow: View {
    let proxies: AccountBoard.Proxies
    @Binding var open: PublicAccountPage?
    @State private var picks = 0
    @Environment(PublicStation.self) private var station

    var body: some View {
        AccountRow(title: "Proxy", detail: proxies.detail) {
            Menu {
                Picker("Proxy", selection: selection) {
                    ForEach(proxies.options) { option in
                        Text(option.title).tag(option.uid)
                    }
                }
                Divider()
                Button("Add a UID", systemImage: "plus") { open = .uid }
            } label: {
                HStack(spacing: 4) {
                    Text(proxies.value).publicText(PublicTextStyle(15, tabular: true, color: PublicColor.detail))
                    Image(systemName: "chevron.up.chevron.down")
                        .fixedPublicFont(.symbol(12, .semibold))
                        .foregroundStyle(PublicColor.muted)
                }
                .frame(minHeight: PublicMetric.tap)
                .contentShape(Rectangle())
            }
            .menuIndicator(.hidden)
            .sensoryFeedback(PublicHaptics.selection, trigger: picks)
        }
    }

    private var selection: Binding<GameUID> {
        Binding(get: { proxies.options.first(where: \.isSelected)?.uid ?? proxies.options[0].uid },
                set: { uid in
                    picks += 1
                    Task { await station.selectProfile(uid) }
                })
    }
}
