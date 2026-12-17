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
    @State private var showingActivities = false
    @State private var showingData = false
    @State private var showingAbout = false
    #if os(iOS)
    #if RIDU_PAID_PASS && !RIDU_LOCAL_ICONS
    @State private var showingStore = false
    #endif
    @AppStorage(StationSound.enabledKey) private var soundEffects = StationSound.enabledByDefault
    #endif
    #if DEBUG || TESTFLIGHT
    @State private var showsCeremonyLab = false
    #endif

    var body: some View {
        let board = station.settingsBoard
        StationDrawer(.workspace, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                SettingsHeader(title: "Settings")
                #if os(iOS)
                SettingsWell {
                    WidgetSettings()
                    #if RIDU_PAID_PASS
                    #if !RIDU_LOCAL_ICONS
                    SettingsDestination(symbol: "ticket", title: "Ridu Store") { showingStore = true }
                        .sheet(isPresented: $showingStore) { RiduStore() }
                    #endif
                    StationIconRow()
                    #endif
                    WatchSettings()
                    Toggle(isOn: $soundEffects) {
                        SettingsLabel(symbol: "speaker.wave.2", title: "Sound effects")
                    }
                    .tint(PublicColor.actionGreen)
                    .accessibilityIdentifier("public.settings.soundEffects")
                    .accessibilityHint("Muted in Silent Mode or while other audio plays.")
                }
                .padding(.top, 16)
                #endif
                if let region = board.guestRegion { guestRegion(region) }
                SettingsWell {
                    let row = SettingsBoard.Notification.liveActivity
                    SettingsDestination(symbol: row.symbol, title: row.title,
                                        value: board.isEnabled(row) ? "On" : "Off") {
                        showingActivities = true
                    }
                }
                .padding(.top, 18)
                notifications(board)
                SettingsSection("Data & support")
                SettingsWell {
                    SettingsDestination(symbol: "externaldrive", title: "Backup & storage") { showingData = true }
                    archiveWarnings
                    SettingsDestination(symbol: "info.circle", title: "About & support",
                                        value: SettingsBoard.version) { showingAbout = true }
                }
                #if DEBUG || TESTFLIGHT
                developer
                #endif
            }
        }
        .scrollEdgeEffectHidden(true, for: .top)
        .sheet(isPresented: $showingActivities) { LiveActivitySettings() }
        .sheet(isPresented: $showingData) {
            StationDrawer(.workspace, spacing: 0) {
                SettingsHeader(title: "Backup & storage")
                backup(station.settingsBoard)
                storage(station.settingsBoard)
            }
            .backupTransfer(exporting: $exporting, importing: $importing)
            .sensoryFeedback(PublicHaptics.success, trigger: cleared)
        }
        .sheet(isPresented: $showingAbout) {
            StationDrawer(.fitted, spacing: 0) {
                SettingsHeader(title: "About & support")
                about
            }
        }
        .task {
            await station.loadSettings()
            readingStorage = false
        }
        #if DEBUG || TESTFLIGHT
        .sheet(isPresented: $showsCeremonyLab) { CeremonyLab() }
        #endif
        .accessibilityIdentifier("public.settings")
    }

    @ViewBuilder private func notifications(_ board: SettingsBoard) -> some View {
        SettingsSection("Notifications")
        SettingsWell {
            ForEach(SettingsBoard.Notification.allCases.filter { $0 != .liveActivity }) { row in
                Toggle(isOn: Binding(get: { board.isEnabled(row) }, set: { value in
                    Task { await station.setNotification(row, enabled: value) }
                })) {
                    SettingsLabel(symbol: row.symbol, title: row.title, detail: row.detail)
                }
                .tint(PublicColor.actionGreen)
                .disabled(!board.canChange(row))
            }
            #if os(iOS)
            if board.notifyPermission == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                SettingsLinkRow(title: "Allow notifications in Settings", destination: url)
            }
            #endif
        }
    }

    @ViewBuilder private func guestRegion(_ region: ServerRegion) -> some View {
        SettingsWell {
            HStack(spacing: 12) {
                SettingsLabel(symbol: "globe", title: "Guest region")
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
    }

    @ViewBuilder private var archiveWarnings: some View {
        if station.quarantinedArchive != nil {
            SettingsNoticeRow(lamp: .amber,
                              text: "Unreadable archive set aside. Import a JSON backup to restore.")
        }
        if station.writeError != nil {
            SettingsNoticeRow(lamp: .red, text: "Couldn't open or save the archive.")
        }
    }

    @ViewBuilder private func backup(_ board: SettingsBoard) -> some View {
        SettingsSection("Backups")
        SettingsWell {
            archiveWarnings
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
        SettingsFooter("Choose a folder in Files. Ridu Station also saves a local copy.")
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

    @ViewBuilder private var about: some View {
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
        .padding(.top, 16)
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
            SettingsDestination(symbol: "hammer", title: "Ceremony Lab") {
                if let openCeremonyLab {
                    openCeremonyLab()
                } else {
                    showsCeremonyLab = true
                }
            }
        }
    }
    #endif
}

private struct LiveActivitySettings: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("station.live.battery") private var battery = true
    @AppStorage("station.live.endgame") private var endgame = true
    @AppStorage("station.live.bonus") private var bonus = true

    var body: some View {
        let row = SettingsBoard.Notification.liveActivity
        let board = station.settingsBoard
        let enabled = board.isEnabled(row)
        StationDrawer(.workspace, spacing: 0) {
            SettingsHeader(title: row.title)
            SettingsWell {
                Toggle(isOn: Binding(get: { enabled }, set: { value in
                    Task { await station.setNotification(row, enabled: value) }
                })) {
                    SettingsLabel(symbol: row.symbol, title: "Allow Live Activities")
                }
                .disabled(!board.canChange(row))
                .accessibilityIdentifier("public.settings.liveActivities")
                .accessibilityHint(row.detail)
                #if os(iOS)
                if !board.liveActivitiesAllowed, let url = URL(string: UIApplication.openSettingsURLString) {
                    SettingsLinkRow(title: "Allow Live Activities in Settings", destination: url)
                }
                #endif
            }
            .padding(.top, 16)

            SettingsSection("Options")
            SettingsWell {
                Toggle(isOn: $battery) {
                    SettingsLabel(symbol: "bolt.fill", title: "Battery", detail: "Up to 4h before full")
                }
                Toggle(isOn: $bonus) {
                    SettingsLabel(symbol: "gift", title: "Include 2× bonus", detail: "On the battery timer")
                }
                Toggle(isOn: $endgame) {
                    SettingsLabel(symbol: "shield", title: "Endgame", detail: "Last 24h of a cycle")
                }
            }
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.5)
            .animation(PublicMotion.unlessReduced(PublicMotion.headFade, reduceMotion), value: enabled)
        }
        .tint(PublicColor.actionGreen)
    }
}
