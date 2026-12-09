import Foundation
import StationCore
import StationDesignKit

public struct EventsBoard: Hashable, Sendable {
    struct Input: Equatable {
        let now: Date
        let uid: GameUID?
        let region: ServerRegion
        let canRedeemCodes: Bool
        let snapshot: PublicEventsFeedClient.Snapshot?
        let banners: [SignalBanner]?
        let catalog: PublicCatalog
        let catalogCheckedAt: Date?
        let claims: EventClaimStore
        let redemptions: [CodeRedemption.Code: CodeRedemption]
        let endgame: EndgameArchive
        let currentAssault: DeadlyAssaultCycleBrief?
        let recentAssault: [DeadlyAssaultCycleBrief]

        init(_ inputs: PublicInputs) {
            now = inputs.now
            uid = inputs.uid
            region = inputs.region
            canRedeemCodes = inputs.canRedeemCodes
            snapshot = inputs.events?.content
            banners = inputs.banners?.content
            catalog = inputs.catalog
            catalogCheckedAt = inputs.catalogCheckedAt
            claims = inputs.archive.claims
            redemptions = inputs.redemptions
            endgame = inputs.archive.endgame
            currentAssault = inputs.companion.currentAssaultBrief
            recentAssault = inputs.companion.recentAssaultBriefs
        }
    }

    public struct Version: Hashable, Sendable {
        public let number: String
        public let name: String
        public let window: DateInterval
        public let daysLeft: Int
    }

    public struct DoubleDrop: Hashable, Identifiable, Sendable {
        public let id: String
        public let drop: EventKind.DoubleDrop
        public let name: String
        public let window: DateInterval
        public let isActive: Bool
    }

    public struct Code: Hashable, Identifiable, Sendable {
        public enum Status: Hashable, Sendable {
            case new(CodeRedemption)
            case redeemed(at: Date)
            case expired
        }

        public var id: String { code }
        public let code: String
        public let rewards: [PublicReward]
        public let expires: Date?
        public let status: Status
    }

    public struct Codes: Hashable, Sendable {
        public let new: [Code]
        public let redeemed: [Code]
        public let expired: [Code]
        public let newPolychromes: Int
        public let checkedAt: Date
        public let uid: GameUID?
        public let region: ServerRegion
        public let canRedeem: Bool
    }

