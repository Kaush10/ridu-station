import Foundation
import StationCore

public struct AccountBoard: Hashable, Sendable {
    public enum Lamp: Hashable, Sendable {
        case green, amber, red, off
    }

    public enum Action: Hashable, Sendable {
        case refreshHoYoLAB, signIn, verify, retry, refreshShowcase

        public var label: String {
            switch self {
            case .refreshHoYoLAB, .refreshShowcase: "Refresh"
            case .signIn: "Sign in"
            case .verify: "Verify"
            case .retry: "Try again"
            }
        }

        public var isLit: Bool { self == .signIn || self == .verify }
    }

    public struct Status: Hashable, Sendable {
        public let lamp: Lamp
        public let detail: String
    }

    public struct Source: Hashable, Sendable {
        public let title: String
        public let status: Status
        public let action: Action?
        public let isEnabled: Bool
    }

    public struct Figure: Hashable, Sendable {
        public let value: String
        public let label: String
    }

    public struct Header: Hashable, Sendable {
        public let title: String
        public let uidLine: String
        public let monogram: String
    }

    public struct Proxy: Hashable, Sendable, Identifiable {
        public let uid: GameUID
        public let title: String
        public let detail: String
        public let isSelected: Bool
        public var id: GameUID { uid }
    }

    public struct Proxies: Hashable, Sendable {
        public let detail: String
        public let value: String
        public let options: [Proxy]
    }

    public struct Holdings: Hashable, Sendable {
        public let detail: String?
        public let figures: [Figure]
        public let note: String?
    }

    public enum Notify: Hashable, Sendable, CaseIterable {
        case batteryBeforeCap, endgameClosing, doubleDrops, liveActivity
    }

    public struct NotifyRow: Hashable, Sendable, Identifiable {
        public let kind: Notify
        public let title: String
        public let detail: String
        public let isOn: Bool
        public let isEnabled: Bool
        public var id: Notify { kind }
    }

    public struct Compliance: Hashable, Sendable {
        public let disclaimer: String
        public let licenseTitle: String
        public let licenseDetail: String
        public let sourceURL: URL
        public let privacyTitle: String
        public let privacyDetail: String
        public let privacyURL: URL
        public let noticesURL: URL

        public static let riduStation = Compliance(
            disclaimer: "Ridu Station is an unofficial fan-made companion for Zenless Zone Zero. Not affiliated with, "
                + "endorsed by, or connected to HoYoverse or COGNOSPHERE. Game names and trademarks belong to their respective owners.",
            licenseTitle: "Open-source (GPLv3)",
            licenseDetail: "Kaush10/ridu-station · GNU General Public License v3.0",
            sourceURL: URL(string: "https://github.com/Kaush10/ridu-station")!,
            privacyTitle: "Privacy",
            privacyDetail: "No analytics or tracking. HoYoLAB sessions stay in your device Keychain and are never exported in backups.",
            privacyURL: URL(string: "https://github.com/Kaush10/ridu-station/blob/main/PRIVACY.md")!,
            noticesURL: URL(string: "https://github.com/Kaush10/ridu-station/blob/main/THIRD_PARTY_NOTICES.md")!
        )
    }

    public let coldStart: Bool
    public let isOffline: Bool
    public let region: ServerRegion
    public let canChooseServerRegion: Bool
    public let canImportBackup: Bool
    public let header: Header?
    public let wells: [Figure]
    public let hoyolab: Source?
    public let isChroniclePrivate: Bool
    public let enka: Source?
    public let proxies: Proxies?
    public let archive: Holdings
    public let backup: Status
    public let notify: [NotifyRow]
    public let doubleDropsNotify: NotifyRow
    public let alertsSystemDisabled: Bool
    public let liveActivitySystemAllowed: Bool
    public let notifyNote: String?
    public var showsOpenSettingsLink: Bool { alertsSystemDisabled || !liveActivitySystemAllowed }
    public let canSignOut: Bool
    public let backupSheet: BackupSheet
    public let compliance: Compliance

    public struct BackupSheet: Hashable, Sendable {
        public let place: String
        public let status: Status
        public let cloudKit: String?
        public let contents: [Figure]
        public let file: String
    }

    public struct Counts: Hashable, Sendable {
        public let cycles: Int
        public let snapshots: Int
        public let pulls: Int

