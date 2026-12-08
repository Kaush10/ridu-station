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
    @Binding var exporting: Bool
    @Binding var importing: Bool
    @Environment(PublicStation.self) private var station
    @State private var file: PublicBackupFile?
    @State private var presentsExporter = false
    @State private var runningImport = false
    @State private var saved = 0
    @State private var replaces = 0

    func body(content: Content) -> some View {
        content
            .onChange(of: exporting) { _, wants in
                guard wants else { return }
                exporting = false
                Task {
                    do {
                        file = try await station.backupFile()
                        presentsExporter = true
                    } catch {
                        station.backupExportIssue = .encoding
                    }
                }
            }
            .fileExporter(isPresented: $presentsExporter, document: file.map { PublicBackupDocument(data: $0.data) },
                          contentType: .stationPublicBackup, defaultFilename: file.map(Self.baseName)) { result in
                guard let file else { return }
                guard case .success(let url) = result else {
                    station.backupExportIssue = .files
                    return
                }
                saved += 1
                Task { await station.recordExport(file, to: url) }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: PublicBackupDocument.readableContentTypes) { result in
                guard case .success(let url) = result else { return }
                Task { await station.readBackup(at: url) }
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
            .sensoryFeedback(PublicHaptics.success, trigger: station.backupImport) { _, now in
                if case .imported = now { true } else { false }
            }
    }

    /// The exporter adds the type's extension itself.
    private static func baseName(_ file: PublicBackupFile) -> String {
        file.fileName.hasSuffix(".json") ? String(file.fileName.dropLast(5)) : file.fileName
    }

    private func importBackup(_ mode: PublicBackupCodec.ImportMode) {
        runningImport = true
        Task {
            await station.importBackup(mode)
            runningImport = false
        }
    }

    private var confirming: Binding<Bool> {
        Binding(get: { if !runningImport, case .confirm = station.backupImport { true } else { false } },
                set: { if !$0, !runningImport, case .confirm = station.backupImport { station.dismissBackupImport() } })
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
