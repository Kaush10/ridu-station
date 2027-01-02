import Foundation
import StationCore
import StationDesignKit

public struct TodayBoard: Hashable, Sendable {
    struct CoreInput: Equatable {
        let account: PublicAccount
        let region: ServerRegion
        let connection: Connection
        let checkIn: CheckIn?
        let snapshot: PublicEventsFeedClient.Snapshot?
        let catalog: PublicCatalog
        let today: TodaySnapshot?
        let profileRegion: ServerRegion?
        let engagementLastPresented: Int
        let activity: PlayActivityMatrix
        let endgame: EndgameArchive
        let builds: BuildSnapshotHistory
        let pulls: PullHistoryStore
        let claims: EventClaimStore
        let assaultRevision: UInt64

        init(_ inputs: PublicInputs) {
            let today = inputs.account.isLinked ? inputs.today : nil
            account = inputs.account
            region = inputs.region
            connection = TodayBoard.connection(inputs, snapshot: today)
            checkIn = inputs.checkIn
            snapshot = inputs.events?.content
            catalog = inputs.catalog
            self.today = today
            profileRegion = inputs.uid.flatMap { inputs.archive.profiles[$0]?.role.region }
            engagementLastPresented = today.map { inputs.archive.engagementLastPresented(for: $0.uid, at: inputs.now) } ?? 0
            activity = inputs.archive.activity
            endgame = inputs.archive.endgame
            builds = inputs.archive.builds
            pulls = inputs.archive.pulls
            claims = inputs.archive.claims
            assaultRevision = inputs.account.isLinked ? 0 : inputs.companion.assaultRevision
        }
    }

    struct SlowSlice {
        let connection: Connection
        let isFresh: Bool
        let bulbs: [Bulb]
        let engagement: Engagement?
        let thisWeek: ThisWeek?
        let activeNow: ActiveNow
        let activity: PublicActivity?
        let deadlines: [PublicEndgameDeadline]
        let closingSoon: Bool
        let headClosingSoon: Bool
        let slabs: [Slab]
    }

    @MainActor final class Memo {
        private var cachedSlow: (input: CoreInput, slice: SlowSlice, validFrom: Date, validUntil: Date)?
        private var cachedBoard: (slowGeneration: UInt64, board: TodayBoard, validFrom: Date, validUntil: Date)?
        private(set) var buildCount = 0
        private(set) var slowGeneration: UInt64 = 0
        private(set) var boardGeneration: UInt64 = 0

        func value(for inputs: PublicInputs, activityMemo: PublicActivity.Memo, build: () -> TodayBoard) -> TodayBoard {
            let input = CoreInput(inputs)
            let now = inputs.now
            let slowSlice: SlowSlice
            if let cachedSlow, cachedSlow.input == input,
               now >= cachedSlow.validFrom, now < cachedSlow.validUntil,
               inputs.uid.map({ activityMemo.isValid(for: inputs, uid: $0) }) ?? true {
                slowSlice = cachedSlow.slice
            } else {
                let board = build()
                let deadlines = inputs.endgameClosingSoon
                let slice = SlowSlice(
                    connection: board.connection,
                    isFresh: { if case .fresh = board.connection { return true }; return false }(),
                    bulbs: board.bulbs,
                    engagement: board.engagement,
                    thisWeek: board.thisWeek,
                    activeNow: board.activeNow,
                    activity: board.activity,
                    deadlines: deadlines,
                    closingSoon: !deadlines.isEmpty || board.activeNow.rail.contains(where: \.isUrgent),
                    headClosingSoon: board.headClosingSoon,
                    slabs: board.slabs
                )
                let (slowFrom, slowUntil) = TodayBoard.slowValidityWindow(for: inputs)
                let (batFrom, batUntil) = TodayBoard.batteryValidityWindow(for: inputs)
                slowGeneration &+= 1
                boardGeneration &+= 1
                cachedSlow = (input, slice, slowFrom, slowUntil)
                cachedBoard = (slowGeneration, board, batFrom, batUntil)
                buildCount += 1
                return board
            }

            if let cachedBoard, cachedBoard.slowGeneration == slowGeneration,
               now >= cachedBoard.validFrom, now < cachedBoard.validUntil {
                return cachedBoard.board
            }
            let board = TodayBoard(slow: slowSlice, snapshot: input.today, now: now)
            let (batFrom, batUntil) = TodayBoard.batteryValidityWindow(for: inputs)
            boardGeneration &+= 1
            cachedBoard = (slowGeneration, board, batFrom, batUntil)
            return board
        }
    }