        public init(_ archive: PublicArchive) {
            let uids = archive.profiles.all.map(\.uid)
            cycles = uids.reduce(0) {
                $0 + archive.endgame.shiyuCycles(of: $1).count + archive.endgame.assaultCycles(of: $1).count
            }
            snapshots = uids.reduce(0) { total, uid in
                total + archive.builds.agents(for: uid).reduce(0) { $0 + archive.builds.snapshots(of: $1, for: uid).count }
            }
            pulls = uids.reduce(0) { $0 + archive.pulls.history(of: $1).records.count }
        }

        public var figures: [Figure] {
            [Figure(value: TodayFormat.number(cycles), label: "Endgame cycles"),
             Figure(value: TodayFormat.number(snapshots), label: "Build snapshots"),
             Figure(value: TodayFormat.number(pulls), label: "Pulls")]
        }
    }

    public init(_ inputs: PublicInputs, liveActivitySystemAllowed: Bool = true) {
        let format = AccountFormat(now: inputs.now)
        coldStart = inputs.account == .none
        isOffline = inputs.isOffline
        region = inputs.region
        canChooseServerRegion = inputs.account == .none
        canImportBackup = true
        let role = inputs.account.role
        header = role.map {
            Header(title: $0.level > 0 ? "Inter-Knot Lv \($0.level)" : $0.nickname,
                   uidLine: EventsFormat.uidLine($0.uid, region: $0.region),
                   monogram: String($0.nickname.prefix(1)).uppercased())
        }
        wells = inputs.stats.map {
            [Figure(value: TodayFormat.number($0.activeDays), label: "Days"),
             Figure(value: TodayFormat.number($0.agentsOwned), label: "Agents"),
             Figure(value: TodayFormat.number($0.bangboosOwned), label: "Bangboos"),
             Figure(value: TodayFormat.number($0.achievements), label: "Awards")]
        } ?? []
        hoyolab = role.map { _ in Self.hoyolab(inputs, format: format) }
        if case .hoyolab = inputs.account, case .paused(.chroniclePrivate, _) = inputs.gate {
            isChroniclePrivate = true
        } else {
            isChroniclePrivate = false
        }
        enka = role.map { _ in Self.enka(inputs, format: format) }
        proxies = role.map { Self.proxies(inputs.archive.profiles, selected: $0.uid) }
        archive = Self.archive(inputs)
        backup = Self.backup(inputs.backup.lastExport, format: format)
        let rows = Self.notify(inputs, format: format, liveActivitySystemAllowed: liveActivitySystemAllowed)
        notify = rows
        doubleDropsNotify = rows.first { $0.kind == .doubleDrops }
            ?? NotifyRow(kind: .doubleDrops, title: "Double drops", detail: "When a 2× window opens",
                         isOn: inputs.notify.doubleDrops, isEnabled: inputs.notifyPermission != .denied)
        alertsSystemDisabled = inputs.notifyPermission == .denied
        self.liveActivitySystemAllowed = liveActivitySystemAllowed
        switch (alertsSystemDisabled, liveActivitySystemAllowed) {
        case (true, false):
            notifyNote = "Notifications and Live Activities are off for this app in iOS Settings."
        case (true, true):
            notifyNote = "Alerts are off for this app in iOS Settings."
        case (false, false):
            notifyNote = "Live Activities are off for this app in iOS Settings."
        case (false, true):
            notifyNote = nil
        }
        canSignOut = inputs.account.isLinked
        backupSheet = Self.backupSheet(inputs, format: format,
                                       contents: archive.figures + [Self.pullPlanner(inputs)].compactMap(\.self))
        compliance = .riduStation
    }

    static func hoyolab(_ inputs: PublicInputs, format: AccountFormat) -> Source {
        let read = inputs.today.map { " · read \(format.readTime($0.readAt))" } ?? ""
        func source(_ lamp: Lamp, _ detail: String, _ action: Action?, enabled: Bool = true) -> Source {
            Source(title: "HoYoLAB", status: Status(lamp: lamp, detail: detail), action: action,
                   isEnabled: enabled && !(inputs.isOffline && action == .refreshHoYoLAB))
        }
        guard case .hoyolab = inputs.account else {
            let linked = inputs.archive.profiles.selected?.linkedAccount != nil
            return source(.off, linked ? "Signed out" + read : "Not signed in", .signIn, enabled: !inputs.isOffline)
        }
        if inputs.isReading { return source(.green, "Reading…", .refreshHoYoLAB, enabled: false) }
        switch inputs.gate {
        case .open:
            return source(.green, "Signed in" + read, .refreshHoYoLAB)
        case .paused(.sessionExpired, _):
            return source(.amber, "Session expired" + read, .signIn, enabled: !inputs.isOffline)
        case .paused(.chroniclePrivate, _):
            return source(.amber, "Battle Chronicle private" + read, .retry)
        case .paused:
            return source(.amber, "Verify in HoYoLAB" + read, .verify, enabled: !inputs.isOffline)
        case .retryLater(.offline, _):
            return source(.red, "Offline" + read, .refreshHoYoLAB)
        case .retryLater(.maintenance, let at):
            return source(.amber, "Maintenance · back about \(format.time(at))", .refreshHoYoLAB, enabled: false)
        case .retryLater(_, let at):
            return source(.amber, "Unavailable · trying again \(format.time(at))", .refreshHoYoLAB, enabled: false)
        }
    }

