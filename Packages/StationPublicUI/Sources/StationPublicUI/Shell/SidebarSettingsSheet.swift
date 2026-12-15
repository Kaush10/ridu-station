import StationCore
import StationDesignKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct SidebarSettingsSheet: View {
    #if DEBUG || TESTFLIGHT
    var openCeremonyLab: (() -> Void)? = nil
    #endif
    @Environment(PublicStation.self) private var station
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var readingStorage = true
    @State private var cleared = 0
    @State private var exporting = false
    @State private var importing = false
    @State private var regionPicks = 0
    #if os(iOS)
    @AppStorage(StationSound.enabledKey) private var soundEffects = StationSound.enabledByDefault
    #endif
    #if DEBUG || TESTFLIGHT
    @State private var showsCeremonyLab = false
    #endif

    var body: some View {
        let board = station.settingsBoard
        StationDrawer(.workspace, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                StationDrawerHeader("Settings")
                    .padding(.horizontal, 4)
                    .padding(.top, 2)
                #if os(iOS)
                StationIconRow()
                #endif
                notifications(board)
                #if os(iOS)
                SettingsSection("Feedback")
                SettingsWell {
                    Toggle(isOn: $soundEffects) {
                        Text("Sound effects").publicText(PublicTextStyle(15, .medium))
                    }
                    .tint(PublicColor.actionGreen)
                    .frame(minHeight: PublicMetric.tap)
                    .accessibilityIdentifier("public.settings.soundEffects")
                }
                SettingsFooter("Brief sounds for actions like claiming rewards. Quiet in Silent Mode or while other audio plays.")
                #endif
                if let region = board.guestRegion { guestRegion(region) }
                backup(board)
                storage(board)
                watch
                about
                #if DEBUG || TESTFLIGHT
                developer
                #endif
            }
        }
        .backupTransfer(exporting: $exporting, importing: $importing)
        .task {
            await station.loadSettings()
            readingStorage = false
        }
        .sensoryFeedback(PublicHaptics.success, trigger: cleared)
        #if DEBUG || TESTFLIGHT
        .sheet(isPresented: $showsCeremonyLab) { CeremonyLab() }
        #endif
        .accessibilityIdentifier("public.settings")
    }

    @ViewBuilder private func notifications(_ board: SettingsBoard) -> some View {
        SettingsSection("Notifications")
        SettingsWell {
            ForEach(SettingsBoard.Notification.allCases) { row in
                let enabled = board.canChange(row)
                Toggle(isOn: Binding(get: { board.isEnabled(row) }, set: { value in
                    Task {
                        var settings = station.inputs.notify
                        settings[keyPath: row.preference] = value
                        await station.setNotify(settings)
                    }
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title).publicText(PublicTextStyle(15, .medium))
                        Text(row.detail)
                            .publicText(PublicTextStyle(12.5, color: PublicColor.muted))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(PublicColor.actionGreen)
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.45)
                .padding(.vertical, 11)
            }
            #if os(iOS)
            if board.needsSystemSettings,
               let url = URL(string: UIApplication.openSettingsURLString) {
                SettingsLinkRow(title: "Open iOS Settings", destination: url)
            }
            #endif
        }
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                SettingsLampNote(lamp: board.notificationLamp, text: board.notificationFooterLabel)
                SettingsLampNote(lamp: board.liveActivityLamp, text: board.liveActivityFooterLabel)
            }
            VStack(alignment: .leading, spacing: 4) {
                SettingsLampNote(lamp: board.notificationLamp, text: board.notificationFooterLabel)
                SettingsLampNote(lamp: board.liveActivityLamp, text: board.liveActivityFooterLabel)
            }
        }
        .padding(EdgeInsets(top: 8, leading: 4, bottom: 0, trailing: 4))
    }

    @ViewBuilder private func guestRegion(_ region: ServerRegion) -> some View {
        SettingsWell {
            HStack(spacing: 12) {
                Text("Guest server region")
                    .publicText(PublicTextStyle(15, .medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Menu {
                    Picker("Guest server region", selection: Binding(get: { region }, set: { chosen in
                        regionPicks += 1
                        Task { await station.setFallbackRegion(chosen) }
                    })) {
                        ForEach(ServerRegion.allCases, id: \.self) { option in
                            Text(EventsFormat.regionName(option)).tag(option)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(EventsFormat.regionName(region))
                            .publicText(PublicTextStyle(15, color: PublicColor.muted))
                        Image(systemName: "chevron.up.chevron.down")
                            .fixedPublicFont(.symbol(11, .semibold))
                            .foregroundStyle(PublicColor.muted)
                    }
                    .frame(minHeight: PublicMetric.tap)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .sensoryFeedback(PublicHaptics.selection, trigger: regionPicks)
            }
            .frame(minHeight: PublicMetric.tap)
        }
        .padding(.top, 18)
        SettingsFooter("Sets reset times, banners, and events while you browse as a guest.")
    }

    @ViewBuilder private func backup(_ board: SettingsBoard) -> some View {
        SettingsSection("Backup & iCloud Drive")
        SettingsWell {
            if station.quarantinedArchive != nil {
                SettingsNoticeRow(lamp: .amber,
                                  text: "Unreadable archive set aside. Import a JSON backup to restore your data.")
            }
            if station.writeError != nil {
                SettingsNoticeRow(lamp: .red, text: "Ridu Station couldn't open or save the archive.")
            }
            if board.backup.lastExport != nil {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Last JSON export").publicText(PublicTextStyle(15, .medium))
                    Text(board.lastBackup)
                        .publicText(PublicTextStyle(12.5, tabular: true, color: PublicColor.muted))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 11)
                .accessibilityElement(children: .combine)
            } else {
                SettingsValueRow(title: "Last JSON export", value: board.lastBackup, tabular: false)
            }
            if let status = board.cloudKitStatus {
                SettingsValueRow(title: "CloudKit sync", value: status, tabular: false)
            }
            backupCountsRow(board.counts)
            SettingsActionRow(title: "Export JSON backup", symbol: "square.and.arrow.up") { exporting = true }
            SettingsActionRow(title: "Import JSON backup", symbol: "square.and.arrow.down") { importing = true }
        }
        SettingsFooter("Choose a destination in Files, including iCloud Drive when available. "
                       + "The app also keeps a local copy of successful exports.")
    }

    @ViewBuilder private func backupCountsRow(_ counts: SettingsBoard.BackupCounts) -> some View {
        let layout = typeSize.publicStacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            backupCountCell(TodayFormat.number(counts.cycles), label: "Endgame cycles")
            backupCountCell(TodayFormat.number(counts.snapshots), label: "Build snapshots")
            backupCountCell(TodayFormat.number(counts.pulls), label: "Pulls")
        }
        .padding(.vertical, 12)
    }

    private func backupCountCell(_ value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).publicText(PublicTextStyle(17, .semibold, tabular: true))
            Text(label).publicText(PublicType.muted).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func storage(_ board: SettingsBoard) -> some View {
        SettingsSection("Storage & cache")
        SettingsWell {
            storageValue("Local archive", bytes: board.backup.archiveBytes)
            storageValue("Companion disk cache", bytes: board.backup.companionCacheBytes)
            storageValue("Image disk cache", bytes: board.backup.imageCacheBytes)
            SettingsActionRow(title: "Clear image memory cache", symbol: "arrow.counterclockwise", symbolSize: 15) {
                Task {
                    await PublicImageCache.shared.clearMemory()
                    cleared += 1
                }
            }
        }
    }

    @ViewBuilder private func storageValue(_ title: String, bytes: Int?) -> some View {
        if readingStorage && bytes == nil {
            HStack {
                Text(title).publicText(PublicTextStyle(15, .medium))
                Spacer(minLength: 8)
                PublicLoadingLine(width: 64)
            }
            .frame(minHeight: PublicMetric.tap)
            .accessibilityElement(children: .combine)
            .accessibilityValue("Calculating")
        } else {
            SettingsValueRow(title: title, value: SettingsBoard.bytes(bytes))
        }
    }

    @ViewBuilder private var watch: some View {
        let pairing = station.watchBridge.pairing
        if pairing.isSupported {
            SettingsSection("Apple Watch")
            SettingsWell {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Apple Watch").publicText(PublicTextStyle(15, .medium))
                        watchStatusLine(pairing)
                        if pairing.isWatchAppInstalled {
                            Text(pairing.lastSyncedAt.map {
                                "Last sync \($0.formatted(date: .abbreviated, time: .shortened))"
                            } ?? "No sync this session")
                                .publicText(PublicTextStyle(12.5, tabular: true, color: PublicColor.muted))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if pairing.isWatchAppInstalled {
                        Button("Sync") { station.watchBridge.syncNow() }
                            .buttonStyle(AccountKeyStyle(kind: .metal))
                    }
                }
                .padding(.vertical, 11)
            }
        }
    }

    private func watchStatusLine(_ pairing: WatchPairingState) -> some View {
        let lamp: AccountBoard.Lamp = if !pairing.isPaired {
            .off
        } else if pairing.isWatchAppInstalled {
            .green
        } else {
            .amber
        }
        let label = if !pairing.isPaired {
            "No paired Watch"
        } else if pairing.isWatchAppInstalled {
            "Paired · app installed"
        } else {
            "Paired · app not installed"
        }
        return SettingsLampNote(lamp: lamp, text: label)
    }

    @ViewBuilder private var about: some View {
        SettingsSection("About & legal")
        SettingsWell {
            SettingsLinkRow(title: "Privacy", destination: SettingsBoard.privacyURL)
            SettingsLinkRow(title: "Support", destination: SettingsBoard.supportURL)
            SettingsLinkRow(title: "Open source (GPLv3)", destination: SettingsBoard.sourceURL)
            SettingsLinkRow(title: "Third-party notices", destination: SettingsBoard.noticesURL)
            if let diagnostics = station.diagnosticExport {
                ShareLink(item: diagnostics) {
                    SettingsRowLabel(title: "Export diagnostics", symbol: "square.and.arrow.up", symbolSize: 16)
                }
                .buttonStyle(.plain)
            }
        }
        VStack(alignment: .leading, spacing: 4) {
            Text("Version \(SettingsBoard.version)")
                .publicText(PublicTextStyle(12.5, .semibold, tabular: true, color: PublicColor.muted))
            Text(SettingsBoard.disclaimer)
                .publicText(PublicTextStyle(12.5, color: PublicColor.muted))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(EdgeInsets(top: 8, leading: 4, bottom: 0, trailing: 4))
    }

    #if DEBUG || TESTFLIGHT
    @ViewBuilder private var developer: some View {
        SettingsSection("Developer")
        SettingsWell {
            SettingsActionRow(title: "Ceremony Lab", symbol: "chevron.right", symbolSize: 13) {
                if let openCeremonyLab {
                    openCeremonyLab()
                } else {
                    showsCeremonyLab = true
                }
            }
        }
        SettingsFooter("Replay ceremonies with sample data.")
    }
    #endif
}
