import StationCore
import StationDesignKit
import SwiftUI

struct AccountContent: View {
    let liveBoard: AccountBoard
    @State private var departingBoard: AccountBoard?
    private var board: AccountBoard { departingBoard ?? liveBoard }
    @Binding var open: PublicAccountPage?
    @Environment(PublicStation.self) private var station
    @Environment(\.stationSheetSurface) private var sheetSurface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var disconnecting: AccountBoard.Connection?
    @State private var picks = 0
    @State private var signOutFailures = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                if let header = board.header {
                    AccountHeader(header: header, proxies: board.proxies, open: $open, picks: $picks)
                }
                if !board.wells.isEmpty || (station.inputs.account.isLinked && station.inputs.isReading) {
                    AccountWells(wells: board.wells)
                        .padding(.top, sheetSurface == .glass ? 16 : 14)
                }
                sources
            }
            .stationHero()
            proxiesOnPhone
            privacy
        }
        .padding(.bottom, 14)
        .disabled(station.isChangingAccount || departingBoard != nil)
        .animation(PublicMotion.unlessReduced(PublicMotion.reveal, reduceMotion), value: board)
        .sensoryFeedback(PublicHaptics.selection, trigger: picks)
        .confirmationDialog("Sign out of HoYoLAB?", isPresented: confirmsSignOut, titleVisibility: .visible,
                            presenting: disconnecting) { connection in
            Button("Sign out", role: .destructive) {
                if board.connections.count == 1 { departingBoard = board }
                Task {
                    let saved = await station.signOut(connection.id)
                    if station.welcomeState != .welcome { departingBoard = nil }
                    if !saved { signOutFailures += 1 }
                }
            }
        } message: { connection in
            Text("Signs \(connection.title) (\(connection.detail)) out on this iPhone. Your saved records stay here.")
        }
        .sensoryFeedback(PublicHaptics.failure, trigger: signOutFailures)
        .alert("Couldn't sign out", isPresented: signOutFailed) {
            Button("OK") { station.accountChangeError = nil }
        } message: {
            Text("The HoYoLAB session is still on this iPhone. Try again.")
        }
    }

    private var confirmsSignOut: Binding<Bool> {
        Binding(get: { disconnecting != nil }, set: { if !$0 { disconnecting = nil } })
    }

    private var signOutFailed: Binding<Bool> {
        Binding(get: { station.accountChangeError != nil }, set: { if !$0 { station.accountChangeError = nil } })
    }

    @ViewBuilder private var sources: some View {
        AccountSection(title: "Sources", trailing: board.isOffline ? "Offline" : nil)
        AccountList {
            if let source = board.hoyolab {
                AccountSourceRow(source: source, reading: station.inputs.isReading && station.inputs.account.isLinked, open: $open)
            }
            if board.isChroniclePrivate { AccountChroniclePrivateHelp(open: $open) }
            if let source = board.enka {
                AccountSourceRow(source: source, reading: station.inputs.agentReads.isReading, open: $open)
            }
        }
    }

    @ViewBuilder private var proxiesOnPhone: some View {
        let count = board.totalUIDCount
        AccountSection(title: "Proxies on this iPhone", trailing: "\(count) \(count == 1 ? "UID" : "UIDs")")
        VStack(spacing: 8) {
            ForEach(board.connections) { connection in
                AccountProxyWell(title: connection.title, detail: connection.countDetail,
                                 proxies: connection.proxies, onSelect: select) {
                    Button("Sign out") { disconnecting = connection }
                        .buttonStyle(AccountKeyStyle(kind: .metal, label: PublicColor.destructive))
                        .accessibilityLabel("Sign out of \(connection.title)")
                }
            }
            AccountProxyWell(title: "Showcase UIDs", detail: "Enka builds only · no HoYoLAB session",
                             proxies: board.showcaseProxies, onSelect: select) {
                Button("Add UID") { open = .uid }
                    .buttonStyle(AccountKeyStyle(kind: .metal))
            }
        }
        Button("Add HoYoLAB account") { open = .signIn }
            .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(48)))
            .disabled(board.isOffline)
            .padding(.top, 14)
    }

    @ViewBuilder private var privacy: some View {
        AccountSection(title: "Privacy")
        AccountList(horizontalPadding: 14, verticalPadding: 4) {
            AccountPrivacyRow(symbol: "lock.fill", title: "Kept in Keychain",
                              detail: "HoYoLAB sessions are saved only on this iPhone. Signing out keeps saved records.")
            AccountPrivacyRow(symbol: "arrow.right", title: "Sent directly",
                              detail: "Sessions go only to HoYoLAB and HoYoverse. Enka receives only your public UID.")
            AccountPrivacyNotice()
                .padding(.top, 8)
        }
    }

    private func select(_ proxy: AccountBoard.Proxy) {
        guard !proxy.isSelected else { return }
        picks += 1
        Task { await station.selectProfile(proxy.uid) }
    }
}