    static func batteryValidityWindow(for inputs: PublicInputs) -> (validFrom: Date, validUntil: Date) {
        guard inputs.account.isLinked, let snapshot = inputs.today else {
            return (.distantPast, .distantFuture)
        }
        let now = inputs.now
        var validFrom = Date.distantPast
        var validUntil = Date.distantFuture

        @inline(__always)
        func bound(_ date: Date) {
            if date <= now {
                if date > validFrom { validFrom = date }
            } else if date < validUntil {
                validUntil = date
            }
        }

        @inline(__always)
        func boundStrictAfter(_ date: Date) {
            if date < now {
                let strictLower = Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate.nextUp)
                if strictLower <= now, strictLower > validFrom { validFrom = strictLower }
            } else if date == now {
                validFrom = now
                validUntil = now
            } else if date < validUntil {
                validUntil = date
            }
        }

        let reading = snapshot.battery.estimated(at: now)
        let step = Double(BatteryReading.secondsPerCharge)
        if reading.current >= reading.max {
            if now < reading.fullAt {
                return (now, now)
            }
            let since = reading.fullAt
            let lost = Int(now.timeIntervalSince(since)) / BatteryReading.secondsPerCharge
            bound(since.addingTimeInterval(Double(lost) * step))
            bound(since.addingTimeInterval(Double(lost + 1) * step))
        } else {
            let missing = reading.max - reading.current
            let lower = reading.fullAt.addingTimeInterval(-Double(missing) * step)
            let upper = reading.fullAt.addingTimeInterval(-Double(missing - 1) * step)
            if reading.current > snapshot.battery.current {
                bound(lower)
            }
            bound(upper)
            bound(reading.fullAt.addingTimeInterval(-Battery.nearCapWindow))
        }

