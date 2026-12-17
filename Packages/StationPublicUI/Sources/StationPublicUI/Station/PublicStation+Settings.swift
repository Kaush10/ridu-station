import Foundation
import Observation
import StationCore
import StationDesignKit

nonisolated public struct PublicBackupFacts: Hashable, Sendable {
    public var lastExport: BackupRecord?
    public var archiveBytes: Int?
    public var cloudKit: BackupAvailability
    public var companionCacheBytes: Int?
    public var imageCacheBytes: Int?

    public init(lastExport: BackupRecord? = nil, archiveBytes: Int? = nil,
                cloudKit: BackupAvailability = .unavailable(.entitlementMissing),
                companionCacheBytes: Int? = nil, imageCacheBytes: Int? = nil) {
        self.lastExport = lastExport
        self.archiveBytes = archiveBytes
        self.cloudKit = cloudKit
        self.companionCacheBytes = companionCacheBytes
        self.imageCacheBytes = imageCacheBytes
    }
}

nonisolated public enum PublicBackupImport: Equatable, Sendable {
    case idle
    case confirm(PublicBackup, fileName: String)
    case failed(PublicBackupError, fileName: String)
    case saveFailed
    case imported(PublicBackupCodec.ImportMode)
}

nonisolated public enum PublicBackupExportIssue: Equatable, Sendable {
    case encoding, files, phoneCopy, history
}

extension PublicStation {
    nonisolated static let keptPhoneBackups = 7

    func startNotifications() {
        Task { [weak self] in
            let plans = Observations<[PublicNotification]?, Never>.untilFinished { [weak self] in
                guard let self else { return .finish }
                return switch notifyPermission {
                // iOS hasn't answered. An empty plan would cancel the alerts it still holds from the last launch.
                case .unknown: .next(nil)
                case .allowed: .next(PublicNotifyPlan.requests(inputs))
                case .denied: .next([])
                }
            }
            for await case let plan? in plans {
                await self?.schedule(plan)
            }
        }
    }

    private func schedule(_ plan: [PublicNotification]) async {
        guard plan != scheduledNotifications else { return }
        scheduledNotifications = plan
        await services.notifier.replace(with: plan)
    }

    /// Refreshes OS-level notification and Live Activity authorization states (e.g. on foreground resume).
    public func refreshSystemPermissions() async {
        notifyPermission = await services.notifier.permission()
        liveActivitySystemAllowed = services.liveActivitiesAllowed()
    }

    func loadSettings() async {
        await openArchiveIfNeeded()
        async let permissions: Void = refreshSystemPermissions()
        async let backup: Void = loadBackupFacts()
        let diagnostics = try? await services.diagnostics.export(.text)
        if !Task.isCancelled { diagnosticExport = diagnostics }
        _ = await (permissions, backup)
    }

    var settingsBoard: SettingsBoard {
        SettingsBoard(notify: inputs.notify, notifyPermission: notifyPermission,
                      liveActivitiesAllowed: liveActivitySystemAllowed, backup: backupFacts,
                      counts: SettingsBoard.BackupCounts(inputs.archive),
                      guestRegion: inputs.account == .none ? inputs.fallbackRegion : nil)
    }

    /// Persists the guest's manual Server Region choice and reloads region-dependent feeds when no Proxy is linked.
    public func setFallbackRegion(_ region: ServerRegion) async {
        guard region != inputs.fallbackRegion else { return }
        inputs.fallbackRegion = region
        services.saveFallbackRegion(region)
        guard inputs.account == .none else { return }
        regionRevision = UUID()
        assaultBriefsTask?.cancel()
        assaultBriefsTask = nil
        inputs.companion.isLoadingCycle = false
        inputs.companion.recentAssaultBriefs = []
        inputs.companion.currentAssaultBrief = nil
        inputs.banners = nil
        await refresh()
    }

    func loadBackupFacts() async {
        backupFacts = await Self.backupFacts(in: services.storeFolder, cache: services.companionCacheDirectory,
                                           cloudKit: services.cloudKit)
    }

    @concurrent nonisolated private static func backupFacts(in folder: URL, cache: URL, cloudKit: CloudKitBackupAdapter.Capability) async
        -> PublicBackupFacts {
        let archive = folder.appending(path: StationPublicStore.archiveFileName)
        let size = (try? FileManager.default.attributesOfItem(atPath: archive.path()))?[.size] as? NSNumber
        let ledger = DocumentExportBackupAdapter(storeFolder: folder)
        return PublicBackupFacts(lastExport: try? await ledger.lastBackup(), archiveBytes: size?.intValue,
                                 cloudKit: CloudKitBackupAdapter(capability: cloudKit).availability,
                                 companionCacheBytes: Self.diskBytes(in: cache),
                                 imageCacheBytes: Self.diskBytes(in: PublicImageCache.defaultDirectory))
    }

