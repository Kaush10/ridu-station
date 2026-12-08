import StationCore
import StationDesignKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct SidebarSettingsSheet: View {
    var backupOnly = false
    @Environment(PublicStation.self) private var station
    @Environment(\.scenePhase) private var scenePhase
    @State private var exporting = false
    @State private var importing = false
    #if DEBUG
    @State private var showsCeremonyLab = false
    #endif

    var body: some View {
        let board = station.settingsBoard
        StationModal(title: backupOnly ? "Backup" : "Settings") {
            Form {
                if !backupOnly {
                    notifications(board)
                    if let region = board.guestRegion { guestRegion(region) }
                }
                backup(board)
                storage(board)
                if !backupOnly {
                    watch
                    about
                    #if DEBUG
                    Section("Developer") {
                        Button("Ceremony Lab") { showsCeremonyLab = true }
                    }
                    #endif
                }
            }
            .formStyle(.grouped)
        } principal: {
            EmptyView()
        } leading: {
            EmptyView()
        } trailing: {
            EmptyView()
        } bottom: {
            EmptyView()
        }
        .backupTransfer(exporting: $exporting, importing: $importing)
        .task { await station.loadSettings() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await station.refreshSystemPermissions() } }
        }
        #if DEBUG
        .sheet(isPresented: $showsCeremonyLab) { CeremonyLab() }
        #endif
        .accessibilityIdentifier("public.settings")
    }

    private func notifications(_ board: SettingsBoard) -> some View {
        Section("Notifications") {
            ForEach(SettingsBoard.Notification.allCases) { row in
                Toggle(isOn: Binding(get: { board.notify[keyPath: row.preference] }, set: { value in
                    Task {
                        var settings = station.inputs.notify
                        settings[keyPath: row.preference] = value
                        await station.setNotify(settings)
                    }
                })) {
                    VStack(alignment: .leading) {
                        Text(row.title)
                        Text(row.detail).publicText(PublicType.muted)
                    }
                }
                .disabled(!board.canChange(row))
            }
            LabeledContent("Notification permission", value: board.notificationStatus)
            LabeledContent("Live Activity permission", value: board.liveActivityStatus)
            #if os(iOS)
            if board.notifyPermission == .denied || !board.liveActivitiesAllowed {
                Link("Open iOS Settings", destination: URL(string: UIApplication.openSettingsURLString)!)
            }
            #endif
        }
    }

    private func guestRegion(_ region: ServerRegion) -> some View {
        Section {
            Picker("Guest server region", selection: Binding(get: { region }, set: { region in
                Task { await station.setFallbackRegion(region) }
            })) {
                ForEach(ServerRegion.allCases, id: \.self) { region in
                    Text(EventsFormat.regionName(region)).tag(region)
                }
            }
        } footer: {
            Text("Sets reset times, banners, and events while you browse as a guest.")
        }
    }

    private func backup(_ board: SettingsBoard) -> some View {
        Section {
            if station.quarantinedArchive != nil {
                Text("Unreadable archive set aside. Import a JSON backup to restore your data.")
            }
            if station.writeError != nil { Text("Ridu Station couldn't open or save the archive.") }
            LabeledContent("Last JSON export", value: board.lastBackup)
            LabeledContent("CloudKit sync", value: board.cloudKitStatus)
            LabeledContent("Endgame cycles", value: TodayFormat.number(board.counts.cycles))
            LabeledContent("Build snapshots", value: TodayFormat.number(board.counts.snapshots))
            LabeledContent("Pulls", value: TodayFormat.number(board.counts.pulls))
            Button("Export JSON backup") { exporting = true }
            Button("Import JSON backup") { importing = true }
        } header: {
            Text("Backup & iCloud Drive")
        } footer: {
            Text("Choose a destination in Files, including iCloud Drive when available. The app also keeps a local copy of successful exports.")
        }
    }

    private func storage(_ board: SettingsBoard) -> some View {
        Section("Storage") {
            LabeledContent("Local archive", value: SettingsBoard.bytes(board.backup.archiveBytes))
            LabeledContent("Companion disk cache", value: SettingsBoard.bytes(board.backup.companionCacheBytes))
            LabeledContent("Image disk cache", value: SettingsBoard.bytes(board.backup.imageCacheBytes))
            Button("Clear image memory cache") { Task { await PublicImageCache.shared.clearMemory() } }
        }
    }

    @ViewBuilder private var watch: some View {
        let pairing = station.watchBridge.pairing
        if pairing.isSupported {
            Section("Apple Watch") {
                LabeledContent("Pairing", value: pairing.isPaired ? "Paired" : "No paired Watch")
                if pairing.isPaired {
                    LabeledContent("Watch app", value: pairing.isWatchAppInstalled ? "Installed" : "Not installed")
                }
                if pairing.isWatchAppInstalled {
                    LabeledContent("Last Watch sync", value: pairing.lastSyncedAt.map {
                        $0.formatted(date: .abbreviated, time: .shortened)
                    } ?? "No sync this session")
                    Button("Sync Apple Watch") { station.watchBridge.syncNow() }
                }
            }
        }
    }

    private var about: some View {
        Section {
            LabeledContent("Version", value: SettingsBoard.version)
            Link("Privacy", destination: SettingsBoard.privacyURL)
            Link("Support", destination: SettingsBoard.supportURL)
            Link("Open source (GPLv3)", destination: SettingsBoard.sourceURL)
            Link("Third-party notices", destination: SettingsBoard.noticesURL)
            if let diagnostics = station.diagnosticExport {
                ShareLink("Export diagnostics", item: diagnostics)
            }
        } header: {
            Text("About")
        } footer: {
            Text(SettingsBoard.disclaimer)
        }
    }
}