    static func enka(_ inputs: PublicInputs, format: AccountFormat) -> Source {
        let showcase = inputs.roster?.showcase
        let reads = inputs.agentReads
        let cached = showcase.map { inputs.now < $0.refreshesAt } ?? false
        let enabled = !inputs.isOffline && !reads.isReading && !cached
        let status: Status
        if reads.isReading {
            status = Status(lamp: .green, detail: "Reading…")
        } else if let error = reads.showcaseError, let tried = reads.showcaseTriedAt,
                  showcase.map({ tried > $0.readAt }) ?? true {
            status = Status(lamp: error == .offline ? .red : .amber, detail: Self.enkaProblem(error))
        } else if let showcase {
            let builds = showcase.agents.count
            status = Status(lamp: .green, detail: "\(builds) showcase \(builds == 1 ? "build" : "builds") · read "
                                                + format.ago(showcase.readAt))
        } else {
            status = Status(lamp: .off, detail: "Not read yet")
        }
        return Source(title: "Enka showcase", status: status, action: .refreshShowcase, isEnabled: enabled)
    }

    static func enkaProblem(_ error: EnkaError) -> String {
        switch error {
        case .playerNotFound, .invalidUID: "No showcase for this UID"
        case .unavailable: "Enka is updating"
        case .rateLimited: "Enka is busy"
        case .offline: "Offline"
        default: "Couldn't read Enka"
        }
    }

    static func proxies(_ profiles: PublicProfiles, selected: GameUID) -> Proxies {
        let all = profiles.all
        return Proxies(detail: "\(all.count) \(all.count == 1 ? "UID" : "UIDs") on this phone",
                       value: EventsFormat.maskedUID(selected),
                       options: all.map {
                           Proxy(uid: $0.uid,
                                 title: "\(EventsFormat.maskedUID($0.uid)) · \(EventsFormat.regionName($0.role.region))",
                                 detail: EventsFormat.uidLine($0.uid, region: $0.role.region),
                                 isSelected: $0.uid == selected)
                       })
    }

    static func archive(_ inputs: PublicInputs) -> Holdings {
        let archive = inputs.archive
        let counts = Counts(archive)
        let since = archive.profiles.all.compactMap { archive.activity.firstObservedDay(of: $0.uid) }.min()
        let detail = [since.map { "since " + TodayFormat.monthDay(of: $0) },
                      inputs.backup.archiveBytes.map(AccountFormat.bytes)].compactMap(\.self)
        return Holdings(detail: detail.isEmpty ? nil : detail.joined(separator: " · "), figures: counts.figures,
                       note: counts.pulls > 0 ? "Pulls kept past HoYoLAB's six-month window." : nil)
    }

    static func pullPlanner(_ inputs: PublicInputs) -> Figure? {
        let context = PullsContext(inputs, engine: GachaProbabilityEngine())
        guard context.planner.wallet != nil || !context.planner.activeGoals.isEmpty else { return nil }
        let budget = PullsForecast.Budget(context)
        let horizon = context.format.day(budget.horizon)
        return Figure(value: "\(TodayFormat.number(budget.byHorizon)) by \(horizon)", label: "Pull Planner")
    }

    static func backupSheet(_ inputs: PublicInputs, format: AccountFormat, contents: [Figure]) -> BackupSheet {
        let record = inputs.backup.lastExport
        let place = switch record?.place {
        case .iCloudDrive(let folder): folder == "iCloud Drive" ? folder : "iCloud Drive › \(folder)"
        case .files(let folder): folder == BackupRecord.Place.onMyPhone ? folder : "Files › \(folder)"
        case .storeBackups: "This phone"
        case nil: "Not backed up yet"
        }
        let status = record.map {
            Status(lamp: .green, detail: format.when($0.at).capitalizedFirst + " · a copy stays on this phone")
        } ?? Status(lamp: .off, detail: "Export once to keep a copy off this phone")
        let cloudKit: String? = inputs.backup.cloudKit == .available ? "On" : nil
        let name = PublicBackupCodec.fileName(exportedAt: inputs.now, timeZone: inputs.region.timeZone)
        return BackupSheet(place: place, status: status, cloudKit: cloudKit, contents: contents,
                           file: ([name] + [inputs.backup.archiveBytes.map(AccountFormat.bytes)].compactMap(\.self))
                               .joined(separator: " · "))
    }

