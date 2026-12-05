import Foundation
import StationCore
import UserNotifications

/// Saved in UserDefaults on the phone, never in an archive or a backup. `liveActivity` is only stored here; the host's
/// Live Activity driver reads it.
nonisolated public struct PublicNotifySettings: Hashable, Codable, Sendable {
    public var batteryBeforeCap: Bool
    public var endgameClosing: Bool
    public var doubleDrops: Bool
    public var liveActivity: Bool

    public static let key = "StationPublic.notify"

    public init(batteryBeforeCap: Bool = false, endgameClosing: Bool = false, doubleDrops: Bool = false,
                liveActivity: Bool = false) {
        self.batteryBeforeCap = batteryBeforeCap
        self.endgameClosing = endgameClosing
        self.doubleDrops = doubleDrops
        self.liveActivity = liveActivity
    }

    /// Whether any toggle needs iOS to allow alerts.
    public var wantsAlerts: Bool { batteryBeforeCap || endgameClosing || doubleDrops }

    public static func load(from defaults: UserDefaults = .standard) -> PublicNotifySettings {
        guard let data = defaults.data(forKey: key),
              let settings = try? JSONDecoder().decode(PublicNotifySettings.self, from: data) else { return PublicNotifySettings() }
        return settings
    }

    public func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }
}

nonisolated public enum PublicNotifyPermission: Hashable, Sendable {
    case unknown
    case allowed
    case denied
}

nonisolated public struct PublicNotification: Hashable, Sendable {
    public static let prefix = "StationPublic.notify."

    public let id: String
    public let title: String
    public let body: String
    public let fireAt: Date
}

enum PublicNotifyPlan {
    /// "Battery before cap" fires this many charges short of the cap.
    static let batteryLead = 20
    static let endgameLead: TimeInterval = 24 * 3600

    /// The battery alert: at `max - batteryLead`, or at full once that has passed. Nil without a battery read or
    /// once the battery is full.
    static func battery(_ snapshot: TodaySnapshot?, now: Date) -> (charge: Int, at: Date)? {
        guard let battery = snapshot?.battery, battery.max > batteryLead, battery.fullAt > now else { return nil }
        let threshold = battery.max - batteryLead
        let early = battery.fullAt.addingTimeInterval(-Double(batteryLead * BatteryReading.secondsPerCharge))
        return early > now ? (threshold, early) : (battery.max, battery.fullAt)
    }

    static func nextDoubleDrop(_ inputs: PublicInputs) -> (event: GameEvent, starts: Date)? {
        inputs.feedEvents.filter(\.isDoubleDrop)
            .map { ($0, $0.window.interval(on: inputs.region).start) }
            .filter { $0.1 > inputs.now }
            .min { $0.1 < $1.1 }
    }

    static func requests(_ inputs: PublicInputs) -> [PublicNotification] {
        if !inputs.account.isLinked, inputs.archive.profiles.selected?.linkedAccount != nil { return [] }
        let settings = inputs.notify
        let format = TodayFormat(zone: inputs.region.timeZone)
        var requests: [PublicNotification] = []
        if settings.batteryBeforeCap, let (charge, at) = battery(inputs.today, now: inputs.now),
           let max = inputs.today?.battery.max {
            let body = charge == max ? "Battery is full. Spend it before it overflows."
                : "Full at \(format.time(inputs.today?.battery.fullAt ?? at))."
            requests.append(PublicNotification(id: PublicNotification.prefix + "battery", title: "Battery \(charge)/\(max)",
                                               body: body, fireAt: at))
        }
        if settings.endgameClosing {
            for deadline in inputs.openEndgame where !deadline.isComplete {
                let at = deadline.closes.addingTimeInterval(-endgameLead)
                guard at > inputs.now else { continue }
                let name = TodayFormat.endgameName(deadline)
                let body: String
                if deadline.isTracked {
                    body = TodayFormat.endgameDetail(deadline) + " so far."
                } else {
                    let verb = switch deadline.mode {
                    case .deadlyAssault: "Closes"
                    case .shiyuDefense: "Resets"
                    }
                    let rounded = Date(timeIntervalSinceReferenceDate: (deadline.closes.timeIntervalSinceReferenceDate / 60).rounded(.up) * 60)
                    body = "\(verb) \(format.weekdayTime(rounded))."
                }
                requests.append(PublicNotification(id: PublicNotification.prefix + "endgame." + name,
                                                   title: "\(name) closes in 24 h",
                                                   body: body,
                                                   fireAt: at))
            }
        }
        if settings.doubleDrops {
            for event in inputs.feedEvents where event.isDoubleDrop {
                let window = event.window.interval(on: inputs.region)
                guard window.start > inputs.now, case .doubleDrop(let drop) = event.kind else { continue }
                requests.append(PublicNotification(id: PublicNotification.prefix + "drops." + event.id,
                                                   title: "2× \(TodayFormat.doubleDropName(drop))",
                                                   body: "Until \(format.weekdayMonthDay(window.end)).", fireAt: window.start))
            }
        }
        return requests.sorted { ($0.fireAt, $0.id) < ($1.fireAt, $1.id) }
    }
}

nonisolated public protocol PublicNotifier: Sendable {
    func permission() async -> PublicNotifyPermission
    func requestPermission() async -> PublicNotifyPermission
    /// Replaces every pending Public notification with `requests`.
    func replace(with requests: [PublicNotification]) async
}

nonisolated public struct SystemNotifier: PublicNotifier {
    public init() {}

    public func permission() async -> PublicNotifyPermission {
        guard let center = Self.center else { return .unknown }
        return switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: .allowed
        case .denied: .denied
        default: .unknown
        }
    }

    public func requestPermission() async -> PublicNotifyPermission {
        guard let center = Self.center else { return .denied }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        return granted ? .allowed : .denied
    }

    public func replace(with requests: [PublicNotification]) async {
        guard let center = Self.center else { return }
        let pending = await center.pendingNotificationRequests().map(\.identifier)
            .filter { $0.hasPrefix(PublicNotification.prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        for request in requests {
            let content = UNMutableNotificationContent()
            content.title = request.title
            content.body = request.body
            content.sound = .default
            let interval = max(1, request.fireAt.timeIntervalSinceNow)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: request.id, content: content, trigger: trigger))
        }
    }

    private static var center: UNUserNotificationCenter? {
        guard ["app", "appex"].contains(Bundle.main.bundleURL.pathExtension) else { return nil }
        return .current()
    }
}
