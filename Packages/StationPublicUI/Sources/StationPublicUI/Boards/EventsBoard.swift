import Foundation
import StationCore
import StationDesignKit

public struct EventsBoard: Hashable, Sendable {
    struct CoreInput: Equatable {
        let uid: GameUID?
        let region: ServerRegion
        let isLinked: Bool
        let canRedeemCodes: Bool
        let snapshot: PublicEventsFeedClient.Snapshot?
        let banners: [SignalBanner]?
        let catalog: PublicCatalog
        let claims: EventClaimStore
        let redemptions: [CodeRedemption.Code: CodeRedemption]
        let endgame: EndgameArchive
        let assaultRevision: UInt64

        init(_ inputs: PublicInputs) {
            uid = inputs.uid
            region = inputs.region
            isLinked = inputs.account.isLinked
            canRedeemCodes = inputs.canRedeemCodes
            snapshot = inputs.events?.content
            banners = inputs.banners?.content
            catalog = inputs.catalog
            claims = inputs.archive.claims
            redemptions = inputs.redemptions
            endgame = inputs.archive.endgame
            assaultRevision = inputs.companion.assaultRevision
        }
    }

    @MainActor final class Memo {
        private var cached: (input: CoreInput, board: EventsBoard, validFrom: Date, validUntil: Date)?
        private(set) var buildCount = 0

        func value(for inputs: PublicInputs, build: () -> EventsBoard) -> EventsBoard {
            let input = CoreInput(inputs)
            let now = inputs.now
            if let cached, cached.input == input,
               now >= cached.validFrom, now < cached.validUntil {
                return cached.board
            }
            let board = build()
            let (validFrom, validUntil) = EventsBoard.validityWindow(for: inputs)
            cached = (input, board, validFrom, validUntil)
            buildCount += 1
            return board
        }
    }