    static func backup(_ record: BackupRecord?, format: AccountFormat) -> Status {
        guard let record else { return Status(lamp: .off, detail: "Never exported") }
        return Status(lamp: .green, detail: "\(AccountFormat.place(record.place)) · \(format.when(record.at))")
    }

    static func notify(_ inputs: PublicInputs, format: AccountFormat, liveActivitySystemAllowed: Bool = true) -> [NotifyRow] {
        let settings = inputs.notify
        let alerts = inputs.notifyPermission != .denied
        let battery: String
        if let (charge, at) = PublicNotifyPlan.battery(inputs.today, now: inputs.now) {
            battery = "At \(charge) · \(format.when(at))"
        } else if let reading = inputs.today?.battery {
            battery = "At \(reading.max - PublicNotifyPlan.batteryLead) · battery is full"
        } else {
            battery = "Needs a HoYoLAB read"
        }
        let drops = PublicNotifyPlan.nextDoubleDrop(inputs).map {
            " · next " + TodayFormat(zone: inputs.region.timeZone).weekdayMonthDay($0.starts)
        } ?? ""
        return [
            NotifyRow(kind: .batteryBeforeCap, title: "Battery before cap", detail: battery,
                      isOn: settings.batteryBeforeCap, isEnabled: alerts),
            NotifyRow(kind: .endgameClosing, title: "Endgame closing", detail: "24 h before Shiyu or Deadly Assault ends",
                      isOn: settings.endgameClosing, isEnabled: alerts),
            NotifyRow(kind: .doubleDrops, title: "Double drops", detail: "When a 2× window opens" + drops,
                      isOn: settings.doubleDrops, isEnabled: alerts),
            NotifyRow(kind: .liveActivity, title: "Live Activity",
                      detail: liveActivitySystemAllowed ? "Battery and endgame clocks on the Lock Screen"
                                                        : "Off for this app in iOS Settings",
                      isOn: settings.liveActivity, isEnabled: liveActivitySystemAllowed),
        ]
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

extension PublicInputs {
    public var isOffline: Bool {
        if case .retryLater(.offline, _) = gate { return true }
        return events?.origin == .bundled(fallbackFrom: .offline)
    }
}

extension PublicNotifySettings {
    public subscript(kind: AccountBoard.Notify) -> Bool {
        get {
            switch kind {
            case .batteryBeforeCap: batteryBeforeCap
            case .endgameClosing: endgameClosing
            case .doubleDrops: doubleDrops
            case .liveActivity: liveActivity
            }
        }
        set {
            switch kind {
            case .batteryBeforeCap: batteryBeforeCap = newValue
            case .endgameClosing: endgameClosing = newValue
            case .doubleDrops: doubleDrops = newValue
            case .liveActivity: liveActivity = newValue
            }
        }
    }
}

struct AccountFormat {
    let now: Date
    private let format = TodayFormat()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = NSTimeZone.default
        return calendar
    }()

    func time(_ date: Date) -> String { format.time(date) }

    func readTime(_ date: Date) -> String {
        calendar.isDate(date, inSameDayAs: now) ? format.time(date) : format.monthDay(date)
    }

    func when(_ date: Date) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "today " + format.time(date) }
        return abs(date.timeIntervalSince(now)) < 6 * 86_400 ? format.weekdayTime(date) : format.monthDay(date)
    }

    func ago(_ date: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(date)) / 60)
        if minutes < 1 { return "just now" }
        if minutes < 60 { return "\(minutes) min ago" }
        return minutes < 24 * 60 ? "\(minutes / 60) h ago" : format.monthDay(date)
    }

    static func bytes(_ count: Int) -> String {
        switch count {
        case ..<1_000: "\(count) bytes"
        case ..<1_000_000: "\(count / 1_000) KB"
        default: String(format: "%.1f MB", Double(count) / 1_000_000)
        }
    }

    static func place(_ place: BackupRecord.Place) -> String {
        switch place {
        case .iCloudDrive: "iCloud Drive"
        case .files(let folder): folder == BackupRecord.Place.onMyPhone ? folder : "Files"
        case .storeBackups: "This phone"
        }
    }
}