        if case .active(let expiresAt) = snapshot.interKnotPass {
            bound(expiresAt)
            let remaining = expiresAt.timeIntervalSince(now)
            if remaining > 0 {
                let d = Int(remaining / 86_400)
                let lower = expiresAt.addingTimeInterval(-Double(d + 1) * 86_400)
                let upper = expiresAt.addingTimeInterval(-Double(d) * 86_400)
                boundStrictAfter(lower)
                boundStrictAfter(upper)
            }
        }
        return (validFrom, validUntil)
    }

    static func slowValidityWindow(for inputs: PublicInputs) -> (validFrom: Date, validUntil: Date) {
        let now = inputs.now
        let region = inputs.region
        let clock = inputs.clock
        var validFrom = Date.distantPast
        var validUntil = Date.distantFuture

        @inline(__always)
        func bound(_ date: Date) {
            if date <= now {
                if date > validFrom { validFrom = date }
            } else if date < validUntil {
                validUntil = date
            }
        }

        let todayDay = clock.day(containing: now)
        bound(clock.start(of: todayDay))
        bound(clock.nextDailyReset(after: now))
        let nextWeekly = clock.nextWeeklyReset(after: now)
        bound(nextWeekly)
        bound(nextWeekly.addingTimeInterval(-7 * 86_400))
        if let profileRegion = inputs.uid.flatMap({ inputs.archive.profiles[$0]?.role.region }),
           profileRegion != region {
            let profileClock = profileRegion.clock
            let profileDay = profileClock.day(containing: now)
            bound(profileClock.start(of: profileDay))
            bound(profileClock.nextDailyReset(after: now))
            let profileWeekly = profileClock.nextWeeklyReset(after: now)
            bound(profileWeekly)
            bound(profileWeekly.addingTimeInterval(-7 * 86_400))
        }

        if inputs.account.isLinked, let snapshot = inputs.today {
            if let ridu = snapshot.riduWeekly { bound(ridu.resetsAt) }
            if let lostVoid = snapshot.lostVoidBounty { bound(lostVoid.resetsAt) }
        }

        if let snapshot = inputs.events?.content {
            let versionStart = snapshot.versionWindow.interval(on: region).start
            bound(versionStart.addingTimeInterval(-PublicMaintenance.length))
            bound(versionStart)
        }

        for event in inputs.feedEvents {
            let interval = event.window.interval(on: region)
            bound(interval.start)
            bound(interval.end)
            bound(interval.end.addingTimeInterval(-urgentWindow))
        }

        for entry in inputs.catalog.codes where entry.regions.contains(region) {
            if let expires = entry.expires { bound(expires) }
        }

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
        if !inputs.account.isLinked {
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
        }

        return (validFrom, validUntil)
    }

    public enum Connection: Hashable, Sendable {
        case noAccount
        case uidOnly
        case reading
        case fresh(readAt: Date)
        case sessionExpired(lastRead: Date?)
        case verify(since: Date)
        case chroniclePrivate(since: Date)
        case maintenance(until: Date)
        case offline(lastRead: Date?, retryAt: Date)
        case unavailable(lastRead: Date?, retryAt: Date)
    }

    public enum Slab: Hashable, Sendable {
        case patchMaintenance(backAt: Date)
        case signedOut, verify, chroniclePrivate
    }

    public enum Readout: Hashable, Sendable {
        case battery(current: Int, max: Int, isEstimate: Bool, dailies: [Bool], weeklies: [Bool])
        case catalog(events: Int, codes: Int)
    }

    public enum Daily: String, CaseIterable, Hashable, Sendable {
        case engagement, scratchCard, videoStore, checkIn
    }

    public struct Bulb: Hashable, Sendable {
        public let daily: Daily
        public let isDone: Bool
    }

    public struct Engagement: Hashable, Sendable {
        public enum Chore: Hashable, Sendable {
            case todo, done, collect
        }

        public static let checkpointCount = 4

        public let current: Int
        public let max: Int
        /// The value already shown this game day. The day's first rise plays from here to `current`.
        public let lastSeen: Int
        public let scratch: Chore
        public let video: Chore?

        public init(current: Int, max: Int, lastSeen: Int, scratch: Chore, video: Chore?) {
            self.max = Swift.max(1, max)
            self.current = min(Swift.max(0, current), self.max)
            self.lastSeen = min(Swift.max(0, lastSeen), self.current)
            self.scratch = scratch
            self.video = video
        }

        public func checkpointsLit(at value: Int) -> Int {
            min(Self.checkpointCount, Swift.max(0, value) * Self.checkpointCount / max)
        }
    }

    public enum Cell: Hashable, Sendable {
        case lit, unlit, capped
    }

    public struct Battery: Hashable, Sendable {
        public enum State: Hashable, Sendable {
            case charging(nextChargeAt: Date, fullAt: Date)
            case capped(since: Date, lost: Int)
        }

        public static let cellCount = 16
        /// `1HMC-1` draws 48 minutes to full as near cap; ten charges (one hour) is the edge.
        public static let nearCapWindow: TimeInterval = 3600

        public let current: Int
        public let max: Int
        public let isEstimate: Bool
        public let state: State
        public let isNearCap: Bool
        public let cells: [Cell]
        public let interKnotPassDaysLeft: Int?
    }

    public enum NeedsYou: Hashable, Sendable {
        case batteryNearCap(current: Int, max: Int, fullAt: Date)
        case endgame(PublicEndgameDeadline)
        case event(PublicEventRow)
    }

    public struct Progress: Hashable, Sendable {
        public let current: Int
        public let max: Int
        public var isDone: Bool { current >= max }
    }

    public struct ThisWeek: Hashable, Sendable {
        public static let riduTiers = [200, 400, 600, 800, 1000, 1300]

        public let resetsAt: Date
        public let notoriousHunt: Progress
        public let ridu: Progress?
        public let lostVoid: Progress?

        public var riduNextReward: Int? {
            ridu.flatMap { ridu in Self.riduTiers.first { $0 > ridu.current && $0 <= ridu.max } }
        }
    }

    public struct CodesCard: Hashable, Sendable {
        public let count: Int
        public let polychromes: Int
    }

    public struct ActiveNow: Hashable, Sendable {
        public let toClaim: Int
        public let claimable: Int
        public let rail: [PublicEventRow]
        public let doubleDrop: EventsBoard.DoubleDrop?
        public let codes: CodesCard?

        public var allClaimed: Bool { claimable > 0 && toClaim == 0 }
    }

    public let connection: Connection
    public let lip: LipTone
    /// The head also warns for an expiring double drop. The board lip keeps its own narrower rule.
    let headClosingSoon: Bool
    public let readout: Readout
    public let slabs: [Slab]
    public let battery: Battery?
    public let bulbs: [Bulb]
    public let engagement: Engagement?
    public let needsYou: [NeedsYou]
    public let thisWeek: ThisWeek?
    public let activeNow: ActiveNow
    public let activity: PublicActivity?

    public init(_ inputs: PublicInputs) {
        self.init(inputs, activityMemo: nil)
    }

    init(slow: SlowSlice, snapshot: TodaySnapshot?, now: Date) {
        connection = slow.connection
        bulbs = slow.bulbs
        engagement = slow.engagement
        thisWeek = slow.thisWeek
        activeNow = slow.activeNow
        activity = slow.activity
        headClosingSoon = slow.headClosingSoon
        slabs = slow.slabs
        let battery = snapshot.map { Self.battery($0, now: now, isEstimate: !slow.isFresh) }
        self.battery = battery
        let dailiesDone = !slow.bulbs.isEmpty && slow.bulbs.allSatisfy(\.isDone)
        lip = switch (slow.isFresh, battery) {
        case (true, let battery?) where battery.cells.first == .capped: .red
        case (true, let battery?) where battery.isNearCap || slow.closingSoon: .amber
        case (true, _?) where dailiesDone && !slow.closingSoon: .green
        default: .unlit
        }
        if let battery {
            readout = .battery(current: battery.current, max: battery.max, isEstimate: battery.isEstimate,
                               dailies: slow.bulbs.map(\.isDone),
                               weeklies: slow.thisWeek.map { [$0.notoriousHunt.isDone, $0.ridu?.isDone == true,
                                                              $0.lostVoid?.isDone == true] } ?? [])
        } else {
            readout = .catalog(events: slow.activeNow.toClaim, codes: slow.activeNow.codes?.count ?? 0)
        }
        needsYou = snapshot == nil ? [] : Self.needsYou(battery: battery, deadlines: slow.deadlines, events: slow.activeNow.rail)
    }

    init(_ inputs: PublicInputs, activityMemo: PublicActivity.Memo?) {
        let snapshot = inputs.account.isLinked ? inputs.today : nil
        connection = Self.connection(inputs, snapshot: snapshot)
        let now = inputs.now
        let isFresh = if case .fresh = connection { true } else { false }
        battery = snapshot.map { Self.battery($0, now: now, isEstimate: !isFresh) }
        bulbs = snapshot.map { Self.bulbs($0, checkIn: inputs.checkIn) } ?? []
        engagement = snapshot.map { Self.engagement($0, inputs: inputs) }
        thisWeek = snapshot.flatMap { Self.thisWeek(inputs, snapshot: $0) }
        activeNow = Self.activeNow(inputs)
        activity = inputs.uid.map { uid in
            activityMemo?.value(for: inputs, uid: uid) ?? PublicActivity(inputs, uid: uid)
        }

        let deadlines = inputs.endgameClosingSoon
        let closingSoon = !deadlines.isEmpty || activeNow.rail.contains(where: \.isUrgent)
        let dropEnds = activeNow.doubleDrop?.window.end
        headClosingSoon = closingSoon || dropEnds.map { $0 <= now.addingTimeInterval(urgentWindow) } == true
        let dailiesDone = !bulbs.isEmpty && bulbs.allSatisfy(\.isDone)
        lip = switch (isFresh, battery) {
        case (true, let battery?) where battery.cells.first == .capped: .red
        case (true, let battery?) where battery.isNearCap || closingSoon: .amber
        case (true, _?) where dailiesDone && !closingSoon: .green
        default: .unlit
        }

        if let battery {
            readout = .battery(current: battery.current, max: battery.max, isEstimate: battery.isEstimate,
                               dailies: bulbs.map(\.isDone),
                               weeklies: thisWeek.map { [$0.notoriousHunt.isDone, $0.ridu?.isDone == true,
                                                         $0.lostVoid?.isDone == true] } ?? [])
        } else {
            readout = .catalog(events: activeNow.toClaim, codes: activeNow.codes?.count ?? 0)
        }

        slabs = Self.slabs(inputs, connection: connection)

        needsYou = snapshot == nil ? [] : Self.needsYou(battery: battery, deadlines: deadlines, events: activeNow.rail)
    }

    public static func day(_ day: GameDay, in inputs: PublicInputs) -> PublicActivity.Day? {
        guard let uid = inputs.uid else { return nil }
        return PublicActivity(inputs, uid: uid).day(day)
    }

    static func connection(_ inputs: PublicInputs, snapshot: TodaySnapshot?) -> Connection {
        switch inputs.account {
        case .none: return inputs.isReading ? .reading : .noAccount
        case .uidOnly: return .uidOnly
        case .hoyolab: break
        }
        let lastRead = snapshot?.readAt
        switch inputs.gate {
        case .open:
            guard let snapshot else { return .reading }
            return .fresh(readAt: snapshot.readAt)
        case .paused(.sessionExpired, _): return .sessionExpired(lastRead: lastRead)
        case .paused(.chroniclePrivate, let since): return .chroniclePrivate(since: since)
        case .paused(_, let since): return .verify(since: since)
        case .retryLater(.maintenance(let endsAt), let at): return .maintenance(until: endsAt ?? at)
        case .retryLater(.offline, let at): return .offline(lastRead: lastRead, retryAt: at)
        case .retryLater(_, let at): return .unavailable(lastRead: lastRead, retryAt: at)
        }
    }

    static func battery(_ snapshot: TodaySnapshot, now: Date, isEstimate: Bool) -> Battery {
        let reading = snapshot.battery.estimated(at: now)
        let capped = reading.current >= reading.max
        let state: Battery.State
        if capped {
            let since = min(reading.fullAt, now)
            state = .capped(since: since,
                            lost: Int(now.timeIntervalSince(since)) / BatteryReading.secondsPerCharge)
        } else {
            let missing = reading.max - reading.current
            state = .charging(nextChargeAt: reading.fullAt.addingTimeInterval(
                                  -Double((missing - 1) * BatteryReading.secondsPerCharge)),
                              fullAt: reading.fullAt)
        }
        let lit = reading.max > 0 ? min(Battery.cellCount, reading.current * Battery.cellCount / reading.max) : 0
        let cells: [Cell] = capped ? Array(repeating: .capped, count: Battery.cellCount)
            : (0..<Battery.cellCount).map { $0 < lit ? .lit : .unlit }
        return Battery(current: reading.current, max: reading.max, isEstimate: isEstimate, state: state,
                       isNearCap: !capped && reading.fullAt.timeIntervalSince(now) <= Battery.nearCapWindow,
                       cells: cells, interKnotPassDaysLeft: snapshot.interKnotPass.daysLeft(at: now))
    }

    static func bulbs(_ snapshot: TodaySnapshot, checkIn: CheckIn?) -> [Bulb] {
        [
            Bulb(daily: .engagement, isDone: snapshot.engagement.current >= snapshot.engagement.max),
            Bulb(daily: .scratchCard, isDone: snapshot.scratchCard == .scratched),
            Bulb(daily: .videoStore, isDone: snapshot.videoStore.map { $0 == .running } ?? true),
            Bulb(daily: .checkIn, isDone: checkIn?.signedToday == true),
        ]
    }

    static func engagement(_ snapshot: TodaySnapshot, inputs: PublicInputs) -> Engagement {
        let video: Engagement.Chore? = snapshot.videoStore.map {
            switch $0 {
            case .closed: .todo
            case .running: .done
            case .revenueReady: .collect
            }
        }
        return Engagement(current: snapshot.engagement.current, max: snapshot.engagement.max,
                          lastSeen: inputs.archive.engagementLastPresented(for: snapshot.uid, at: inputs.now),
                          scratch: snapshot.scratchCard == .scratched ? .done : .todo, video: video)
    }

    static func thisWeek(_ inputs: PublicInputs, snapshot: TodaySnapshot) -> ThisWeek? {
        guard let uid = inputs.uid, let hunt = try? inputs.archive.notoriousHunt(of: uid, at: inputs.now) else {
            return nil
        }
        let now = inputs.now
        func progress(_ weekly: TodaySnapshot.Weekly?) -> Progress? {
            weekly.map { Progress(current: $0.resetsAt <= now ? 0 : $0.meter.current, max: $0.meter.max) }
        }
        return ThisWeek(resetsAt: inputs.clock.nextWeeklyReset(after: now),
                        notoriousHunt: Progress(current: hunt.clears, max: NotoriousHuntWeek.weeklyRewardedClears),
                        ridu: progress(snapshot.riduWeekly), lostVoid: progress(snapshot.lostVoidBounty))
    }

    static func activeNow(_ inputs: PublicInputs) -> ActiveNow {
        let claimable = inputs.activeClaimable
        let drop = inputs.feedEvents.compactMap { EventsBoard.DoubleDrop($0, now: inputs.now, region: inputs.region) }
            .filter(\.isActive)
            .min { $0.window.end < $1.window.end }
        let codes = inputs.newCodes
        let polychromes = codes.flatMap(\.rewards).map { PublicReward($0).polychromes }.reduce(0, +)
        return ActiveNow(toClaim: claimable.count { !$0.isClaimed }, claimable: claimable.count, rail: claimable,
                         doubleDrop: drop,
                         codes: codes.isEmpty ? nil : CodesCard(count: codes.count, polychromes: polychromes))
    }

    static func slabs(_ inputs: PublicInputs, connection: Connection) -> [Slab] {
        var slabs: [Slab] = []
        if let backAt = PublicMaintenance.backAt(inputs) {
            slabs.append(.patchMaintenance(backAt: backAt))
        }
        switch connection {
        case .sessionExpired: slabs.append(.signedOut)
        case .verify: slabs.append(.verify)
        case .chroniclePrivate: slabs.append(.chroniclePrivate)
        case .maintenance(let until) where slabs.isEmpty: slabs.append(.patchMaintenance(backAt: until))
        case .noAccount, .uidOnly, .reading, .fresh, .maintenance, .offline, .unavailable: break
        }
        return slabs
    }

    static func needsYou(battery: Battery?, deadlines: [PublicEndgameDeadline], events: [PublicEventRow]) -> [NeedsYou] {
        var rows: [NeedsYou] = []
        if let battery, battery.isNearCap, case .charging(_, let fullAt) = battery.state {
            rows.append(.batteryNearCap(current: battery.current, max: battery.max, fullAt: fullAt))
        }
        rows += deadlines.map(NeedsYou.endgame)
        rows += events.filter(\.isUrgent).sorted { $0.ends < $1.ends }.map(NeedsYou.event)
        return Array(rows.prefix(3))
    }
}

/// Patch maintenance is a game-calendar fact: the five hours before a version goes live.
enum PublicMaintenance {
    static let length: TimeInterval = 5 * 3600

    static func backAt(_ inputs: PublicInputs) -> Date? {
        guard let start = inputs.events?.content.versionWindow.interval(on: inputs.region).start,
              start.addingTimeInterval(-length) <= inputs.now, inputs.now < start else { return nil }
        return start
    }
}