private struct AccountHeader: View {
    let header: AccountBoard.Header
    let proxies: AccountBoard.Proxies?
    @Binding var open: PublicAccountPage?
    @Binding var picks: Int
    @Environment(PublicStation.self) private var station
    @Environment(\.stationSheetSurface) private var sheetSurface

    var body: some View {
        HStack(spacing: 14) {
            AccountAvatar(avatarURL: header.avatarURL, monogram: header.monogram,
                          size: sheetSurface == .glass ? 60 : 64)
            VStack(alignment: .leading, spacing: 0) {
                Text(header.nickname)
                    .publicText(PublicTextStyle(sheetSurface == .glass ? 22 : 24, .semibold, tracking: -0.015))
                    .publicLineLimit()
                    .minimumScaleFactor(0.8)
                Text(header.subtitle)
                    .publicText(PublicTextStyle(13, color: PublicColor.detail))
                    .publicLineLimit()
                    .padding(.top, 2)
                HStack(spacing: 8) {
                    uidPicker
                    if station.isChangingAccount { PublicLoadingIndicator("Updating account") }
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, sheetSurface == .glass ? 4 : 0)
        .padding(.top, sheetSurface == .glass ? 1 : -2)
    }

    @ViewBuilder private var uidPicker: some View {
        let uidColor = sheetSurface == .glass ? PublicColor.glassUID : PublicColor.uidInk
        let chevronColor = sheetSurface == .glass ? PublicColor.glassMuted : PublicColor.muted
        if let proxies, !proxies.options.isEmpty {
            Menu {
                Picker("Proxy", selection: selection(for: proxies)) {
                    ForEach(proxies.options) { option in
                        Text(option.title).tag(option.uid)
                    }
                }
                Divider()
                Button("Add a UID", systemImage: "plus") { open = .uid }
            } label: {
                HStack(spacing: 4) {
                    Text(header.maskedUID)
                        .publicText(PublicTextStyle(15, tabular: true, color: uidColor))
                    Image(systemName: "chevron.up.chevron.down")
                        .fixedPublicFont(.symbol(11, .semibold))
                        .foregroundStyle(chevronColor)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel("Active proxy, \(header.maskedUID)")
            .accessibilityHint("Switches the active Proxy UID")
        } else {
            Text(header.maskedUID)
                .publicText(PublicTextStyle(15, tabular: true, color: uidColor))
        }
    }

    private func selection(for proxies: AccountBoard.Proxies) -> Binding<GameUID> {
        Binding(get: { proxies.options.first(where: \.isSelected)?.uid ?? proxies.options[0].uid },
                set: { uid in
                    guard uid != station.inputs.uid else { return }
                    picks += 1
                    Task { await station.selectProfile(uid) }
                })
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
            if wells.isEmpty {
                ForEach(0..<4, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 6) {
                        PublicLoadingLine(height: 20)
                        PublicLoadingLine(width: 36)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .publicSurface(.drawerTile(radius: PublicRadius.instrument))
                    .accessibilityHidden(true)
                }
            }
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
    let reading: Bool
    @State private var reconnecting = false
    @Binding var open: PublicAccountPage?
    @Environment(PublicStation.self) private var station

    var body: some View {
        AccountRow(title: source.title, detail: source.status.detail, lamp: source.status.lamp) {
            if reading || reconnecting {
                PublicLoadingIndicator("Refreshing \(source.title)")
            } else if let action = source.action {
                Button(action.label) { run(action) }
                    .buttonStyle(AccountKeyStyle(kind: action.isLit ? .lit : .metal))
                    .disabled(!source.isEnabled)
            }
        }
    }

    private func run(_ action: AccountBoard.Action) {
        switch action {
        case .reconnect:
            reconnecting = true
            Task {
                await station.retryConnection()
                reconnecting = false
            }
        case .refreshHoYoLAB: Task { await station.refresh() }
        case .refreshShowcase: Task { await station.refreshShowcase() }
        case .retry: Task { await station.retryReads() }
        case .signIn: open = .signIn
        case .verify: open = .verify
        }
    }
}
