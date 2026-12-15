import StationCore
import StationDesignKit
import SwiftUI
import UniformTypeIdentifiers

nonisolated extension UTType {
    /// Declared in the host's Info.plist (`UTExportedTypeDeclarations`); a JSON file to everything else.
    static let stationPublicBackup = UTType(exportedAs: PublicBackupCodec.contentTypeIdentifier, conformingTo: .json)
}

nonisolated struct PublicBackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.stationPublicBackup, .json]
    static let writableContentTypes: [UTType] = [.stationPublicBackup]

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

extension View {
    func backupTransfer(exporting: Binding<Bool>, importing: Binding<Bool>) -> some View {
        modifier(BackupTransfer(exporting: exporting, importing: importing))
    }
}

private struct BackupTransfer: ViewModifier {
    private enum Activity: String {
        case preparing = "Preparing backup…"
        case recording = "Saving backup history…"
        case reading = "Reading backup…"
        case importing = "Importing backup…"
    }

    @Binding var exporting: Bool
    @Binding var importing: Bool
    @Environment(PublicStation.self) private var station
    @State private var file: PublicBackupFile?
    @State private var presentsExporter = false
    @State private var activity: Activity?
    @State private var failures = 0
    @State private var fileReadFailed = false
    @State private var saved = 0
    @State private var replaces = 0

    func body(content: Content) -> some View {
        content
            .disabled(activity != nil)
            .safeAreaInset(edge: .bottom) {
                if let activity {
                    HStack(spacing: 8) {
                        PublicLoadingIndicator(activity.rawValue).accessibilityHidden(true)
                        Text(activity.rawValue).publicText(PublicType.rowTitle)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .publicSurface(.drawerPill())
                    .padding(.bottom, 8)
                }
            }
            .onChange(of: exporting) { _, wants in
                guard wants else { return }
                exporting = false
                guard activity == nil else { return }
                activity = .preparing
                Task {
                    defer { activity = nil }
                    do {
                        file = try await station.backupFile()
                        presentsExporter = true
                    } catch {
                        station.backupExportIssue = .encoding
                        failures += 1
                    }
                }
            }
            .fileExporter(isPresented: $presentsExporter, document: file.map { PublicBackupDocument(data: $0.data) },
                          contentType: .stationPublicBackup, defaultFilename: file.map(Self.baseName)) { result in
                guard let file else { return }
                guard case .success(let url) = result else {
                    if case .failure(let error as CocoaError) = result, error.code == .userCancelled { return }
                    station.backupExportIssue = .files
                    failures += 1
                    return
                }
                activity = .recording
                Task {
                    await station.recordExport(file, to: url)
                    activity = nil
                    if station.backupExportIssue == nil { saved += 1 } else { failures += 1 }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: PublicBackupDocument.readableContentTypes) { result in
                guard case .success(let url) = result else {
                    if case .failure(let error as CocoaError) = result, error.code == .userCancelled { return }
                    fileReadFailed = true
                    failures += 1
                    return
                }
                activity = .reading
                Task {
                    await station.readBackup(at: url)
                    activity = nil
                    if case .failed = station.backupImport { failures += 1 }
                }
            }
            .confirmationDialog("Import this backup?", isPresented: confirming, titleVisibility: .visible) {
                Button("Merge") { importBackup(.merge) }
                Button("Replace", role: .destructive) {
                    replaces += 1
                    importBackup(.replace)
                }
                Button("Cancel", role: .cancel) { station.dismissBackupImport() }
            } message: {
                Text(confirmMessage)
            }
            .alert("Couldn’t open the backup", isPresented: $fileReadFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Choose a file that’s available on this device and try again.")
            }
            .alert(failureTitle, isPresented: failing) {
                Button("OK", role: .cancel) { station.dismissBackupImport() }
            } message: {
                Text(failureMessage)
            }
            .alert("Backup export", isPresented: exportFailed) {
                Button("OK", role: .cancel) { station.backupExportIssue = nil }
            } message: {
                Text(exportFailureMessage)
            }
            .sensoryFeedback(PublicHaptics.success, trigger: saved)
            .sensoryFeedback(PublicHaptics.warning, trigger: replaces)
            .sensoryFeedback(PublicHaptics.failure, trigger: failures)
    }

    /// The exporter adds the type's extension itself.
    private static func baseName(_ file: PublicBackupFile) -> String {
        file.fileName.hasSuffix(".json") ? String(file.fileName.dropLast(5)) : file.fileName
    }

    private func importBackup(_ mode: PublicBackupCodec.ImportMode) {
        guard activity == nil else { return }
        activity = .importing
        Task {
            await station.importBackup(mode)
            activity = nil
            switch station.backupImport {
            case .imported:
                saved += 1
                StationSound.play(.latch)
            case .saveFailed:
                failures += 1
                StationSound.play(.softError)
            default: break
            }
        }
    }

    private var confirming: Binding<Bool> {
        Binding(get: { if activity == nil, case .confirm = station.backupImport { true } else { false } },
                set: { if !$0, activity == nil, case .confirm = station.backupImport { station.dismissBackupImport() } })
    }

    private var failing: Binding<Bool> {
        Binding(get: {
            switch station.backupImport {
            case .failed, .saveFailed: return true
            default: return false
            }
        },
                set: { if !$0 { station.dismissBackupImport() } })
    }

    private var exportFailed: Binding<Bool> {
        Binding(get: { station.backupExportIssue != nil },
                set: { if !$0 { station.backupExportIssue = nil } })
    }

    private var exportFailureMessage: String {
        switch station.backupExportIssue {
        case .encoding: "Ridu Station couldn't prepare your backup. Try exporting again."
        case .files: "Files couldn't save your backup. Try another location."
        case .phoneCopy: "Files saved your backup. Ridu Station couldn't keep an extra copy on this device."
        case .history: "Files saved your backup. Ridu Station couldn't update your backup history."
        case nil: ""
        }
    }

    private var confirmMessage: String {
        guard case .confirm(let backup, _) = station.backupImport else { return "" }
        let counts = SettingsBoard.BackupCounts(backup.archive)
        return "\(TodayFormat.number(counts.cycles)) endgame cycles, \(TodayFormat.number(counts.snapshots)) build "
            + "snapshots and \(TodayFormat.number(counts.pulls)) pulls, from \(backup.exportedAt.formatted(date: .abbreviated, time: .shortened)). "
            + "Merge keeps everything here and adds what's new. Replace keeps only what's in the backup."
    }

    private var failureTitle: String {
        if station.backupImport == .saveFailed { return "Couldn't import the backup" }
        guard case .failed(let error, _) = station.backupImport else { return "" }
        if case .newerSchema = error { return "This backup is from a newer version" }
        return "That isn't a Ridu Station backup"
    }

    private var failureMessage: String {
        if station.backupImport == .saveFailed { return "Ridu Station couldn't save the archive. Try importing again." }
        guard case .failed(let error, let name) = station.backupImport else { return "" }
        if case .newerSchema = error { return "Update Ridu Station, then import \(name) again." }
        return "\(name) couldn't be read as a backup. Nothing changed."
    }
}