    public struct Banner: Hashable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let channel: SignalBanner.Channel
        public let featured: [String]
        public let window: DateInterval
    }

    public struct ComingDay: Hashable, Sendable {
        public let starts: Date
        public let events: [PublicEventRow]
    }

    public struct Unannounced: Hashable, Sendable {
        public let version: String
        public let at: Date
    }

    public struct Coming: Hashable, Sendable {
        public let banners: [Banner]
        public let days: [ComingDay]
        public let unannounced: Unannounced?
    }

    public struct Deadline: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            case endgame(PublicEndgameDeadline)
            case weeklyReset
            case doubleDropEnds(DoubleDrop)
            case eventEnds(PublicEventRow)
        }

        public let kind: Kind
        public let at: Date
        public let isUrgent: Bool
    }

    public struct Timeline: Hashable, Sendable {
        public let span: DateInterval
        public let endgame: [PublicEndgameDeadline]
        public let weeklyResets: [Date]
        public let doubleDrops: [DoubleDrop]
        public let banners: [Banner]
        public let events: [PublicEventRow]
    }

    public struct NextUpItem: Hashable, Identifiable, Sendable {
        public enum Kind: Hashable, Sendable {
            case dailyReset(eventID: String)
            case doubleDrop(DoubleDrop)
            case event(PublicEventRow)
            case banner(Banner)
        }

        public let id: String
        public let title: String
        public let at: Date
        public let isTomorrowReset: Bool
        public let kind: Kind
    }

    public let version: Version?
    public let versionCover: URL?
    public let lip: LipTone
    public let leadEvent: PublicEventRow?
    public let toClaim: [PublicEventRow]
    public let claimed: [PublicEventRow]
    public let runningNow: [PublicEventRow]
    public let activeCount: Int
    public let endingSoon: [PublicEventRow]
    public let nextOpening: PublicEventRow?
    public let doubleDrops: [DoubleDrop]
    public let activeBanners: [Banner]
    public let codes: Codes
    public let coming: Coming
    public let nextUp: [NextUpItem]
    public let deadlines: [Deadline]
    public let timeline: Timeline?

    public var allClaimed: Bool { toClaim.isEmpty && !claimed.isEmpty }

    public init(_ inputs: PublicInputs) {
        let now = inputs.now
        let region = inputs.region
        let snapshot = inputs.events?.content
        version = snapshot.map { snapshot in
            let window = snapshot.versionWindow.interval(on: region)
            return Version(number: snapshot.version, name: snapshot.versionName, window: window,
                           daysLeft: max(0, Int(window.end.timeIntervalSince(now)) / 86_400))
        }
        versionCover = snapshot?.versionCover

        let active = inputs.activeClaimable.enumerated()
            .sorted { ($0.element.ends, $0.offset) < ($1.element.ends, $1.offset) }.map(\.element)
        toClaim = active.filter { !$0.isClaimed }
        claimed = active.filter(\.isClaimed)
        endingSoon = toClaim.filter(\.isUrgent)

        let allRunning = inputs.activeRunning
        activeCount = allRunning.count
        let lead = active.filter { $0.cover != nil }
            .max { $0.ends.timeIntervalSince($0.starts) < $1.ends.timeIntervalSince($1.starts) }
            ?? active.first ?? allRunning.first
        leadEvent = lead
        let otherRunning = allRunning.filter { $0.id != lead?.id }
        let pool = otherRunning.isEmpty ? allRunning : otherRunning
        runningNow = pool.sorted { lhs, rhs in
            let lhsHasArt = lhs.cover != nil ? 0 : 1
            let rhsHasArt = rhs.cover != nil ? 0 : 1
            if lhsHasArt != rhsHasArt { return lhsHasArt < rhsHasArt }
            if lhs.ends != rhs.ends { return lhs.ends > rhs.ends }
            return lhs.name < rhs.name
        }

        let upcoming = inputs.feedEvents.filter { $0.window.status(at: now, on: region) == .upcoming }.map(inputs.row)
            .sorted { ($0.starts, $0.name) < ($1.starts, $1.name) }
        nextOpening = upcoming.first(where: \.isClaimable)

        let doubleDrops = inputs.feedEvents.compactMap { event -> DoubleDrop? in
            guard case .doubleDrop(let drop) = event.kind, event.window.status(at: now, on: region) != .ended else {
                return nil
            }
            return DoubleDrop(id: event.id, drop: drop, name: event.name, window: event.window.interval(on: region),
                              isActive: event.window.status(at: now, on: region) == .active)
        }.sorted { $0.window.start < $1.window.start }
        self.doubleDrops = doubleDrops

        activeBanners = (inputs.banners?.content ?? [])
            .filter { $0.channel == .exclusive && $0.window.status(at: now, on: region) == .active }
            .map { Self.banner($0, inputs: inputs) }

        codes = Self.codes(inputs)
        let builtComing = Self.coming(inputs, upcoming: upcoming, versionEnd: version?.window.end, versionNumber: version?.number)
        coming = builtComing
        nextUp = Self.nextUpItems(inputs: inputs, claimed: claimed, doubleDrops: doubleDrops,
                                  upcoming: upcoming, comingBanners: builtComing.banners)

        let endgame = inputs.openEndgame
        var deadlines = endgame.map {
            Deadline(kind: .endgame($0), at: $0.closes,
                     isUrgent: !$0.isComplete && $0.closes.timeIntervalSince(now) <= urgentWindow)
        }
        deadlines.append(Deadline(kind: .weeklyReset, at: inputs.clock.nextWeeklyReset(after: now), isUrgent: false))
        deadlines += doubleDrops.filter(\.isActive).map {
            Deadline(kind: .doubleDropEnds($0), at: $0.window.end, isUrgent: false)
        }
        deadlines += toClaim.map { Deadline(kind: .eventEnds($0), at: $0.ends, isUrgent: $0.isUrgent) }
        self.deadlines = deadlines.sorted { $0.at < $1.at }

        if !endingSoon.isEmpty || !inputs.endgameClosingSoon.isEmpty {
            lip = .amber
        } else if toClaim.isEmpty && !claimed.isEmpty {
            lip = .green
        } else {
            lip = .unlit
        }

        timeline = version.map { version in
            Self.timeline(inputs, span: version.window, endgame: endgame, doubleDrops: doubleDrops,
                          events: (active + upcoming.filter(\.isClaimable)).sorted { $0.starts < $1.starts })
        }
    }

    static func timeline(_ inputs: PublicInputs, span: DateInterval, endgame: [PublicEndgameDeadline],
                         doubleDrops: [DoubleDrop], events: [PublicEventRow]) -> Timeline {
        var resets: [Date] = []
        var reset = inputs.clock.nextWeeklyReset(after: max(inputs.now, span.start))
        while reset < span.end {
            resets.append(reset)
            reset = inputs.clock.nextWeeklyReset(after: reset)
        }
        let banners = (inputs.banners?.content ?? []).map { banner($0, inputs: inputs) }
            .filter { $0.window.intersects(span) }
        return Timeline(span: span, endgame: endgame, weeklyResets: resets, doubleDrops: doubleDrops, banners: banners,
                        events: events)
    }

    public static func event(_ query: String, in inputs: PublicInputs) -> PublicEventRow? {
        inputs.event(matching: query).map(inputs.row)
    }

    static func codes(_ inputs: PublicInputs) -> Codes {
        let now = inputs.now
        let region = inputs.region
        let redemptions = inputs.uid.map { inputs.archive.claims.redemptions(of: $0) } ?? []
        var settled: [String: EventClaimStore.RedeemedCode] = [:]
        for redemption in redemptions { settled[redemption.code.rawValue] = redemption }

        var new: [Code] = []
        var redeemed: [Code] = []
        var expired: [Code] = []
        for entry in inputs.catalog.codes where entry.regions.contains(region) {
            guard let code = CodeRedemption.Code(rawValue: entry.code) else { continue }
            let rewards = entry.rewards.map(PublicReward.init)
            let tapped = inputs.redemptions[code]
            switch (settled[entry.code]?.outcome, entry.isRedeemable(on: region, at: now)) {
            case (_, true) where tapped != nil, (nil, true):
                new.append(Code(code: entry.code, rewards: rewards, expires: entry.expires,
                                status: .new(inputs.redemption(of: code))))
            case (.redeemed?, _), (.alreadyRedeemed?, _):
                redeemed.append(Code(code: entry.code, rewards: rewards, expires: entry.expires,
                                     status: .redeemed(at: settled[entry.code]!.at)))
            case (.expired?, _), (nil, false):
                expired.append(Code(code: entry.code, rewards: rewards, expires: entry.expires, status: .expired))
            case (.invalid?, _), (.ineligible?, _):
                break
            }
        }
        new.sort { ($0.expires ?? .distantFuture, $0.code) < ($1.expires ?? .distantFuture, $1.code) }
        redeemed.sort { (lhs, rhs) in
            guard case .redeemed(let left) = lhs.status, case .redeemed(let right) = rhs.status else { return false }
            return left == right ? lhs.code < rhs.code : left > right
        }
        expired.sort { ($0.expires ?? .distantPast, $0.code) > ($1.expires ?? .distantPast, $1.code) }
        return Codes(new: new, redeemed: redeemed, expired: expired,
                     newPolychromes: new.flatMap(\.rewards).map(\.polychromes).reduce(0, +),
                     checkedAt: inputs.catalogCheckedAt ?? inputs.catalog.generatedAt,
                     uid: inputs.uid, region: region, canRedeem: inputs.canRedeemCodes)
    }

    static func coming(_ inputs: PublicInputs, upcoming: [PublicEventRow], versionEnd: Date?,
                       versionNumber: String?) -> Coming {
        let banners = (inputs.banners?.content ?? [])
            .filter { $0.channel == .exclusive && $0.window.status(at: inputs.now, on: inputs.region) == .upcoming }
            .map { banner($0, inputs: inputs) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = inputs.region.timeZone
        let days = Dictionary(grouping: upcoming) { calendar.startOfDay(for: $0.starts) }
            .map { ComingDay(starts: $0.key, events: $0.value) }
            .sorted { $0.starts < $1.starts }
        var unannounced: Unannounced?
        if let versionEnd, let versionNumber,
           !(inputs.banners?.content ?? []).contains(where: { $0.window.interval(on: inputs.region).start >= versionEnd }) {
            unannounced = Unannounced(version: nextVersion(after: versionNumber), at: versionEnd)
        }
        return Coming(banners: banners, days: days, unannounced: unannounced)
    }

    static func banner(_ banner: SignalBanner, inputs: PublicInputs) -> Banner {
        Banner(id: banner.id, name: banner.name, channel: banner.channel,
               featured: banner.featuredS.map { inputs.catalog.agent(named: $0)?.name ?? $0 },
               window: banner.window.interval(on: inputs.region))
    }

    static func nextVersion(after version: String) -> String {
        let parts = version.split(separator: ".")
        guard parts.count == 2, let major = Int(parts[0]), let minor = Int(parts[1]) else { return version }
        return "\(major).\(minor + 1)"
    }

    static func nextUpItems(inputs: PublicInputs, claimed: [PublicEventRow], doubleDrops: [DoubleDrop],
                            upcoming: [PublicEventRow], comingBanners: [Banner]) -> [NextUpItem] {
        var items: [NextUpItem] = []
        let nextReset = inputs.clock.nextDailyReset(after: inputs.now)
        if let login = claimed.first(where: { $0.kind == .login && $0.ends > nextReset }) {
            items.append(NextUpItem(id: "reset:\(login.id)", title: "\(login.name) · next day", at: nextReset,
                                    isTomorrowReset: true, kind: .dailyReset(eventID: login.id)))
        }
        for drop in doubleDrops where !drop.isActive {
            items.append(NextUpItem(id: "drop:\(drop.id)", title: "\(drop.name) 2×", at: drop.window.start,
                                    isTomorrowReset: false, kind: .doubleDrop(drop)))
        }
        for event in upcoming {
            if case .doubleDrop = event.kind { continue }
            items.append(NextUpItem(id: "event:\(event.id)", title: event.name, at: event.starts,
                                    isTomorrowReset: false, kind: .event(event)))
        }
        if items.count < 3 {
            for banner in comingBanners {
                items.append(NextUpItem(id: "banner:\(banner.id)", title: banner.name, at: banner.window.start,
                                        isTomorrowReset: false, kind: .banner(banner)))
            }
        }
        return Array(items.sorted { ($0.at, $0.title) < ($1.at, $1.title) }.prefix(3))
    }
}