    nonisolated private static func diskBytes(in directory: URL) -> Int? {
        guard FileManager.default.fileExists(atPath: directory.path()) else { return 0 }
        guard let entries = FileManager.default.enumerator(at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) else { return nil }
        var bytes = 0
        for case let url as URL in entries {
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]) else { continue }
            if values.isRegularFile == true { bytes += values.fileSize ?? 0 }
        }
        return bytes
    }

    func setNotification(_ row: SettingsBoard.Notification, enabled: Bool) async {
        guard settingsBoard.canChange(row) else { return }
        var settings = inputs.notify
        settings[keyPath: row.preference] = enabled
        await setNotify(settings)
    }

    /// Turning on the first alert asks iOS; a refusal turns the alerts back off and keeps the Live Activity setting.
    public func setNotify(_ settings: PublicNotifySettings) async {
        let asks = settings.wantsAlerts && !inputs.notify.wantsAlerts
        inputs.notify = settings
        if asks, notifyPermission != .allowed {
            notifyPermission = await services.notifier.requestPermission()
        }
        if notifyPermission == .denied {
            inputs.notify = PublicNotifySettings(liveActivity: inputs.notify.liveActivity)
        }
        services.saveNotify(inputs.notify)
    }

    public func backupFile() async throws(PublicBackupError) -> PublicBackupFile {
        await openArchiveIfNeeded()
        guard store != nil else { throw .unreadable }
        return try await Self.encodeBackup(inputs.archive, at: services.now(), timeZone: .current)
    }

    @concurrent nonisolated private static func encodeBackup(_ archive: PublicArchive, at time: Date,
                                                              timeZone: TimeZone) async throws(PublicBackupError) -> PublicBackupFile {
        try PublicBackupCodec.export(archive, exportedAt: time, timeZone: timeZone)
    }

    /// The exporter wrote `file` to `url`; the ledger remembers where, and a copy stays in the app's Backups folder.
    public func recordExport(_ file: PublicBackupFile, to url: URL) async {
        backupExportIssue = await Self.saveExport(file, to: url, in: services.storeFolder, at: services.now())
        await loadBackupFacts()
    }

    @concurrent nonisolated private static func saveExport(_ file: PublicBackupFile, to url: URL, in folder: URL,
                                                           at time: Date) async -> PublicBackupExportIssue? {
        let ledger = DocumentExportBackupAdapter(storeFolder: folder)
        let history = try? ledger.recordExport(of: file, to: url, at: time)
        if history == nil { StationLog.record(.store(.backupHistoryWriteFailed)) }
        if let phone = LocalFolderBackupAdapter(storeFolder: folder, keep: keptPhoneBackups) {
            do {
                _ = try await phone.deliver(file)
            } catch {
                StationLog.record(.store(.backupCopyWriteFailed))
                return .phoneCopy
            }
        }
        return history == nil ? .history : nil
    }

    public func readBackup(at url: URL) async {
        let revision = UUID()
        backupReadRevision = revision
        backupImport = .idle
        let result = await Self.decodeBackup(at: url)
        if backupReadRevision == revision { backupImport = result }
    }

    @concurrent nonisolated private static func decodeBackup(at url: URL) async -> PublicBackupImport {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent
        guard let data = try? Data(contentsOf: url) else { return .failed(.unreadable, fileName: name) }
        do {
            return .confirm(try PublicBackupCodec.decode(data), fileName: name)
        } catch {
            return .failed(error, fileName: name)
        }
    }

    public func importBackup(_ mode: PublicBackupCodec.ImportMode) async {
        guard !isChangingAccount, case .confirm(let backup, _) = backupImport else { return }
        isChangingAccount = true
        let revision = backupReadRevision
        let saved = await write { $0 = PublicBackupCodec.applying(backup, to: $0, mode: mode) }
        isChangingAccount = false
        guard saved else {
            if backupReadRevision == revision { backupImport = .saveFailed }
            return
        }
        quarantinedArchive = nil
        admit()
        watchBridge.syncSelection()
        await publishWidgetFacts()
        if backupReadRevision == revision { backupImport = .imported(mode) }
        await loadBackupFacts()
    }

    public func dismissBackupImport() {
        backupReadRevision = UUID()
        backupImport = .idle
    }
}
