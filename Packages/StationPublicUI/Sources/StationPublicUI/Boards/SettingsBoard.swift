import Foundation
import StationCore

struct SettingsBoard: Equatable {
    enum Notification: String, CaseIterable, Identifiable {
        case batteryBeforeCap, endgameClosing, doubleDrops, liveActivity

        var id: Self { self }

        var title: String {
            switch self {
            case .batteryBeforeCap: "Battery charge"
            case .endgameClosing: "Endgame deadline"
            case .doubleDrops: "Double drops"
            case .liveActivity: "Live Activities"
            }
        }

        var symbol: String {
            switch self {
            case .batteryBeforeCap: "bolt.fill"
            case .endgameClosing: "shield"
            case .doubleDrops: "gift"
            case .liveActivity: "waveform"
            }
        }

        var detail: String {
            switch self {
            case .batteryBeforeCap: "20 charges before full"
            case .endgameClosing: "24h before reset"
            case .doubleDrops: "When the event starts"
            case .liveActivity: "Battery and endgame timers on the Lock Screen."
            }
        }

        var preference: WritableKeyPath<PublicNotifySettings, Bool> {
            switch self {
            case .batteryBeforeCap: \.batteryBeforeCap
            case .endgameClosing: \.endgameClosing
            case .doubleDrops: \.doubleDrops
            case .liveActivity: \.liveActivity
            }
        }
    }

    struct BackupCounts: Equatable {
        let cycles: Int
        let snapshots: Int
        let pulls: Int

        init(_ archive: PublicArchive) {
            let uids = archive.profiles.all.map(\.uid)
            cycles = uids.reduce(0) {
                $0 + archive.endgame.shiyuCycles(of: $1).count + archive.endgame.assaultCycles(of: $1).count
            }
            snapshots = uids.reduce(0) { total, uid in
                total + archive.builds.agents(for: uid).reduce(0) { $0 + archive.builds.snapshots(of: $1, for: uid).count }
            }
            pulls = uids.reduce(0) { $0 + archive.pulls.history(of: $1).records.count }
        }
    }

    let notify: PublicNotifySettings
    let notifyPermission: PublicNotifyPermission
    let liveActivitiesAllowed: Bool
    let backup: PublicBackupFacts
    let counts: BackupCounts
    let guestRegion: ServerRegion?

    func canChange(_ notification: Notification) -> Bool {
        notification == .liveActivity ? liveActivitiesAllowed : notifyPermission != .denied
    }

    func isEnabled(_ notification: Notification) -> Bool {
        canChange(notification) && notify[keyPath: notification.preference]
    }

    var needsSystemSettings: Bool { notifyPermission == .denied || !liveActivitiesAllowed }

    var lastBackup: String {
        guard let record = backup.lastExport else { return "Never exported" }
        let place = switch record.place {
        case .iCloudDrive(let folder): folder.isEmpty ? "iCloud Drive" : "iCloud Drive › " + folder
        case .files(let folder): folder == BackupRecord.Place.onMyPhone ? folder : "Files"
        case .storeBackups: "This iPhone"
        }
        return place + " · " + record.at.formatted(date: .abbreviated, time: .shortened)
    }

    var cloudKitStatus: String? {
        backup.cloudKit == .available ? "Available" : nil
    }

    static func bytes(_ count: Int?) -> String {
        guard let count else { return "Unavailable" }
        switch count {
        case ..<1_000: return "\(count) bytes"
        case ..<1_000_000: return "\(count / 1_000) KB"
        default: return String(format: "%.1f MB", Double(count) / 1_000_000)
        }
    }

    static let sourceURL = URL(string: "https://github.com/Kaush10/ridu-station")!
    static let privacyURL = sourceURL.appending(path: "blob/main/PRIVACY.md")
    static let supportURL = sourceURL.appending(path: "issues")
    static let noticesURL = sourceURL.appending(path: "blob/main/THIRD_PARTY_NOTICES.md")
    static let disclaimer = "Ridu Station is an unofficial fan companion for Zenless Zone Zero. "
        + "Game names and trademarks belong to their respective owners."
    static let version: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        if let version, let build { return "\(version) (\(build))" }
        return version ?? "Unavailable"
    }()
}