    static func validityWindow(for inputs: PublicInputs) -> (validFrom: Date, validUntil: Date) {
        let now = inputs.now
        let region = inputs.region
        var validFrom = Date.distantPast
        var validUntil = Date.distantFuture
        func bound(_ date: Date) {
            if date <= now {
                if date > validFrom { validFrom = date }
            } else if date < validUntil {
                validUntil = date
            }
        }
        // Version window and daysLeft integer-day rollover.
        if let snapshot = inputs.events?.content {
            let window = snapshot.versionWindow.interval(on: region)
            bound(window.start)
            bound(window.end)
            let remaining = window.end.timeIntervalSince(now)
            if remaining > 0 {
                let d = Int(remaining) / 86_400
                // daysLeft == d holds on (window.end - (d+1)*86400, window.end - d*86400].
                let lower = window.end.addingTimeInterval(-Double(d + 1) * 86_400)
                let upper = window.end.addingTimeInterval(-Double(d) * 86_400)
                if lower < now {
                    let strictLower = Date(timeIntervalSinceReferenceDate: lower.timeIntervalSinceReferenceDate.nextUp)
                    if strictLower <= now, strictLower > validFrom { validFrom = strictLower }
                } else {
                    validFrom = now
                }
                if upper > now {
                    if upper < validUntil { validUntil = upper }
                } else {
                    // Exact rollover instant: do not extend past now.
                    validUntil = now
                }
            }
        }
        // Feed events: status flips at start/end; isUrgent flips at end - urgentWindow (ends - now <= urgentWindow).
        for event in inputs.feedEvents {
            let interval = event.window.interval(on: region)
            bound(interval.start)
            bound(interval.end)
            bound(interval.end.addingTimeInterval(-urgentWindow))
        }
        // Banners: status flips at start/end.
        for banner in inputs.banners?.content ?? [] {
            let interval = banner.window.interval(on: region)
            bound(interval.start)
            bound(interval.end)
        }
        // Codes: expires is strict (< expires).
        for entry in inputs.catalog.codes where entry.regions.contains(region) {
            if let expires = entry.expires { bound(expires) }
        }
        // Weekly reset boundary (forward and backward).
        let nextReset = inputs.clock.nextWeeklyReset(after: now)
        bound(nextReset)
        bound(nextReset.addingTimeInterval(-7 * 86_400))
        // Endgame deadlines: archive cycles, catalog windows/lineups, scheduled shiyu, and assault briefs.
        if let uid = inputs.uid {
            for listed in inputs.archive.endgame.shiyuCycles(of: uid) {
                bound(listed.cycle.opens); bound(listed.cycle.closes)
                bound(listed.cycle.closes.addingTimeInterval(-urgentWindow))
            }
            for listed in inputs.archive.endgame.assaultCycles(of: uid) {
                bound(listed.cycle.opens); bound(listed.cycle.closes)
                bound(listed.cycle.closes.addingTimeInterval(-urgentWindow))
            }
        }
        let catalogEndgame = inputs.catalog.endgame
        for window in catalogEndgame.shiyuWindows {
            bound(window.opens); bound(window.closes)
            bound(window.closes.addingTimeInterval(-urgentWindow))
        }
        let scheduled = CatalogEndgame.scheduledShiyuWindow(at: now, on: region)
        bound(scheduled.opens)
        bound(scheduled.closes)
        bound(scheduled.closes.addingTimeInterval(1))
        bound(scheduled.closes.addingTimeInterval(-urgentWindow))
        for lineup in catalogEndgame.assaultLineups {
            bound(lineup.opens); bound(lineup.closes)
            bound(lineup.closes.addingTimeInterval(-urgentWindow))
        }
        for lineup in PublicCatalog.bundled.endgame.assaultLineups {
            bound(lineup.opens); bound(lineup.closes)
            bound(lineup.closes.addingTimeInterval(-urgentWindow))
        }
        if let brief = inputs.companion.currentAssaultBrief {
            bound(brief.startsAt); bound(brief.endsAt)
            bound(brief.endsAt.addingTimeInterval(-urgentWindow))
        }
        for brief in inputs.companion.recentAssaultBriefs {
            bound(brief.startsAt); bound(brief.endsAt)
            bound(brief.endsAt.addingTimeInterval(-urgentWindow))
        }
        return (validFrom, validUntil)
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

        init?(_ event: GameEvent, now: Date, region: ServerRegion) {
            guard case .doubleDrop(let kind) = event.kind else { return nil }
            let status = event.window.status(at: now, on: region)
            guard status != .ended else { return nil }
            id = event.id
            drop = kind
            name = TodayFormat.doubleDropName(kind)
            window = event.window.interval(on: region)
            isActive = status == .active
        }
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

    public let version: Version?
    public let versionCover: URL?
    public let lip: LipTone
    public let toClaim: [PublicEventRow]
    public let claimed: [PublicEventRow]
    public let runningNow: [PublicEventRow]
    public let endingSoon: [PublicEventRow]
    public let nextOpening: PublicEventRow?
    public let doubleDrops: [DoubleDrop]
    public let activeBanners: [Banner]
    public let codes: Codes
    public let coming: Coming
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

        runningNow = inputs.activeRunning.sorted { lhs, rhs in
            let lhsHasArt = lhs.cover != nil ? 0 : 1
            let rhsHasArt = rhs.cover != nil ? 0 : 1
            if lhsHasArt != rhsHasArt { return lhsHasArt < rhsHasArt }
            if lhs.ends != rhs.ends { return lhs.ends > rhs.ends }
            return lhs.name < rhs.name
        }

        let upcoming = inputs.feedEvents.filter { $0.window.status(at: now, on: region) == .upcoming }.map(inputs.row)
            .sorted { ($0.starts, $0.name) < ($1.starts, $1.name) }
        nextOpening = upcoming.first(where: \.isClaimable)

        let doubleDrops = inputs.feedEvents.compactMap { DoubleDrop($0, now: now, region: region) }
            .sorted { $0.window.start < $1.window.start }
        self.doubleDrops = doubleDrops

        activeBanners = (inputs.banners?.content ?? [])
            .filter { $0.channel == .exclusive && $0.window.status(at: now, on: region) == .active }
            .map { Self.banner($0, inputs: inputs) }

        codes = Self.codes(inputs)
        coming = Self.coming(inputs, upcoming: upcoming, versionEnd: version?.window.end, versionNumber: version?.number)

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
                     uid: inputs.uid, region: region, canRedeem: inputs.canRedeemCodes)
    }

    static func coming(_ inputs: PublicInputs, upcoming: [PublicEventRow], versionEnd: Date?,
                       versionNumber: String?) -> Coming {
        let banners = (inputs.banners?.content ?? [])
            .filter { $0.channel == .exclusive && $0.window.status(at: inputs.now, on: inputs.region) == .upcoming }
            .map { banner($0, inputs: inputs) }
        let calendar = Self.calendar(for: inputs.region)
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

    private static let calendarsByRegion: [ServerRegion: Calendar] = Dictionary(ServerRegion.allCases.map { region in
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = region.timeZone
        return (region, cal)
    }, uniquingKeysWith: { _, last in last })

    static func calendar(for region: ServerRegion) -> Calendar {
        if let cached = calendarsByRegion[region] { return cached }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = region.timeZone
        return cal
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
}
