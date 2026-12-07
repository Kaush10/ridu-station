import StationCore
import StationDesignKit
import SwiftUI

struct AccountContent: View {
    let board: AccountBoard
    @Binding var open: PublicAccountPage?
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var exporting = false
    @State private var importing = false
    @State private var confirmsSignOut = false
    @State private var backupTouches = 0
    @State private var signOuts = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                if let header = board.header { AccountHeader(header: header) }
                if !board.wells.isEmpty { AccountWells(wells: board.wells).padding(.top, 16) }
                sources
            }
            .stationHero()
            archive
            notify
            AccountAboutSection(compliance: board.compliance)
            if board.canSignOut { signOut }
        }
        .accountBackupTransfer(exporting: $exporting, importing: $importing, isFrontmost: open == nil)
        .animation(PublicMotion.unlessReduced(PublicMotion.reveal, reduceMotion), value: board)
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

    @ViewBuilder private var archive: some View {
        AccountSection(title: "On this phone & iCloud Drive")
        AccountList {
            AccountArchiveFacts(archive: board.archive)
            AccountArchiveWarnings()
            Button {
                backupTouches += 1
                open = .backup
            } label: {
                AccountRow(title: "JSON backup", detail: board.backup.detail, lamp: board.backup.lamp) {
                    AccountChevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sensoryFeedback(PublicHaptics.selection, trigger: backupTouches)
            AccountKeyPair {
                Button { exporting = true } label: { AccountKeyLabel(title: "Export backup", symbol: "square.and.arrow.up") }
                    .buttonStyle(AccountKeyStyle(kind: .metal, size: .capsule))
                Button { importing = true } label: { AccountKeyLabel(title: "Import backup", symbol: "square.and.arrow.down") }
                    .buttonStyle(AccountKeyStyle(kind: .metal, size: .capsule))
            }
            .padding(.vertical, 14)
        }
    }

    @ViewBuilder private var notify: some View {
        AccountSection(title: "Notify me")
        AccountList {
            ForEach(board.notify) { row in
                AccountRow(title: row.title, detail: row.detail) {
                    Toggle(row.title, isOn: Binding(get: { row.isOn }, set: { isOn in
                        var settings = station.inputs.notify
                        settings[row.kind] = isOn
                        Task { await station.setNotify(settings) }
                    }))
                    .labelsHidden()
                    .disabled(!row.isEnabled)
                }
            }
        }
        .tint(PublicColor.actionGreen)
        if let note = board.notifyNote {
            AccountSettingsNote(note: note, showsSettingsLink: board.showsOpenSettingsLink)
        }
    }

    private var signOut: some View {
        VStack(spacing: 8) {
            Button("Sign out of HoYoLAB") { confirmsSignOut = true }
                .buttonStyle(AccountKeyStyle(kind: .metal, size: .slab(48), label: PublicColor.destructive))
            Text("The archive and widgets keep the last reads.")
                .publicText(PublicTextStyle(12.5, color: PublicColor.muted))
                .multilineTextAlignment(.center)
        }
        .padding(.top, 24)
        .confirmationDialog("Sign out of HoYoLAB?", isPresented: $confirmsSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) {
                signOuts += 1
                station.signOut()
            }
        } message: {
            Text("The session leaves this phone. Your Proxies, the archive and the widgets stay.")
        }
        .sensoryFeedback(PublicHaptics.warning, trigger: signOuts)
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

private struct AccountArchiveFacts: View {
    let archive: AccountBoard.Holdings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("History").publicText(AccountRow<EmptyView>.title)
                Spacer(minLength: 8)
                if let detail = archive.detail { Text(detail).publicText(AccountRow<EmptyView>.detail) }
            }
            AccountFigureRow(alignment: .top) {
                ForEach(archive.figures, id: \.label) { figure in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(figure.value).publicText(PublicType.figureLarge).contentTransition(.numericText())
                        Text(figure.label).publicText(PublicType.muted).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
            if let note = archive.note {
                Text(note).publicText(PublicTextStyle(12.5, color: PublicColor.muted))
            }
        }
        .padding(.vertical, 14)
    }
}

struct AccountChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .fixedPublicFont(.symbol(14, .semibold))
            .foregroundStyle(PublicColor.faint)
            .accessibilityHidden(true)
    }
}
