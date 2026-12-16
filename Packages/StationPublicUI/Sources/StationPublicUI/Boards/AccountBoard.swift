import Foundation
import StationCore

public struct AccountBoard: Hashable, Sendable {
    public enum Lamp: Hashable, Sendable {
        case green, amber, red, off
    }

    public enum Action: Hashable, Sendable {
        case refreshHoYoLAB, signIn, verify, retry, reconnect, refreshShowcase

        public var label: String {
            switch self {
            case .refreshHoYoLAB, .refreshShowcase: "Refresh"
            case .signIn: "Sign in"
            case .verify: "Verify"
            case .retry, .reconnect: "Try again"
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
        public let nickname: String
        public let title: String
        public let subtitle: String
        public let maskedUID: String
        public let uidLine: String
        public let monogram: String
        public let avatarURL: URL?
    }

    public struct Proxy: Hashable, Sendable, Identifiable {
        public let uid: GameUID
        public let nickname: String
        public let title: String
        public let detail: String
        public let subtitle: String
        public let isSelected: Bool
        public var id: GameUID { uid }
    }

    public struct Proxies: Hashable, Sendable {
        public let detail: String
        public let value: String
        public let options: [Proxy]
    }

    public struct Connection: Hashable, Sendable, Identifiable {
        public let id: HoYoLABAccountID
        public let title: String
        public let countDetail: String
        public let detail: String
        public let proxies: [Proxy]
    }

    public let coldStart: Bool
    public let isOffline: Bool
    public let header: Header?
    public let wells: [Figure]
    public let hoyolab: Source?
    public let isChroniclePrivate: Bool
    public let enka: Source?
    public let proxies: Proxies?
    public let connections: [Connection]
    public let showcaseProxies: [Proxy]
    public let totalUIDCount: Int

    public init(_ inputs: PublicInputs) {
        let format = AccountFormat(now: inputs.now)
        coldStart = inputs.account == .none
        isOffline = inputs.isOffline
        let role = inputs.account.role
        let selectedUID = role?.uid
        let avatarURL = inputs.account.isLinked && inputs.remoteArt ? inputs.stats?.avatarURL : nil
        header = role.map {
            let title = $0.level > 0 ? "Inter-Knot Lv \($0.level)" : $0.nickname
            let region = EventsFormat.regionName($0.region)
            return Header(nickname: $0.nickname,
                          title: title,
                          subtitle: $0.level > 0 ? "\(title) · \(region)" : region,
                          maskedUID: "UID \(EventsFormat.maskedUID($0.uid))",
                          uidLine: EventsFormat.uidLine($0.uid, region: $0.region),
                          monogram: String($0.nickname.prefix(1)).uppercased(),
                          avatarURL: avatarURL)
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
        let linked = Dictionary(grouping: inputs.archive.profiles.all.compactMap { profile in
            profile.linkedAccount.map { (account: $0, role: profile.role) }
        }, by: \.account)
        connections = linked.keys.sorted { $0.rawValue < $1.rawValue }.compactMap { id in
            guard let roles = linked[id]?.map(\.role), let first = roles.first else { return nil }
            let names = roles.map { EventsFormat.uidLine($0.uid, region: $0.region) }
            let count = roles.count
            return Connection(id: id,
                              title: first.nickname,
                              countDetail: "HoYoLAB sign-in · \(count) \(count == 1 ? "UID" : "UIDs")",
                              detail: names.joined(separator: " · "),
                              proxies: roles.map { Self.proxy($0, selected: selectedUID) })
        }
        showcaseProxies = inputs.archive.profiles.all
            .filter { $0.linkedAccount == nil }
            .map { Self.proxy($0.role, selected: selectedUID) }
        totalUIDCount = inputs.archive.profiles.all.count
    }

    static func hoyolab(_ inputs: PublicInputs, format: AccountFormat) -> Source {
        let read = inputs.today.map { " · read \(format.readTime($0.readAt))" } ?? ""
        func source(_ lamp: Lamp, _ detail: String, _ action: Action?, enabled: Bool = true) -> Source {
            let reconnect = inputs.isOffline && !inputs.isReading
            return Source(title: "HoYoLAB", status: Status(lamp: lamp, detail: detail),
                          action: reconnect ? .reconnect : action, isEnabled: reconnect || enabled)
        }
        guard case .hoyolab = inputs.account else {
            let linked = inputs.archive.profiles.selected?.linkedAccount != nil || inputs.today != nil
            return source(.off, linked ? "Signed out" + read : "Not signed in", .signIn)
        }
        if inputs.isReading { return source(.green, "Reading…", .refreshHoYoLAB, enabled: false) }
        switch inputs.gate {
        case .open, .retryLater(.offline, _):
            return source(.green, "Signed in" + read, .refreshHoYoLAB)
        case .paused(.sessionExpired, _):
            return source(.amber, "Session expired" + read, .signIn)
        case .paused(.chroniclePrivate, _):
            return source(.amber, "Battle Chronicle private" + read, .retry)
        case .paused:
            return source(.amber, "Verify in HoYoLAB" + read, .verify)
        case .retryLater(_, let at) where inputs.now >= at:
            return source(.amber, "Ready to retry" + read, .refreshHoYoLAB)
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
        } else if let error = reads.showcaseError, error != .offline || showcase == nil,
                  let tried = reads.showcaseTriedAt,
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
        case .offline: "Showcase unavailable"
        default: "Couldn't read Enka"
        }
    }

    static func proxies(_ profiles: PublicProfiles, selected: GameUID) -> Proxies {
        let all = profiles.all
        return Proxies(detail: "\(all.count) \(all.count == 1 ? "UID" : "UIDs") on this phone",
                       value: EventsFormat.maskedUID(selected),
                       options: all.map { Self.proxy($0.role, selected: selected) })
    }

    static func proxy(_ role: GameRole, selected: GameUID?) -> Proxy {
        let uidLine = EventsFormat.uidLine(role.uid, region: role.region)
        let subtitle = role.level > 0 ? "\(uidLine) · Lv \(role.level)" : uidLine
        return Proxy(uid: role.uid,
                     nickname: role.nickname,
                     title: "\(role.nickname) · \(EventsFormat.maskedUID(role.uid)) · \(EventsFormat.regionName(role.region))",
                     detail: uidLine,
                     subtitle: subtitle,
                     isSelected: role.uid == selected)
    }

}

extension PublicInputs {
    public var isOffline: Bool {
        if case .retryLater(.offline, _) = gate { return true }
        // A timeout at the events host alone says nothing about access to HoYoLAB.
        let offline = CatalogOrigin.bundled(fallbackFrom: .offline)
        return events?.origin == offline && (banners == nil || banners?.origin == offline)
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

    func ago(_ date: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(date)) / 60)
        if minutes < 1 { return "just now" }
        if minutes < 60 { return "\(minutes) min ago" }
        return minutes < 24 * 60 ? "\(minutes / 60) h ago" : format.monthDay(date)
    }
}
